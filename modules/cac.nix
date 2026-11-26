{ ... }:
let
  # The name nixpkgs' Firefox wrapper registers OpenSC under when
  # smartcardSupport is set. Chromium's database uses it too, so both browsers
  # list the same device.
  openscModuleName = "OpenSC PKCS#11 Module";
in
{
  flake.modules.nixos.cac =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.cac;
    in
    {
      options.brew.cac = {
        enable = lib.mkEnableOption "CAC service";
      };

      config = lib.mkIf cfg.enable {
        nixpkgs.config.allowUnfreePredicate =
          pkg:
          builtins.elem (lib.getName pkg) [
            "appgate-sdp"
          ];

        services.pcscd.enable = true;

        # Allow pcscd access from remote sessions (SSH/waypipe)
        # Without this, polkit rejects smart card access for non-local sessions
        security.polkit.extraConfig = ''
          polkit.addRule(function(action, subject) {
            if ((action.id == "org.debian.pcsc-lite.access_pcsc" ||
                 action.id == "org.debian.pcsc-lite.access_card") &&
                subject.isInGroup("wheel")) {
              return polkit.Result.YES;
            }
          });
        '';

        # pcscd opens a reader once, when udev reports it. A reader held by a
        # guest through a USB hostdev fails that open with LIBUSB_ERROR_BUSY,
        # and releasing the hostdev produces no udev event, so pcscd never
        # retries until it restarts. libvirt runs qemu hooks as root with the
        # domain XML on stdin; "release" fires once the guest's devices are
        # back on the host. --no-block keeps the hook from stalling libvirt.
        virtualisation.libvirtd.hooks.qemu = lib.mkIf config.virtualisation.libvirtd.enable {
          pcscd-reclaim-usb = lib.getExe (
            pkgs.writeShellApplication {
              name = "pcscd-reclaim-usb";
              runtimeInputs = with pkgs; [
                libxml2
                systemd
              ];
              text = ''
                operation="$2"
                [ "$operation" = release ] || exit 0
                held_usb=$(xmllint --xpath 'boolean(/domain/devices/hostdev[@type="usb"])' -)
                [ "$held_usb" = true ] || exit 0
                systemctl --no-block restart pcscd.service
              '';
            }
          );
        };

        security.pam.p11.enable = true;
        security.pki.certificateFiles = [
          "${pkgs.dod-certs}/dod-certs.pem"
        ];

        programs.appgate-sdp.enable = true;

        # Register OpenSC with p11-kit so any app using p11-kit-proxy
        # picks up the CAC module via /etc/pkcs11/modules/.
        environment.etc."pkcs11/modules/opensc-pkcs11".text = ''
          module: ${pkgs.opensc}/lib/opensc-pkcs11.so
        '';

        # Puts the OpenSC from Firefox's own nixpkgs on the wrapper's
        # LD_LIBRARY_PATH. firefox-esr reads this key too (its binaryName is
        # "firefox"), and useGlobalPkgs carries it to the home-manager copy that
        # launches first.
        nixpkgs.config.firefox.smartcardSupport = true;

        # /etc/firefox/policies/policies.json replaces the wrapper's own policy
        # file, so the wrapper's OpenSC registration is repeated here. The bare
        # library name resolves through LD_LIBRARY_PATH, which keeps store paths
        # out of profiles.
        #
        # Add skips a device whose library path is already registered, and fails
        # silently when its name is taken by a module at a different path.
        # Profiles can hold modules named "CAC" or "p11-kit-proxy" from earlier
        # registrations; Delete clears them on startup.
        programs.firefox.policies = {
          SecurityDevices = {
            Delete = [
              "CAC"
              "p11-kit-proxy"
            ];
            Add = {
              ${openscModuleName} = "opensc-pkcs11.so";
            };
          };
        };

        home-manager.sharedModules = [
          { brew.cac.enable = true; }
        ];
      };
    };

  flake.modules.homeManager.cac =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.cac;
    in
    {
      options.brew.cac = {
        enable = lib.mkEnableOption "CAC service";
      };

      config = lib.mkIf cfg.enable {
        # Chromium has no policy for PKCS#11 modules; it loads whatever the
        # per-user NSS database (~/.pki/nssdb) lists, so OpenSC is registered
        # there. The guard matches on the library path, so every switch that
        # moves OpenSC to a new store path re-registers it, and entries left by
        # earlier registrations are removed first.
        home.activation.setupChromiumCac = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          NSSDB="$HOME/.pki/nssdb"
          MODUTIL="${pkgs.nssTools}/bin/modutil"
          OPENSC_LIB="${pkgs.opensc}/lib/opensc-pkcs11.so"
          if [ ! -f "$NSSDB/cert9.db" ]; then
            $DRY_RUN_CMD mkdir -p "$NSSDB"
            $DRY_RUN_CMD ${pkgs.nssTools}/bin/certutil \
              -d sql:"$NSSDB" -N --empty-password
          fi
          if ! "$MODUTIL" -dbdir sql:"$NSSDB" -list 2>/dev/null \
              | grep -qF "$OPENSC_LIB"; then
            for name in "p11-kit-proxy" "${openscModuleName}"; do
              $DRY_RUN_CMD "$MODUTIL" -force -dbdir sql:"$NSSDB" \
                -delete "$name" >/dev/null 2>&1 || true
            done
            $DRY_RUN_CMD "$MODUTIL" -force -dbdir sql:"$NSSDB" \
              -add "${openscModuleName}" -libfile "$OPENSC_LIB"
          fi
        '';
      };
    };
}
