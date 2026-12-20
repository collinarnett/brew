{
  config,
  pkgs,
  ...
}:
{
  networking.hostName = "kadath";

  # Building natively for the device lets cache.nixos.org serve the bulk of
  # the closure. nixpkgs.localSystem follows hostPlatform, so Mobile NixOS
  # sees a non-cross target and leaves nixpkgs.crossSystem alone; only its
  # own kernel, initrd and firmware derivations are built here.
  nixpkgs.hostPlatform = "aarch64-linux";

  # ── Brew Module Configuration ─────────────────────────────────────

  brew = {
    common.enable = true;
    handheld.enable = true;
  };

  # ── Kernel ────────────────────────────────────────────────────────

  # The keyboard case is an I2C device at address 0x15, and megi's device
  # tree already describes it, but Mobile NixOS ships the driver turned off
  # so nothing binds to the client.
  #
  # It has to be built in rather than built as a module: this kernel's
  # install step keeps only the image and the device trees, so the modules
  # tree holds modules.builtin and nothing else, and a driver asked for as a
  # module is compiled and then thrown away. Building it in also pulls in
  # CRC8, which the driver selects and which is itself configured as a
  # module here.
  mobile.kernel.structuredConfig = [
    (
      helpers: with helpers; {
        KEYBOARD_PINEPHONE = yes;
      }
    )
  ];

  # ── Firmware ──────────────────────────────────────────────────────

  # The Bluetooth adapter hangs off a UART and is probed 1.6 seconds into
  # boot, while stage-2 only points the firmware loader at the system
  # closure later, so rtl8723cs_xx_fw.bin is missing at exactly the moment
  # it is asked for and the adapter comes up with no controller. Staging
  # the same firmware into the initrd puts it at /lib/firmware, where the
  # loader looks by default, before anything probes. The device module
  # populates mobile.device.firmware but not this.
  mobile.boot.stage-1.firmware = [ config.mobile.device.firmware ];

  # ── Storage ───────────────────────────────────────────────────────

  # The Mobile NixOS installer wrote this root filesystem to the eMMC.
  #
  # The boot partition (mmcblk2p1, label mobile-nixos-boot) is a whole
  # filesystem image built by mobile.outputs.u-boot.boot-partition and
  # written with dd, not a mount NixOS populates. It carries a bootstrap
  # kernel and the stage-0 initrd, which kexecs into the kernel of the
  # generation recorded in /nix/var/nix/profiles/system. Kernel upgrades
  # therefore arrive with the system closure and need no partition rewrite.
  fileSystems."/" = {
    device = "/dev/disk/by-uuid/b9eb9435-eb1e-4e7a-af10-76f3a91f514c";
    fsType = "ext4";
  };

  # 3 GiB of RAM and no swap partition on the device.
  zramSwap.enable = true;

  # clan supplies the machine ID on the kernel command line and renders
  # /etc/machine-id from the Nix store, so systemd boots with a transient
  # copy over a read-only file. The commit unit exists to write that copy
  # back to disk, which can only ever fail here, and the ID is already
  # stable without it.
  systemd.suppressedSystemUnits = [ "systemd-machine-id-commit.service" ];

  # ── Hardware ──────────────────────────────────────────────────────

  powerManagement.enable = true;
  hardware.bluetooth.enable = true;

  # The three front indicator LEDs are separate single-colour class devices
  # with no default behaviour beyond the device tree asking for the green one
  # to be lit whenever the kernel is up, which says nothing and never goes
  # out. The PMIC driver registers triggers that follow charge state in
  # hardware, so the pair below costs no userspace: red while charging, green
  # once full, and nothing lit in between.
  #
  # feedbackd is the other writer of these attributes: its udev rules claim
  # every `*:indicator` LED and run fbd-ledctrl to set the trigger to
  # `pattern`, so it can drive them itself. Taking two of them back has to be
  # ordered against that, and only one mechanism can be:
  #
  #   - An `ATTR{trigger}=` assignment loses, whatever rule file it is in,
  #     because udev performs assignments while matching rules but defers
  #     every RUN program to the end of event processing.
  #   - boot.kernel.sysfs loses too: its systemd path unit fires the moment
  #     the attribute appears, which is the same moment udev is handling the
  #     device, with no ordering between the two.
  #   - A RUN program in a 99- rule wins, because udev runs RUN programs in
  #     the order the rules were read and these are read after feedbackd's.
  #
  # Red keeps its panic-indicator property regardless: that is a flag on the
  # LED rather than a trigger, so the kernel still lights it on a panic.
  # Blue is left to feedbackd.
  services.udev.extraRules =
    let
      claim =
        led: trigger:
        ''ACTION=="add", SUBSYSTEM=="leds", KERNEL=="${led}", RUN+="${pkgs.bash}/bin/sh -c 'echo ${trigger} > %S%p/trigger'"'';
    in
    ''
      ${claim "red:indicator" "axp20x-battery-charging"}
      ${claim "green:indicator" "axp20x-battery-full"}
    '';

  # ── Modem ─────────────────────────────────────────────────────────

  # Nothing in this kernel manages the EG25's power: Mobile NixOS patches the
  # modem-power node out of the device tree precisely so that this daemon can
  # own the power, reset and status lines instead. Left to itself the modem
  # comes up once and then stays at full power for the life of the boot, is
  # never recovered after a firmware crash, and is not quiesced before a
  # suspend it has to survive.
  #
  # The package carries both the unit and a per-device configuration chosen
  # from the device tree's compatible string. systemd.packages places the
  # unit without acting on its install section, hence the explicit wantedBy.
  systemd.packages = [ pkgs.eg25-manager ];
  systemd.services.eg25-manager.wantedBy = [ "multi-user.target" ];

  # Puts the modem's USB interface into runtime suspend and marks it as a
  # wakeup source, which is what lets an incoming call interrupt deep sleep
  # rather than be missed until something else wakes the phone.
  services.udev.packages = [ pkgs.eg25-manager ];

  # ── Audio ─────────────────────────────────────────────────────────

  # Three ALSA cards register at boot: the sun8i codec that is actually wired
  # to the speaker, a loopback card for routing audio to the modem during a
  # call, and a dummy card. All three are compiled into the kernel, so none
  # can be left unloaded, and the loopback arrives with the same session
  # priority as the codec, which leaves the default sink on whichever
  # WirePlumber enumerated first. It picks the loopback, so every sound the
  # phone makes is played into a card with nothing on the other end. Demoting
  # the two virtual cards leaves the codec the only plausible default while
  # keeping the loopback available for call audio.
  services.pipewire.wireplumber.extraConfig."50-handheld-audio" = {
    "monitor.alsa.rules" = [
      {
        matches = [
          { "node.name" = "~alsa_(output|input)\\.platform-snd_aloop\\..*"; }
          { "node.name" = "~alsa_(output|input)\\.platform-snd_dummy\\..*"; }
        ];
        actions.update-props = {
          "priority.session" = 100;
          "priority.driver" = 100;
        };
      }
    ];
  };

  # NetworkManager owns the Wi-Fi so the network can be changed from the
  # device itself. The USB gadget interfaces belong to Mobile NixOS.
  networking.networkmanager = {
    enable = true;
    unmanaged = [
      "rndis0"
      "usb0"
    ];
  };

  # ── Users ─────────────────────────────────────────────────────────

  users.users.${config.brew.user} = {
    isNormalUser = true;
    description = "Collin";
    uid = 1000;
    shell = pkgs.zsh;
    hashedPassword = "$y$j9T$x.RDCNGwrERU4QtCPXuGB1$5hKCIlIQvWLFTiMI90EOCARUWWqUFDS2oXdYI8JrLe3";
    extraGroups = [
      "dialout"
      "networkmanager"
      "video"
      "wheel"
    ];
  };

  programs.zsh.enable = true;

  home-manager.users.${config.brew.user} = {
    home.username = config.brew.user;
    home.homeDirectory = "/home/${config.brew.user}";
    programs.home-manager.enable = true;
    home.stateVersion = "22.11";
  };

  time.timeZone = "America/New_York";

  system.stateVersion = "22.11";
}
