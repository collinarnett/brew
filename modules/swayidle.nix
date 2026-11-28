{ ... }:
let
  swayidleOptions =
    { lib, ... }:
    {
      options.brew.swayidle = {
        enable = lib.mkEnableOption "swayidle";
        enableDpms = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether to enable dpms timeout (turn off displays after lock)";
        };
        enableSuspend = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether to suspend the machine after ten idle minutes";
        };
      };
    };
in
{
  flake.modules.nixos.swayidle =
    { config, lib, ... }:
    let
      cfg = config.brew.swayidle;
    in
    {
      imports = [ swayidleOptions ];
      config = lib.mkIf cfg.enable {
        home-manager.sharedModules = [
          {
            brew.swayidle = {
              enable = true;
              inherit (cfg) enableDpms enableSuspend;
            };
          }
        ];
      };
    };

  flake.modules.homeManager.swayidle =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.swayidle;
      dpmsTimeout = lib.optional cfg.enableDpms {
        timeout = 310;
        command = ''${pkgs.sway}/bin/swaymsg "output * dpms off"'';
        resumeCommand = ''${pkgs.sway}/bin/swaymsg "output * dpms on"'';
      };
    in
    {
      imports = [ swayidleOptions ];
      config = lib.mkIf cfg.enable {
        # swaylock runs as a child of swayidle. With the default kill mode,
        # restarting swayidle during a deploy kills the locker of a locked
        # session, and sway then holds the lock with nothing to unlock it:
        # a solid red screen.
        systemd.user.services.swayidle.Service.KillMode = "process";

        services.swayidle = {
          enable = true;
          events = {
            before-sleep = "${pkgs.swaylock}/bin/swaylock -f";
            lock = "${pkgs.swaylock}/bin/swaylock -f";
          };
          timeouts = [
            {
              timeout = 300;
              command = "${pkgs.swaylock}/bin/swaylock -f";
            }
          ]
          ++ dpmsTimeout
          ++ lib.optional cfg.enableSuspend {
            timeout = 600;
            command = "${pkgs.systemd}/bin/systemctl suspend";
          };
        };
      };
    };
}
