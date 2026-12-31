{
  pkgs,
  config,
  lib,
  ...
}:
{
  imports = [
    ./disko.nix
    ./impermanence.nix
  ];

  # ── Brew Module Configuration ─────────────────────────────────────

  brew = {
    common.enable = true;
    desktop.enable = true;
    server.enable = true;
    codex.enable = true;

    # Waybar output switcher: speakers (analog line-out) and headphones
    # (optical S/PDIF) are mutually-exclusive profiles on the ALC1220, so each
    # entry flips the card profile before selecting its sink. Host-specific
    # (tied to this machine's codec), so it is enabled here rather than in the
    # desktop profile.
    audio-output.enable = true;
    audio-output.outputs = [
      {
        label = "Speakers";
        icon = builtins.fromJSON ''"\uf028"'';
        sink = "alsa_output.pci-0000_05_00.7.analog-stereo";
        card = "alsa_card.pci-0000_05_00.7";
        profile = "output:analog-stereo+input:analog-stereo";
      }
      {
        label = "Headphones";
        icon = builtins.fromJSON ''"\uf025"'';
        sink = "alsa_output.pci-0000_05_00.7.iec958-stereo";
        card = "alsa_card.pci-0000_05_00.7";
        profile = "output:iec958-stereo+input:analog-stereo";
      }
    ];

    claude-code.enable = true;
    infra = {
      enable = true;
      certificatePeriod = "2027";
    };
    # Publishes the WAN address so the phone can peer directly with this
    # machine's yggdrasil listener instead of relaying through a public
    # peer. The Verizon lease survives most reboots but not long outages.
    r53-ddns = {
      enable = true;
      # idm and fitness need public A records because Anthropic's connector
      # servers fetch their OAuth metadata, exchange tokens and (for
      # SparkyFitness) call the MCP endpoint over IPv4.
      hostnames = [
        "ygg"
        "idm"
        "fitness"
      ];
      domain = "trexd.dev";
      zoneId = "Z02841443N2C1YNW3LDOS";
    };
    radicle.enable = true;
    recap-timer.enable = true;
    beets.enable = true;
    k9s.enable = true;
    pcie-passthrough = {
      enable = true;
      user = "collin";
      platform = "amd";
      vfio-ids = [
        "10de:2204"
        "10de:1aef"
      ];
    };

    homelab = {
      domain = "trexd.dev";
      crowdsec.enable = true;
      searx.enable = true;
      nginx.enable = true;
      jellyfin.enable = true;
      kanidm.enable = true;
      kavita = {
        enable = true;
        libraries = [ "Books" ];
      };
      monica.enable = true;
      openproject.enable = true;
      grocy.enable = true;
      home-assistant.enable = true;
      zigbee = {
        enable = true;
        coordinatorInterface = "eno1";
        deviceNames = {
          "0x4ce175b6bb310000" = "Server Rack and Monitor";
          "0x4ce175b71ff80000" = "Router and ONT";
          "0x4ce175b6b6730000" = "Bedroom Desk";
          "0x4ce175b6bb510000" = "Bedroom Media Center";
          "0xa4c138518ea9d9d0" = "Couch Powerstrip";
        };
      };
      sparkyfitness.enable = true;
      homepage.enable = true;
      rqbit.enable = true;
      radicle = {
        enable = true;
        follow = [
          "did:key:z6MktbGDs1j1jKPXaTjvYawu2WFcCbtQQehxqa7gp6HGcdgn" # azathoth
          "did:key:z6MkfySG4RjARTz3owuuaF8mQfe9NJsGSz32omfKn1QCcp2E" # ghoul
          "did:key:z6MknS6p3YArG8sBcnSKAdS3GRMt2n3BqG2uQpVxrypq7mGg" # vampire
        ];
        seedRepositories = [
          "rad:z3PyS59SMW9PRoyz8MSpG2gXiPnq1" # toenail
          "rad:z32GXGHKik931wrEyv6HtHtdBmSco" # hof
        ];
      };
    };

    keychain = {
      keys = [
        "id_ed25519"
        "clan-gitea"
      ];
      extraFlags = [ "--systemd" ];
    };
    gh-token.enable = true;
    sway.outputs = {
      DP-4 = {
        bg = "${../../modules/sway/blackhole.jpg} fill";
        subpixel = "none";
        scale = "2";
      };
    };
    chromium.enable = true;
  };

  # ── Boot & Storage ────────────────────────────────────────────────

  boot = {
    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 30;
      };
      efi.canTouchEfiVariables = true;
    };
    kernelParams = [
      "nohibernate"
    ];
    initrd = {
      supportedFilesystems.zfs = true;
      systemd = {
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
          after = pkgs.lib.mkForce [ "rollback.service" ];
          wants = pkgs.lib.mkForce [ "rollback.service" ];
        };
      };
    };
    supportedFilesystems = [
      "vfat"
      "zfs"
    ];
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

  brew.claude-connectors = {
    enable = true;
    publicInterface = "eno2";
    lanSubnet = "192.168.1.0/24";
  };

  networking = {
    hostName = "azathoth";
    hostId = "20556d4b";
    firewall = {
      # Yggdrasil LAN multicast: beacons UDP 9001, peering listener TCP 5400.
      allowedUDPPorts = [ 9001 ];
      allowedTCPPorts = [ 5400 ];
    };
    nameservers = [
      "1.1.1.1"
      "9.9.9.9"
    ];
    hosts = {
      "127.0.0.1" = [
        "kubernetes"
      ];
    };
  };

  # clan-core disables wait-online, which lets network-online.target pass
  # before eno2 has a DHCP lease. oauth2-proxy resolves its OIDC issuer at
  # startup and exhausts its restart limit in that window, taking every
  # forward-auth vhost down until it is restarted by hand. anyInterface keeps
  # the unconnected wifi from stalling boot. eno1, the Zigbee coordinator's
  # link, is marked not required for online, so its static address does not
  # satisfy the wait on eno2's behalf.
  systemd.network.wait-online = {
    enable = lib.mkForce true;
    anyInterface = true;
  };

  # ── Hardware ──────────────────────────────────────────────────────

  hardware.graphics = {
    enable = true;
    # The display card is GFX8, whose DRM format modifiers need Linux 7.3.
    # RADV offers them on any kernel while radeonsi checks, so waypipe
    # proposes buffers Firefox cannot allocate and its window stays black.
    # The patch gives RADV the same check; drop it once the kernel is 7.3 or
    # Mesa makes the check itself.
    package = pkgs.mesa.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [
        ../../overlays/patches/mesa-radv-modifiers-need-kernel-support.patch
      ];
    });
  };

  # ── Users ─────────────────────────────────────────────────────────

  users.users.collin = {
    isNormalUser = true;
    extraGroups = [
      "video"
      "wheel"
      "libvirtd"
      "input"
      "audio"
      "docker"
      "adbusers"
      "multimedia"
      "aws"
      # Serial consoles, including kadath's over the headphone-jack UART.
      "dialout"
    ];
    shell = pkgs.zsh;
    hashedPassword = "$y$j9T$x.RDCNGwrERU4QtCPXuGB1$5hKCIlIQvWLFTiMI90EOCARUWWqUFDS2oXdYI8JrLe3";
    openssh.authorizedKeys.keyFiles = [
      ../../secrets/keys/collinarnett.pub
      ../../secrets/keys/ghoul.pub
      ../../secrets/keys/android.pub
    ];
  };

  programs.zsh.enable = true;
  programs.ssh.setXAuthLocation = true;

  # ── Services ──────────────────────────────────────────────────────

  services.emacs = {
    enable = true;
    defaultEditor = true;
    startWithGraphical = true;
  };

  services.openssh.settings.X11Forwarding = true;

  brew.toenail.enable = true;

  brew.grocy-mcp.enable = true;
  brew.home-assistant-mcp.enable = true;
  brew.monica-mcp.enable = true;
  brew.openproject-mcp.enable = true;

  # Sol Reader serial ports (normal mode and its USB JTAG programming mode):
  # the uaccess tag grants the seated user an ACL on the device nodes. The
  # rules must be numbered below 73, where systemd's seat rules resolve the
  # tag.
  services.udev.packages = [
    (pkgs.writeTextFile {
      name = "solreader-udev-rules";
      destination = "/etc/udev/rules.d/70-solreader.rules";
      text = ''
        SUBSYSTEM=="tty", ATTRS{idVendor}=="303a", ATTRS{idProduct}=="4002", TAG+="uaccess"
        SUBSYSTEM=="tty", ATTRS{idVendor}=="303a", ATTRS{idProduct}=="1001", TAG+="uaccess"
      '';
    })
  ];

  systemd.tmpfiles.rules = [
    # Movie library for Jellyfin; setgid so rips created by collin inherit
    # the multimedia group that jellyfin reads through.
    "d /media/movies 2770 collin multimedia - -"
    # The home directory is wiped at boot. sshd's xauth adds forwarded X11
    # cookies to this file and warns on every first login if it is missing.
    "f /home/collin/.Xauthority 0600 collin users - -"
  ];

  virtualisation.docker.enable = true;
  virtualisation.oci-containers.backend = "docker";

  documentation.dev.enable = true;

  # ── Nix Settings ──────────────────────────────────────────────────

  # azathoth is the build host for kadath, an aarch64 phone. Registering
  # qemu-aarch64 with binfmt_misc adds aarch64-linux to extra-platforms, so
  # the parts of that closure the binary cache does not serve are built here.
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  nix.settings = {
    trusted-users = [ "collin" ];
    netrc-file = "/etc/nix/netrc";
    extra-sandbox-paths = [
      "/etc/nix/netrc"
    ];
  };

  # ── Programs & Packages ───────────────────────────────────────────

  programs.obs-studio.enable = true;
  programs.nh = {
    enable = true;
    clean.enable = true;
    clean.extraArgs = "--keep-since 4d --keep 3";
    flake = "/home/collin/brew";
  };
  programs.kdeconnect.enable = true;
  programs.moonlight-qt = {
    enable = true;
    # No rtkit on this host, so this is the only way Moonlight can raise
    # the priority of its decode and audio threads.
    capSysNice = true;
  };

  # ── System ────────────────────────────────────────────────────────

  time.timeZone = "America/New_York";
  facter.reportPath = ./facter.json;
  system.stateVersion = "24.11";

  # ── Home Manager ──────────────────────────────────────────────────

  home-manager.users.${config.brew.user} = {
    home.username = "collin";
    home.homeDirectory = "/home/collin";
    home.sessionVariables = {
      GH_TOKEN = "$(cat ${config.clan.core.vars.generators.gh_token.files.gh_token.path})";
      GPG_TTY = "$(tty)";
    };

    brew.crawl.enable = true;
    # Couch viewing distance: 18pt gives a 127-column grid on the scale-2
    # DP-4 output.
    brew.ghostty.fontSize = 18;
    brew.tangaria.enable = true;

    # Reads Walmart cookies from this machine's Firefox profile, so it
    # only works where that session lives.
    brew.walmart-mcp.enable = true;
    brew.nutrition-mcp.enable = true;
    brew.proton-mail = {
      enable = true;
      address = "collin@arnett.it";
    };
    brew.proton-calendar.enable = true;
    brew.signal.enable = true;

    home.packages = with pkgs; [
      alejandra
      bash-language-server
      bibata-cursors
      clang-tools

      cloc
      dconf
      fastfetch
      fd
      forge-mtg
      freetube
      graphviz
      hledger
      httpie
      hunspellDicts.en_US
      imv
      iommu-groups
      jq
      languagetool
      lightpanda
      makemkv
      # TEMP: openjdk25-wakefield (its JDK) fails a /build/-reference check under
      # nixpkgs 26.11; re-enable once overlays/default.nix openjdk override is fixed.
      # leiningen
      nixd
      nix-output-monitor
      nix-tree
      nixfmt
      nixpkgs-review
      pciutils
      pinta
      ruff
      statix
      tealdeer
      texliveFull
      usbutils
      wget
      whipper
      xplr
      zip
    ];

    home.stateVersion = "24.11";
    programs.home-manager.enable = true;
  };
}
