{ inputs, ... }:
let
  inherit (inputs.nixos-anywhere.inputs) nixos-images nixos-stable;
in
{
  perSystem =
    { system, ... }:
    {
      # nixos-anywhere's kexec installer, adapted for clan machines. Use with
      # `clan machines install --kexec`. nixos-images sets
      # boot.initrd.systemd.enable, which unstable rejects as a removed option,
      # so it is built from the stable nixpkgs nixos-anywhere pins for it.
      packages.kexec-installer =
        (nixos-stable.legacyPackages.${system}.nixos [
          nixos-images.nixosModules.kexec-installer
          nixos-images.nixosModules.noninteractive
          (
            { lib, pkgs, ... }:
            {
              system.kexec-installer.name = "nixos-kexec-installer-noninteractive";

              # USB ethernet adapters such as the RTL8156B report carrier but
              # pass no traffic without their firmware blob. netboot-minimal
              # forces enableRedistributableFirmware off; the firmware list
              # merges, so linux-firmware is added directly.
              hardware.firmware = [ pkgs.linux-firmware ];

              # A wedged installer kernel on a headless target otherwise needs
              # someone at the power button. Oopses and missed watchdog pets
              # reboot it into whatever is on disk. Soft lockups stay
              # non-fatal: the installer recovers from them on Tiger Lake
              # boards, and panicking would abort an install that succeeds.
              boot.kernelParams = [
                "oops=panic"
                "panic=10"
              ];
              systemd.settings.Manager = {
                RuntimeWatchdogSec = "30s";
                RebootWatchdogSec = "2min";
              };

              # Clan's sshd keeps host keys under /run/secrets, so the source
              # system has no /etc/ssh/ssh_host_* to carry over. The upstream
              # script copies that glob unguarded; an empty match fails the
              # unit, rw-etc.service with it, and the installer never boots.
              boot.initrd.systemd.services.restore-state-from-initrd.script = lib.mkForce ''
                mkdir -m 700 -p /sysroot/root/.ssh
                mkdir -m 755 -p /sysroot/etc/ssh
                mkdir -m 755 -p /sysroot/root/network
                if [[ -f ssh/authorized_keys ]]; then
                  install -m 400 ssh/authorized_keys /sysroot/root/.ssh
                fi
                for key in ssh/ssh_host_*; do
                  if [[ -e $key ]]; then
                    install -m 400 "$key" /sysroot/etc/ssh
                  fi
                done
                cp *.json /sysroot/root/network/
                if [[ -f machine-id ]]; then
                  cp machine-id /sysroot/etc/machine-id
                fi
              '';
            }
          )
        ]).config.system.build.kexecInstallerTarball;
    };
}
