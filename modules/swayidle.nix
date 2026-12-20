{ ... }:
let
  swayidleOptions =
    { lib, pkgs, ... }:
    {
      options.brew.swayidle = {
        enable = lib.mkEnableOption "swayidle";
        enableDpms = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether to enable dpms timeout (turn off displays after lock)";
        };
        lockCommand = lib.mkOption {
          type = lib.types.str;
          default = "${pkgs.swaylock}/bin/swaylock -f";
          defaultText = "swaylock -f";
          description = ''
            Command that locks the session. It must fork and return, since
            swayidle runs with `-w` and otherwise waits on it forever.
          '';
        };
        lockTimeout = lib.mkOption {
          type = lib.types.int;
          default = 300;
          description = "Seconds of idleness before the session locks";
        };
        screenOffTimeout = lib.mkOption {
          type = lib.types.int;
          default = 310;
          description = "Seconds of idleness before the displays power down";
        };
        suspendTimeout = lib.mkOption {
          type = lib.types.nullOr lib.types.int;
          default = 600;
          description = ''
            Seconds of idleness before the machine suspends, or null to
            never suspend on idle.
          '';
        };
        suspendCommand = lib.mkOption {
          type = lib.types.str;
          default = "${pkgs.systemd}/bin/systemctl suspend";
          defaultText = "systemctl suspend";
          description = ''
            Command run at the suspend timeout. Override it where suspending
            has preconditions the compositor cannot see.
          '';
        };
        screenOffCommand = lib.mkOption {
          type = lib.types.str;
          default = ''${pkgs.sway}/bin/swaymsg "output * power off"'';
          defaultText = "swaymsg output * power off";
          description = ''
            Command that blanks the displays. Override it where blanking the
            panel has to carry other state with it, such as a touchscreen
            that would otherwise keep reporting while the screen is dark.
          '';
        };
        screenOnCommand = lib.mkOption {
          type = lib.types.str;
          default = ''${pkgs.sway}/bin/swaymsg "output * power on"'';
          defaultText = "swaymsg output * power on";
          description = "Command that wakes the displays";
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
              inherit (cfg)
                enableDpms
                lockCommand
                lockTimeout
                screenOffTimeout
                screenOffCommand
                screenOnCommand
                suspendTimeout
                suspendCommand
                ;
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
        timeout = cfg.screenOffTimeout;
        command = cfg.screenOffCommand;
        resumeCommand = cfg.screenOnCommand;
      };
      suspendTimeout = lib.optional (cfg.suspendTimeout != null) {
        timeout = cfg.suspendTimeout;
        command = cfg.suspendCommand;
      };
    in
    {
      imports = [ swayidleOptions ];
      config = lib.mkIf cfg.enable {
        # The locker runs as a child of swayidle. With the default kill mode,
        # restarting swayidle during a deploy kills the locker of a locked
        # session, and sway then holds the lock with nothing to unlock it:
        # a solid red screen.
        systemd.user.services.swayidle.Service.KillMode = "process";

        services.swayidle = {
          enable = true;
          # Configuring a logind event is also what makes swayidle connect to
          # the bus at all, and therefore what makes it honour an idle
          # inhibitor taken by anything else on the system.
          events = {
            before-sleep = cfg.lockCommand;
            lock = cfg.lockCommand;
          };
          timeouts = [
            {
              timeout = cfg.lockTimeout;
              command = cfg.lockCommand;
            }
          ]
          ++ dpmsTimeout
          ++ suspendTimeout;
        };
      };
    };
}
