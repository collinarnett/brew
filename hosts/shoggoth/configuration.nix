{
  config,
  pkgs,
  lib,
  ...
}:
let
  # Kodi is the 10-foot interface. Jellyfin is a first-class addon; the
  # inputstream/sendtokodi/upnext addons cover adaptive streams, phone-to-Kodi
  # casting, and next-episode prompts, and joystick (peripheral.joystick)
  # reads gamepads such as the Xbox controller.
  kodi =
    (pkgs.kodi-wayland.withPackages (
      kodiPkgs:
      with kodiPkgs;
      [
        jellyfin
        inputstream-adaptive
        sendtokodi
        upnext
        joystick
      ]
      ++ [
        (toKodiAddon estuaryDracula)
        # Outranks Estuary's own Pointer.xml in the merged environment.
        (lib.hiPrio (toKodiAddon estuaryPointer))
        # Lists the Moonlight hosts' games, with box art, under the Games
        # section and starts them with `moonlight stream`.
        (buildKodiAddon rec {
          pname = "moonlight-qt";
          namespace = "plugin.program.moonlight-qt";
          version = "0.6.0";
          src = pkgs.fetchFromGitHub {
            owner = "veldenb";
            repo = namespace;
            rev = "v${version}";
            hash = "sha256-Q0MkY2n0rq8ESCxwfE2jIJKewQAxkkYU1nxirGUKkGY=";
          };
        })
      ]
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

          # Kodi suspends the machine when the TV reports standby over CEC
          # unless told otherwise, and a suspended shoggoth stays off the
          # network until someone presses its power button. The default action
          # becomes None (string 36028).
          #
          # The TV goes into CEC standby when Kodi's screensaver starts, which
          # by default is after 15 idle minutes. Kodi skips the standby while a
          # video plays, paused included. On Wayland Kodi defaults its
          # screensaver to None, leaving idle to the compositor, which under
          # cage never fires; the screensaver is chosen in Kodi's own settings
          # (Interface > Screensaver) and kept in its profile.
          #
          # These defaults stay changeable in the UI.
          rm $out/share/kodi/system/peripherals.xml
          sed -e 's/\(key="standby_pc_on_tv_standby" type="enum" value="\)13011"/\136028"/' \
            -e 's/\(key="cec_standby_screensaver" type="bool" value="\)0"/\11"/' \
            $kodiSystem/peripherals.xml > $out/share/kodi/system/peripherals.xml
          grep -q 'key="cec_standby_screensaver" type="bool" value="1"' \
            $out/share/kodi/system/peripherals.xml
          grep -q 'key="standby_pc_on_tv_standby" type="enum" value="36028"' \
            $out/share/kodi/system/peripherals.xml
          rm $out/share/kodi/system/settings
          mkdir $out/share/kodi/system/settings
          ln -s $kodiSystem/settings/* $out/share/kodi/system/settings/
          rm $out/share/kodi/system/settings/settings.xml
          sed '/id="screensaver.time"/,/<\/default>/s|<default>3</default>|<default>15</default>|' \
            $kodiSystem/settings/settings.xml > $out/share/kodi/system/settings/settings.xml
          grep -A2 'id="screensaver.time"' $out/share/kodi/system/settings/settings.xml \
            | grep -q '<default>15</default>'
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

  # Netflix and Crunchyroll lay out at 1080p proportions on the 4K TV,
  # readable from across the room.
  tvScale = 2;
  tvSink = "alsa_output.pci-0000_00_1f.3.hdmi-stereo";
  pointerCursor = config.home-manager.users.${config.brew.user}.home.pointerCursor;

  # Estuary draws its own pointer image. This Pointer.xml draws the cursor
  # theme's arrow instead, from its smallest image of at least the pointer
  # cursor size (or its largest), at that size and shifted so the theme's
  # hotspot sits on the pointer position. Kodi draws the pointer window
  # without skin scaling, so its sizes are screen pixels.
  estuaryPointer =
    pkgs.runCommand "estuary-pointer-${pointerCursor.name}" { nativeBuildInputs = [ pkgs.xcur2png ]; }
      ''
        skin=$out/share/kodi/addons/skin.estuary
        mkdir -p $skin/xml $skin/media
        xcur2png -q -d . -c images.conf \
          ${pointerCursor.package}/share/icons/${pointerCursor.name}/cursors/left_ptr
        read -r size xhot yhot image _ < <(
          grep -v '^#' images.conf | sort -n |
            awk '$1 >= ${toString pointerCursor.size} { print; found = 1; exit } { last = $0 } END { if (!found) print last }'
        )
        cp "$image" $skin/media/pointer-${pointerCursor.name}.png
        pixels=${toString pointerCursor.size}
        left=$(( -xhot * pixels / size ))
        top=$(( -yhot * pixels / size ))
        {
          echo '<?xml version="1.0" encoding="UTF-8"?>'
          echo '<window><controls>'
          for id in 1 2 3 4; do
            echo "<control type=\"image\" id=\"$id\"><left>$left</left><top>$top</top><width>$pixels</width><height>$pixels</height><texture>$skin/media/pointer-${pointerCursor.name}.png</texture></control>"
          done
          echo '</controls></window>'
        } > $skin/xml/Pointer.xml
      '';

  # Kodi keeps counting idle time while another program covers it, and its
  # screensaver puts the TV into standby. A program launched from Kodi holds
  # that timer for as long as it plays video.
  holdKodiScreensaver = pkgs.writeShellApplication {
    name = "hold-kodi-screensaver";
    text = ''
      case "$1" in
        true | false) ;;
        *)
          echo "usage: hold-kodi-screensaver true|false" >&2
          exit 2
          ;;
      esac
      ${pkgs.kodi-wayland}/bin/kodi-send --action="InhibitScreensaver($1)" >/dev/null
    '';
  };

  # A favourite's System.Exec inherits Kodi's environment, and Kodi's wrapper
  # prepends its own libraries to LD_LIBRARY_PATH; firefox-esr then loads
  # Kodi's older NSS and exits before opening a window. Each launcher drops
  # the wrapper's variables before handing over. Firefox takes the screen
  # under cage, and quitting it returns to Kodi.
  #
  # Netflix and Crunchyroll have no workable Kodi addon on NixOS, so each opens
  # in the Widevine-capable firefox-esr from the firefox module. Driving the
  # browser needs a keyboard or air-mouse — CEC input reaches Kodi, not the
  # browser surface. Firefox reports playback through MPRIS, and the launcher
  # holds Kodi's idle timer while it reports Playing.
  firefoxKiosk =
    name: url:
    pkgs.writeShellApplication {
      name = "kodi-launch-${lib.toLower name}";
      runtimeInputs = [
        pkgs.playerctl
        holdKodiScreensaver
      ];
      text = ''
        unset LD_LIBRARY_PATH PYTHONPATH KODI_HOME
        exec {statuses}< <(playerctl --player=firefox --follow status)
        playerctl=$!
        while read -r -u "$statuses" status; do
          if [ "$status" = Playing ]; then
            hold-kodi-screensaver true
          else
            hold-kodi-screensaver false
          fi
        done &
        watcher=$!
        trap 'hold-kodi-screensaver false; kill "$watcher" "$playerctl"' EXIT
        ${lib.getExe' config.programs.firefox.package "firefox-esr"} --kiosk ${lib.escapeShellArg url}
      '';
    };
  # Estuary draws a favourite's thumb over a tile in the skin's own colours,
  # as it does an add-on's icon, so each card is the service's mark on a
  # transparent square. Kodi draws PNG but not SVG. The marks come from
  # Wikimedia Commons.
  favouriteCard =
    name: mark:
    pkgs.runCommand "kodi-favourite-${lib.toLower name}.png"
      {
        nativeBuildInputs = with pkgs; [
          librsvg
          imagemagick
        ];
      }
      ''
        rsvg-convert --width 360 --height 360 --keep-aspect-ratio --output mark.png ${mark}
        magick -size 512x512 xc:none mark.png -gravity center -composite $out
      '';
  favouriteServices = {
    Netflix = {
      url = "https://www.netflix.com/browse";
      mark = pkgs.fetchurl {
        url = "https://upload.wikimedia.org/wikipedia/commons/1/18/Netflix_2016_N_logo.svg";
        hash = "sha256-ujoCermZ28mP/d7ecoiWtMIJIYRfqtX3meCO1uRQo70=";
      };
    };
    Crunchyroll = {
      url = "https://www.crunchyroll.com";
      # Commons carries the current mark in white only; it is drawn in the
      # orange of Crunchyroll's 2024 logo.
      mark = pkgs.runCommand "crunchyroll-mark.svg" { } ''
        sed 's/fill:#FFFFFF;/fill:#FF5E00;/' ${
          pkgs.fetchurl {
            url = "https://upload.wikimedia.org/wikipedia/commons/8/8a/Crunchyroll-Icon-White.svg";
            hash = "sha256-Cgtwx7TUZet4QizRARllZtx/hc+b/Aw22FZKMxgQAPM=";
          }
        } > $out
        grep -q 'fill:#FF5E00;' $out
      '';
    };
  };

  favourites = pkgs.writeText "favourites.xml" ''
    <favourites>
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: service:
        ''<favourite name="${name}" thumb="${favouriteCard name service.mark}">System.Exec("${lib.getExe (firefoxKiosk name service.url)}")</favourite>''
      ) favouriteServices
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
  programs.firefox.preferences."layout.css.devPixelsPerPx" = toString tvScale;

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
      # USB link power management on the RTL8156B (Framework's ethernet
      # expansion card chip) disconnects it from the bus; "k" disables LPM
      # for that device only.
      "usbcore.quirks=0bda:8156:k"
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
    networkmanager = {
      enable = true;
      # Some boots the ethernet adapter gets carrier but no DHCP lease.
      # NetworkManager logs only warnings by default, which records the
      # timeout and nothing else; INFO adds device state changes and DHCP
      # TRACE adds each packet sent and received.
      logLevel = "INFO";
      settings.logging.domains = "DEFAULT,DHCP:TRACE";
    };
  };

  # ── Hardware ──────────────────────────────────────────────────────

  # r8152 loads rtl_nic/rtl8156b-2.fw into the RTL8156B USB ethernet adapter.
  hardware.enableRedistributableFirmware = true;

  # nixos-hardware's laptop profile turns on TLP, whose USB autosuspend
  # covers the ethernet adapter. Autosuspend is a known cause of RTL8156B
  # adapters reporting carrier while passing no traffic, and an always-on
  # box has no battery for it to save.
  services.tlp.enable = false;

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

  # The bare mainboard has no speakers, but its codec still reports a
  # speaker route of unknown availability, which ties with the connected
  # HDMI route in WirePlumber's profile ranking and wins on priority. The
  # card gets the HDMI mappings of PipeWire's default profile set only, so
  # the profile chosen is the one whose HDMI port has the TV.
  services.pipewire.wireplumber.extraConfig."51-hdmi-only" = {
    "monitor.alsa.rules" = [
      {
        matches = [ { "device.name" = "alsa_card.pci-0000_00_1f.3"; } ];
        actions.update-props."device.profile-set" = toString (
          pkgs.runCommand "hdmi-only.conf" { } ''
            awk '/^\[/ { keep = /^\[General\]/ || /^\[Mapping hdmi-/ } keep' \
              ${config.services.pipewire.package}/share/alsa-card-profile/mixer/profile-sets/default.conf > $out
            grep -q '^\[Mapping hdmi-stereo\]' $out
          ''
        );
      }
    ];
  };

  # A USB device with a headphone output, such as a microphone, otherwise
  # outranks the TV and becomes the default sink, and Kodi then plays into it.
  services.pipewire.wireplumber.extraConfig."53-tv-default-sink" = {
    "monitor.alsa.rules" = [
      {
        matches = [ { "node.name" = tvSink; } ];
        actions.update-props = {
          "priority.session" = 3000;
          "priority.driver" = 3000;
        };
      }
    ];
  };

  # The TV goes silent whenever the HDMI PCM is closed and reopened, and the
  # boot-time suspend only fixes the PCM that is open across it. WirePlumber
  # closes an idle sink's PCM after 5 s, which happens between videos.
  services.pipewire.wireplumber.extraConfig."54-tv-never-suspend" = {
    "monitor.alsa.rules" = [
      {
        matches = [ { "node.name" = tvSink; } ];
        actions.update-props."session.suspend-timeout-seconds" = 0;
      }
    ];
  };

  # The TV remote sets the loudness; PipeWire passes audio through at full scale.
  services.pipewire.wireplumber.extraConfig."52-full-volume" = {
    "wireplumber.settings"."device.routes.default-sink-volume" = 1.0;
  };

  # Tiger Lake's display audio reaches the Samsung TV as silence after boot,
  # and again whenever the HDMI audio device is closed and reopened, although
  # ALSA plays and PipeWire's streams run. This is thesofproject/linux#5983,
  # which has no kernel fix. A suspend of 10 seconds, taken while the device
  # plays, restores sound until the device next closes; suspends of 2 to 4
  # seconds, or one taken while the device is closed, leave it silent.
  # AUD_DP_DIP_STATUS (0x65f20) reads 0x00492482 while the TV receives sound.
  # It also reads other values for a moment while sound plays, and a suspend
  # during playback drops Kodi's stream from Jellyfin and ends the video, so
  # the guard suspends only after two silent reads 5 seconds apart.
  #
  # After such a suspend PipeWire's TV sink can stop starting: streams stay
  # linked to it in state "init" while the kernel opens the device without
  # error. Restarting PipeWire, and then Kodi, whose audio engine does not
  # reconnect to a restarted PipeWire, clears it.
  #
  # The suspend also drops the CEC logical address, which Kodi's libcec does
  # not claim again. Claiming it without remote-control passthrough keeps the
  # kernel's CEC input device from sending each remote key a second time.
  systemd.services.tv-audio-guard = {
    description = "Keep the TV's HDMI audio audible";
    wantedBy = [ "multi-user.target" ];
    after = [ "cage-tty1.service" ];
    path = [
      config.services.pipewire.package
    ]
    ++ (with pkgs; [
      gawk
      intel-gpu-tools
      jq
      util-linux
      v4l-utils
    ]);
    serviceConfig.Restart = "on-failure";
    script = ''
      user=${config.brew.user}
      runtime=/run/user/$(id -u "$user")
      audible=0x00492482

      hdmi_playing() {
        for pcm in /proc/asound/card*/pcm*p; do
          grep -q '^name: HDMI' "$pcm/info" &&
            grep -qx 'state: RUNNING' "$pcm"/sub*/status && return 0
        done
        return 1
      }

      dip_status() {
        intel_reg read 0x65f20 | awk '{ print $NF }'
      }

      sink_link_states() {
        timeout 5 runuser -u "$user" -- env XDG_RUNTIME_DIR="$runtime" pw-dump |
          jq -r --arg sink ${tvSink} '
            (map(select(.type == "PipeWire:Interface:Node"
                        and .info.props["node.name"] == $sink)) | first | .id) as $id
            | .[]
            | select(.type == "PipeWire:Interface:Link" and .info["input-node-id"] == $id)
            | .info.state'
      }

      claim_cec() {
        for dev in /dev/cec*; do
          for _ in $(seq 5); do
            sleep 2
            cec-ctl -d "$dev" --playback --osd-name Kodi --no-rc-passthrough >/dev/null &&
              cec-ctl -d "$dev" | grep -qE 'Logical Address +: [0-9]' && break
          done
        done
      }

      # A recovery can itself leave TV audio broken, so at most four run in
      # any 15 minutes.
      recoveries=()
      held=0
      may_recover() {
        local now recent=() t
        now=$(date +%s)
        for t in "''${recoveries[@]}"; do
          (( now - t < 900 )) && recent+=("$t")
        done
        recoveries=("''${recent[@]}")
        if (( ''${#recoveries[@]} >= 4 )); then
          (( held )) || echo "four recoveries in 15 minutes; holding off" >&2
          held=1
          return 1
        fi
        held=0
        recoveries+=("$now")
      }

      stuck=0
      silent=0
      while sleep 5; do
        if sink_link_states | grep -qxE 'init|negotiating|allocating|error'; then
          stuck=$((stuck + 1))
        else
          stuck=0
        fi
        if hdmi_playing && status=$(dip_status) && [ "$status" != "$audible" ]; then
          echo "AUD_DP_DIP_STATUS reads $status while HDMI plays"
          silent=$((silent + 1))
        else
          silent=0
        fi
        if (( stuck >= 2 )); then
          stuck=0
          silent=0
          if may_recover; then
            echo "streams stuck starting on the TV sink; restarting PipeWire and Kodi"
            systemctl --user -M "$user@" restart pipewire pipewire-pulse wireplumber
            systemctl restart cage-tty1
          fi
        elif (( silent >= 2 )); then
          silent=0
          if may_recover; then
            echo "TV receives silence; suspending for 10 s"
            rtcwake -m mem -s 10
            claim_cec
          fi
        fi
      done
    '';
  };

  # A boot entry that leaves TV audio silent, for testing recoveries other
  # than the suspend. A suspend also stops a USB microphone on the dongle
  # from capturing until it is replugged.
  specialisation.no-tv-audio-suspend.configuration = {
    systemd.services.tv-audio-guard.enable = false;
  };

  # PipeWire and WirePlumber log the ALSA devices, node states and links at
  # debug level, so the journal shows why the TV sink stops starting.
  services.pipewire.extraConfig.pipewire."60-debug-tv-sink"."context.properties"."log.level" =
    "spa.alsa:D,pw.node:D,pw.link:D";
  services.pipewire.wireplumber.extraConfig."60-debug-tv-sink"."context.properties"."log.level" =
    "spa.alsa:D,s-monitors:D,s-node:D,s-linking:D";

  # Xbox controllers over Bluetooth. The nixpkgs package ships only the
  # kernel module; xpadneo's udev rules bind supported controllers to it,
  # give the seat user its input device, and hide the raw HID node so games
  # do not read both.
  hardware.xpadneo.enable = true;
  services.udev.packages = [
    (pkgs.runCommand "xpadneo-udev-rules" { } ''
      mkdir -p $out/lib/udev/rules.d
      cp ${config.boot.kernelPackages.xpadneo.src}/hid-xpadneo/etc-udev-rules.d/*.rules $out/lib/udev/rules.d/
    '')
  ];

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
    # cage, Firefox and Moonlight draw the desktop cursor theme at the TV
    # pointer size.
    environment = {
      XCURSOR_THEME = pointerCursor.name;
      XCURSOR_SIZE = toString pointerCursor.size;
    };
    # Moonlight starts from its Kodi add-on through `systemd-run --user`, so
    # it reaches cage's display and cursor theme only when the user manager
    # has them.
    #
    # On SIGTERM cage disconnects its clients, which often crashes Kodi, and
    # then waits for its child without a timeout. kodi-standalone would
    # relaunch the crashed Kodi into a compositor that no longer answers,
    # holding the stop until systemd's SIGKILL 90 seconds later. Kodi runs
    # directly instead, and Restart=always on cage-tty1 brings the session
    # back after a crash.
    program = lib.getExe (
      pkgs.writeShellApplication {
        name = "kodi-session";
        runtimeInputs = [ pkgs.systemd ];
        text = ''
          systemctl --user import-environment WAYLAND_DISPLAY XCURSOR_THEME XCURSOR_SIZE
          exec ${kodi}/bin/kodi --standalone
        '';
      }
    );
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

    # The Dracula GTK theme and the desktop cursor theme, which Kodi, cage and
    # Firefox draw.
    brew.gtk.enable = true;
    # Pointer size in TV pixels, readable from across the room. Kodi, cage and
    # Firefox all draw the pointer at this size.
    home.pointerCursor.size = 96;

    # Kodi reads favourites.xml from userdata; this is where the Netflix and
    # Crunchyroll launcher entries live.
    home.file.".kodi/userdata/favourites.xml".source = favourites;

    # plugin.program.moonlight-qt downloads its own Moonlight unless this path
    # holds one, and has no setting to use the system's.
    home.file.".kodi/userdata/addon_data/plugin.program.moonlight-qt/moonlight-qt/bin/moonlight-qt".source =
      config.home-manager.users.${config.brew.user}.lib.file.mkOutOfStoreSymlink
        "${config.security.wrapperDir}/moonlight";
    # The add-on runs this in place of its own bootstrap, which prepares the
    # Moonlight it downloads. The add-on reads the game list and box art from
    # Moonlight's config and cache under this HOME. Kodi's idle timer is held
    # for as long as Moonlight runs.
    #
    # Streams run at the TV's native 4K60, so the TV does not rescale them.
    # 150 Mb/s is the most Moonlight offers without its experimental unlock.
    # HEVC is the best codec vampire's RTX 3090 encodes. Frame pacing holds
    # back frames that arrive early, which only works with V-sync on. These
    # flags apply to the one stream and are not saved to Moonlight's config.
    home.file.".kodi/userdata/addon_data/plugin.program.moonlight-qt/bootstrap_moonlight-qt.local.sh".text =
      ''
        export HOME="$ADDON_PROFILE_PATH/moonlight-home"
        ${lib.getExe holdKodiScreensaver} true
        trap '${lib.getExe holdKodiScreensaver} false' EXIT
        if [ "$1" = stream ]; then
          set -- "$@" --resolution 3840x2160 --fps 60 --bitrate 150000 \
            --video-codec HEVC --vsync --frame-pacing
        fi
        ${config.security.wrapperDir}/moonlight "$@"
      '';

    # peripheral.joystick ships a map for the Xbox Wireless Controller as
    # other drivers present it, with 15 buttons. xpadneo reports 11, so Kodi
    # finds no map and asks for one. The bundled map only uses buttons 0-10,
    # which xpadneo numbers the same way (A B X Y LB RB View Menu Xbox LS RS,
    # in event-code order), so the 11-button map is that file with its count.
    home.file.".kodi/userdata/addon_data/peripheral.joystick/resources/buttonmaps/xml/linux/Xbox_Wireless_Controller_11b_9a.xml".source =
      pkgs.runCommand "Xbox_Wireless_Controller_11b_9a.xml" { } ''
        sed 's/buttoncount="15"/buttoncount="11"/' \
          ${pkgs.kodiPackages.joystick}/share/kodi/addons/peripheral.joystick/resources/buttonmaps/xml/linux/Xbox_Wireless_Controller_15b_9a.xml \
          > $out
        grep -q 'buttoncount="11"' $out
      '';

    home.stateVersion = "25.11";
    programs.home-manager.enable = true;
  };
}
