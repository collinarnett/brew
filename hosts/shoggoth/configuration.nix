{
  config,
  pkgs,
  lib,
  ...
}:
let
  # Kodi is the 10-foot interface. Jellyfin is a first-class addon; the
  # inputstream/sendtokodi/upnext addons cover adaptive streams, phone-to-Kodi
  # casting, and next-episode prompts.
  kodi =
    (pkgs.kodi-wayland.withPackages (
      kodiPkgs:
      with kodiPkgs;
      [
        jellyfin
        inputstream-adaptive
        sendtokodi
        upnext
      ]
      ++ [ (toKodiAddon estuaryDracula) ]
    )).overrideAttrs
      (old: {
        # Kodi registers an add-on it has not seen before as disabled, and
        # prompts to enable it, unless system/addon-manifest.xml lists it.
        # Every add-on in the environment is listed as optional: enabled on
        # first sight, still switchable in the UI.
        postBuild = old.postBuild + ''
          kodiSystem=$(readlink $out/share/kodi/system)
          rm $out/share/kodi/system
          mkdir $out/share/kodi/system
          ln -s $kodiSystem/* $out/share/kodi/system/
          rm $out/share/kodi/system/addon-manifest.xml
          {
            sed '/<\/addons>/d' $kodiSystem/addon-manifest.xml
            for addon in $out/share/kodi/addons/*; do
              id=$(basename $addon)
              if ! grep -q ">$id</addon>" $kodiSystem/addon-manifest.xml; then
                echo "  <addon optional=\"true\">$id</addon>"
              fi
            done
            echo '</addons>'
          } > $out/share/kodi/system/addon-manifest.xml
        '';
      });

  # Dracula palette (draculatheme.com/spec) as an Estuary colour theme.
  # withPackages merges every addon's share/ tree into KODI_HOME, so this file
  # lands in Estuary's colors/ folder; pick it under Interface > Skin > Colours.
  estuaryDracula = pkgs.writeTextDir "share/kodi/addons/skin.estuary/colors/dracula.xml" ''
    <?xml version="1.0" encoding="UTF-8"?>
    <colors>
    	<color name="primary_background">FF44475A</color>
    	<color name="secondary_background">33BD93F9</color>
    	<color name="dialog_tint">FF282A36</color>
    	<color name="background">FF282A36</color>
    	<color name="white">FFF8F8F2</color>
    	<color name="grey">FF6272A4</color>
    	<color name="blue">FF8BE9FD</color>
    	<color name="red">FFFF5555</color>
    	<color name="button_focus">FFBD93F9</color>
    	<color name="button_alt_focus">80BD93F9</color>
    	<color name="selected">FFFF79C6</color>
    	<color name="invalid">FFFF5555</color>
    </colors>
  '';

  jellyfinUrl = "https://media.trexd.dev";
  # Jellyfin's SSO plugin names each user after the Kanidm person that signed
  # in, declared as persons.trexd in the homelab Kanidm module.
  jellyfinUser = "trexd";
  jellyfinKey = config.clan.core.vars.generators.jellyfin-kodi.files.api_key;
  jellyfinAddonData = "/home/${config.brew.user}/.kodi/userdata/addon_data/plugin.video.jellyfin";

  # jellyfin-kodi signs in from data.json without a dialog when it holds the
  # server Id, address, AccessToken and UserId, and skips its first-run mode
  # and library prompts once SyncInstallRunDone is set. The server and user
  # ids are looked up with the shared API key, so nothing is copied by hand.
  jellyfinKodiLogin = pkgs.writeShellApplication {
    name = "jellyfin-kodi-login";
    runtimeInputs = with pkgs; [
      curl
      jq
      util-linux
      xmlstarlet
    ];
    text = ''
      token=$(< ${jellyfinKey.path})
      header="Authorization: MediaBrowser Token=\"$token\""
      info=$(curl -fsS --max-time 10 -H @<(echo "$header") ${jellyfinUrl}/System/Info)
      users=$(curl -fsS --max-time 10 -H @<(echo "$header") ${jellyfinUrl}/Users)
      userId=$(jq -r --arg name ${jellyfinUser} '.[] | select(.Name == $name) | .Id' <<< "$users")
      if [[ -z $userId ]]; then
        echo "Jellyfin at ${jellyfinUrl} has no user named ${jellyfinUser}" >&2
        exit 1
      fi

      as_user() { runuser -u ${config.brew.user} -- "$@"; }
      as_user mkdir -p ${jellyfinAddonData}
      jq -n --argjson info "$info" --arg token "$token" --arg userId "$userId" '{
        Servers: [{
          Id: $info.Id,
          Name: $info.ServerName,
          address: "${jellyfinUrl}",
          AccessToken: $token,
          UserId: $userId,
          DateLastAccessed: "2001-01-01T00:00:00Z"
        }]
      }' | as_user tee ${jellyfinAddonData}/data.json > /dev/null

      # The add-on probes the server's Kodi Sync Queue plugin on start and,
      # finding none, shows a dialog before turning kodiCompanion off; the
      # same probe here sets it up front.
      companion=$(curl -sS --max-time 10 -w '\n%{http_code}' -H @<(echo "$header") \
        ${jellyfinUrl}/Jellyfin.Plugin.KodiSyncQueue/GetPluginSettings)
      case ''${companion##*$'\n'} in
        200) kodiCompanion=$(jq -r '.IsEnabled == true' <<< "''${companion%$'\n'*}") ;;
        404) kodiCompanion=false ;;
        *)
          echo "Unexpected response probing Kodi Sync Queue at ${jellyfinUrl}: $companion" >&2
          exit 1
          ;;
      esac

      settings=${jellyfinAddonData}/settings.xml
      if [[ ! -f $settings ]]; then
        echo '<settings version="2"></settings>' | as_user tee "$settings" > /dev/null
      fi
      set_setting() {
        as_user xmlstarlet ed -L \
          -d "//setting[@id=\"$1\"]" \
          -s /settings -t elem -n setting -v "$2" \
          -i '/settings/setting[last()]' -t attr -n id -v "$1" \
          "$settings"
      }
      set_setting SyncInstallRunDone true
      set_setting kodiCompanion "$kodiCompanion"
      # Add-on mode streams over HTTP. Native mode plays the server's own
      # filesystem paths, which do not exist on this host.
      set_setting useDirectPaths 0
    '';
  };

  # The add-on fills Kodi's Movies, TV Shows and Music Videos sections only
  # from libraries it has been told to sync; its own way of being told is the
  # first-run picker. Once its library thread is up (jellyfin_startup), every
  # video library missing from sync.json's whitelist is handed over in a
  # SyncLibrary notification on Kodi's local JSON-RPC. FullSync refuses with a
  # dialog while another sync runs, so a running sync (jellyfin_sync) defers
  # to the next start.
  jellyfinKodiLibraries = pkgs.writeShellApplication {
    name = "jellyfin-kodi-libraries";
    # The single-quoted jq programs reference jq variables ($label, $ids).
    excludeShellChecks = [ "SC2016" ];
    runtimeInputs = with pkgs; [
      curl
      jq
      socat
    ];
    text = ''
      rpc() {
        jq -cn "$@" | socat -t 2 - TCP:127.0.0.1:9090 | jq -c 'select(.id == 1)'
      }
      property() {
        rpc --arg label "Window(Home).Property($1)" \
          '{jsonrpc: "2.0", id: 1, method: "XBMC.GetInfoLabels", params: {labels: [$label]}}' |
          jq -r '.result[]'
      }

      for _ in $(seq 30); do
        if [[ $(property jellyfin_startup) == true ]]; then
          break
        fi
        sleep 1
      done
      if [[ $(property jellyfin_startup) != true ]]; then
        echo "The Jellyfin add-on's library thread did not start within 30 seconds" >&2
        exit 1
      fi
      if [[ $(property jellyfin_sync) == true ]]; then
        echo "A Jellyfin library sync is already running; deferring to the next start"
        exit 0
      fi

      server=$(jq '.Servers[0]' ${jellyfinAddonData}/data.json)
      address=$(jq -r .address <<< "$server")
      userId=$(jq -r .UserId <<< "$server")
      header="Authorization: MediaBrowser Token=\"$(jq -r .AccessToken <<< "$server")\""
      views=$(curl -fsS --max-time 10 -H @<(echo "$header") "$address/Users/$userId/Views")

      if [[ -f ${jellyfinAddonData}/sync.json ]]; then
        synced=$(jq -c '[.Whitelist[] | sub("^Mixed:"; "")]' ${jellyfinAddonData}/sync.json)
      else
        synced='[]'
      fi
      missing=$(jq -r --argjson synced "$synced" '
        [.Items[]
          | select(.CollectionType | IN("movies", "tvshows", "musicvideos"))
          | .Id
          | select(IN($synced[]) | not)]
        | join(",")' <<< "$views")
      if [[ -z $missing ]]; then
        exit 0
      fi

      echo "Syncing Jellyfin libraries $missing"
      rpc --arg ids "$missing" '{
        jsonrpc: "2.0", id: 1, method: "JSONRPC.NotifyAll",
        params: {sender: "plugin.video.jellyfin", message: "SyncLibrary", data: [{Id: $ids}]}
      }' | jq -e '.result == "OK"' > /dev/null
    '';
  };

  # A favourite's System.Exec inherits Kodi's environment, and Kodi's wrapper
  # prepends its own libraries to LD_LIBRARY_PATH; firefox-esr then loads
  # Kodi's older NSS and exits before opening a window. Each launcher drops
  # the wrapper's variables before handing over. The launched program takes
  # the screen under cage, and quitting it returns to Kodi.
  kodiLauncher =
    name: command:
    pkgs.writeShellApplication {
      name = "kodi-launch-${lib.toLower name}";
      text = ''
        unset LD_LIBRARY_PATH PYTHONPATH KODI_HOME
        exec ${lib.escapeShellArgs command}
      '';
    };

  # Netflix and Crunchyroll have no workable Kodi addon on NixOS, so each opens
  # in the Widevine-capable firefox-esr from the firefox module. Driving the
  # browser needs a keyboard or air-mouse — CEC input reaches Kodi, not the
  # browser surface.
  firefoxKiosk = url: [
    (lib.getExe' config.programs.firefox.package "firefox-esr")
    "--kiosk"
    url
  ];
  favouriteCommands = {
    Netflix = firefoxKiosk "https://www.netflix.com/browse";
    Crunchyroll = firefoxKiosk "https://www.crunchyroll.com";
    # Steam Big Picture from vampire's moonshine host, where "Steam" is the
    # application title services.moonshine declares.
    Steam = [
      "${config.security.wrapperDir}/moonlight"
      "stream"
      "vampire.clan"
      "Steam"
    ];
  };

  favourites = pkgs.writeText "favourites.xml" ''
    <favourites>
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: command:
        ''<favourite name="${name}">System.Exec("${lib.getExe (kodiLauncher name command)}")</favourite>''
      ) favouriteCommands
    )}
    </favourites>
  '';
in
{
  imports = [
    ./disko.nix
    ./impermanence.nix
  ];

  # ── Brew Module Configuration ─────────────────────────────────────

  brew = {
    common.enable = true;
    firefox.enable = true;
    pipewire.enable = true;
  };

  # ── Boot & Storage ────────────────────────────────────────────────

  boot = {
    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 20;
      };
      efi.canTouchEfiVariables = true;
    };
    kernelParams = [
      "nohibernate"
      # The board has no out-of-band management, so a wedged kernel otherwise
      # waits for someone at the power button. Oopses and soft lockups panic,
      # and a panic reboots after 10 seconds.
      "oops=panic"
      "softlockup_panic=1"
      "panic=10"
    ];
    supportedFilesystems = [
      "vfat"
      "zfs"
    ];
    initrd = {
      availableKernelModules = [
        "xhci_pci"
        "thunderbolt"
        "nvme"
        "usb_storage"
        "sd_mod"
      ];
      supportedFilesystems.zfs = true;
      systemd = {
        # Roll the root dataset back to its empty snapshot every boot, so the
        # system is reconstructed from the Nix store and /persist alone.
        services.rollback = {
          description = "Rollback ZFS datasets to a pristine state";
          serviceConfig.Type = "oneshot";
          unitConfig.DefaultDependencies = "no";
          wantedBy = [ "initrd.target" ];
          after = [ "zfs-import-zroot.service" ];
          requires = [ "zfs-import-zroot.service" ];
          before = [ "sysroot.mount" ];
          path = with pkgs; [ zfs ];
          script = ''
            zfs rollback -r zroot/root@empty && echo "rollback complete"
          '';
        };
        services.create-needed-for-boot-dirs = {
          after = lib.mkForce [ "rollback.service" ];
          wants = lib.mkForce [ "rollback.service" ];
        };
      };
    };
    kernelModules = [ "kvm-intel" ];
  };

  fileSystems = {
    "/persist" = {
      device = "zroot/persist";
      fsType = "zfs";
      neededForBoot = true;
    };
    "/persist/save" = {
      device = "zroot/persistSave";
      fsType = "zfs";
      neededForBoot = true;
    };
  };

  # ── Networking ────────────────────────────────────────────────────

  networking = {
    hostName = "shoggoth";
    # ZFS requires a stable 32-bit host id for pool ownership.
    hostId = "e55c00ec";
    networkmanager.enable = true;
  };

  # ── Hardware ──────────────────────────────────────────────────────

  # The RTL8156B USB ethernet adapter needs rtl_nic/rtl8156b-2.fw; without
  # it r8152 reports carrier but passes no traffic.
  hardware.enableRedistributableFirmware = true;

  # Iris Xe decodes H.264/HEVC/VP9/AV1 in hardware; iHD is the VA-API driver
  # Kodi and Firefox use for it.
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver
      vpl-gpu-rt
    ];
  };
  environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";

  # The HDMI expansion card's Parade PS186 exposes CEC as /dev/cecN. uaccess
  # hands the device to whoever holds the active seat (the cage user), so Kodi's
  # peripheral.libcec can drive the TV and read its remote.
  services.udev.extraRules = ''
    KERNEL=="cec[0-9]*", TAG+="uaccess", GROUP="video", MODE="0660"
  '';

  # ── Always-on ─────────────────────────────────────────────────────

  # iTCO_wdt resets the board when systemd stops petting it, which catches
  # hangs that never reach a panic, including a stalled reboot.
  systemd.settings.Manager = {
    RuntimeWatchdogSec = "30s";
    RebootWatchdogSec = "2min";
  };

  # A couch machine stays up so Kodi is already on the HDMI input when the TV
  # wakes; a TV that is off drops HPD and a Wayland compositor handed an
  # outputless card can fail to start.
  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };

  # ── Media session ─────────────────────────────────────────────────

  # cage is a single-application Wayland kiosk; it launches Kodi on tty1 at
  # boot and relogins it on exit, so the box never lands on a bare console.
  services.cage = {
    enable = true;
    user = config.brew.user;
    program = "${kodi}/bin/kodi-standalone";
  };
  # The getty module pulls autovt@tty1 into getty.target unless a display
  # manager owns tty1, and the cage module does not count as one. Every
  # switch-to-configuration then starts that getty, and cage's
  # Conflicts=getty@tty1 stops Kodi.
  systemd.targets.getty.wants = lib.mkForce [ ];
  # A TV that is off or on another input drops HDMI hotplug-detect, so cage
  # finds no output and exits; it then retries until the TV wakes and Kodi
  # comes up within one interval. StartLimitIntervalSec=0 keeps that retry
  # from ever tripping systemd's start-limit and giving up for good.
  systemd.services.cage-tty1 = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    startLimitIntervalSec = 0;
    serviceConfig = {
      Restart = lib.mkForce "always";
      RestartSec = lib.mkForce 10;
    };
  };

  clan.core.vars.generators.jellyfin-kodi = import ../../modules/homelab/_jellyfin-kodi-key.nix {
    inherit pkgs;
  };
  # Wanted rather than required: with the server unreachable, Kodi still
  # starts on the data.json persisted from the last successful run.
  systemd.services.jellyfin-kodi-login = {
    description = "Sign Kodi's Jellyfin add-on in with the shared API key";
    wantedBy = [ "cage-tty1.service" ];
    before = [ "cage-tty1.service" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    unitConfig.RequiresMountsFor = jellyfinAddonData;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe jellyfinKodiLogin;
    };
  };
  # Pulled in by every cage start, so a library added to Jellyfin later is
  # synced the next time Kodi starts.
  systemd.services.jellyfin-kodi-libraries = {
    description = "Sync Jellyfin's video libraries into Kodi";
    wantedBy = [ "cage-tty1.service" ];
    after = [ "cage-tty1.service" ];
    serviceConfig = {
      Type = "oneshot";
      User = config.brew.user;
      ExecStart = lib.getExe jellyfinKodiLibraries;
    };
  };

  # ── Users ─────────────────────────────────────────────────────────

  users.users.${config.brew.user} = {
    isNormalUser = true;
    shell = pkgs.zsh;
    hashedPassword = "$y$j9T$x.RDCNGwrERU4QtCPXuGB1$5hKCIlIQvWLFTiMI90EOCARUWWqUFDS2oXdYI8JrLe3";
    openssh.authorizedKeys.keyFiles = [
      ../../secrets/keys/collinarnett.pub
    ];
    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
    ];
  };

  programs.zsh.enable = true;
  programs.moonlight-qt = {
    enable = true;
    # No rtkit on this host, so this is the only way Moonlight can raise
    # the priority of its decode and audio threads.
    capSysNice = true;
  };

  environment.systemPackages = with pkgs; [
    libcec
    git
    wget
  ];

  # ── System ────────────────────────────────────────────────────────

  time.timeZone = "America/New_York";
  system.stateVersion = "25.11";

  # ── Home Manager ──────────────────────────────────────────────────

  home-manager.users.${config.brew.user} = {
    home.username = config.brew.user;
    home.homeDirectory = "/home/${config.brew.user}";

    # Kodi reads favourites.xml from userdata; this is where the Netflix and
    # Crunchyroll launcher entries live.
    home.file.".kodi/userdata/favourites.xml".source = favourites;

    home.stateVersion = "25.11";
    programs.home-manager.enable = true;
  };
}
