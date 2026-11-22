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
  kodi = pkgs.kodi-wayland.withPackages (
    kodiPkgs: with kodiPkgs; [
      jellyfin
      inputstream-adaptive
      sendtokodi
      upnext
    ]
  );

  # Netflix and Crunchyroll have no workable Kodi addon on NixOS, so each opens
  # in the Widevine-capable firefox-esr from the firefox module, fullscreen.
  # Launched from a Kodi favourite; closing the browser returns to Kodi, which
  # keeps running under cage. Driving the browser needs a keyboard or air-mouse
  # — CEC input reaches Kodi, not the browser surface.
  streamingSites = {
    "Netflix" = "https://www.netflix.com/browse";
    "Crunchyroll" = "https://www.crunchyroll.com";
  };
  streamLauncher =
    name: url:
    pkgs.writeShellApplication {
      name = "stream-${lib.toLower name}";
      runtimeInputs = [ config.programs.firefox.package ];
      text = "exec firefox-esr --kiosk ${lib.escapeShellArg url}";
    };
  launchers = lib.mapAttrs streamLauncher streamingSites;

  favourites = pkgs.writeText "favourites.xml" ''
    <favourites>
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: _:
        ''<favourite name="${name}">System.Exec("${launchers.${name}}/bin/stream-${lib.toLower name}")</favourite>''
      ) streamingSites
    )}
    </favourites>
  '';
in
{
  imports = [
    ./disko.nix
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
    initrd.availableKernelModules = [
      "xhci_pci"
      "thunderbolt"
      "nvme"
      "usb_storage"
      "sd_mod"
    ];
    kernelModules = [ "kvm-intel" ];
  };

  # ── Networking ────────────────────────────────────────────────────

  networking = {
    hostName = "shoggoth";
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
