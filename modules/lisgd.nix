{ ... }:
let
  lisgdOptions =
    { lib, ... }:
    {
      options.brew.lisgd = {
        enable = lib.mkEnableOption "lisgd touchscreen gestures";
        threshold = lib.mkOption {
          type = lib.types.int;
          default = 125;
          description = ''
            Distance in pixels a touch must travel to count as a swipe.
            Raising it costs longer strokes for every gesture; lowering it
            starts claiming strokes the application underneath wanted.
          '';
        };
        pressedThreshold = lib.mkOption {
          type = lib.types.int;
          default = 60;
          description = ''
            Distance in pixels between repeats while the finger is still
            down, which sets how far a slider gesture moves per step.
          '';
        };
        edgeSize = lib.mkOption {
          type = lib.types.str;
          default = "1.0";
          description = ''
            Multiplier on the 50-pixel band along each side of the panel
            that counts as that edge. A gesture matches an edge if either
            end of the stroke falls in the band, so a swipe towards an edge
            counts as being on it.
          '';
        };
        rotationFile = lib.mkOption {
          type = lib.types.str;
          default = "lisgd-rotation";
          description = ''
            Name of a file under XDG_RUNTIME_DIR holding the number of
            90-degree turns the panel has been given, as a digit from 0 to 3.
            The daemon reads raw evdev and so never learns the compositor's
            output transform; whatever applies that transform writes the
            angle here and restarts the daemon.
          '';
        };
        gestures = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            lisgd gesture specifications, each
            `fingers,gesture,edge,distance,command`. Only the first
            matching entry runs, so list the specific ones first.
          '';
        };
      };
    };
in
{
  flake.modules.nixos.lisgd =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.brew.lisgd;
    in
    {
      imports = [ lisgdOptions ];
      config = lib.mkIf cfg.enable {
        # lisgd opens the evdev node directly rather than going through the
        # compositor, and event numbering follows probe order. udev already
        # classifies the panel, so key the name off that and the path stays
        # correct on any device without naming a model.
        services.udev.extraRules = ''
          ACTION=="add|change", SUBSYSTEM=="input", KERNEL=="event[0-9]*", \
            ENV{ID_INPUT_TOUCHSCREEN}=="1", SYMLINK+="input/touchscreen"
        '';

        home-manager.sharedModules = [ { brew.lisgd.enable = true; } ];
      };
    };

  flake.modules.homeManager.lisgd =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.lisgd;

      launcher = pkgs.writeShellApplication {
        name = "lisgd-launch";
        runtimeInputs = with pkgs; [ lisgd ];
        text = ''
          device=/dev/input/touchscreen
          if ! [ -e "$device" ]; then
            echo "lisgd-launch: $device is absent; the udev rule tagging" \
                 "the touchscreen did not match" >&2
            exit 1
          fi

          rotation=0
          runtime="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
          if [ -r "$runtime/${cfg.rotationFile}" ]; then
            rotation=$(cat "$runtime/${cfg.rotationFile}")
          fi

          exec lisgd -d "$device" -o "$rotation" \
            -s ${lib.escapeShellArg cfg.edgeSize} \
            -t ${toString cfg.threshold} \
            -T ${toString cfg.pressedThreshold} \
            ${lib.concatMapStringsSep " \\\n  " (g: "-g ${lib.escapeShellArg g}") cfg.gestures}
        '';
      };
    in
    {
      imports = [ lisgdOptions ];

      config = lib.mkIf cfg.enable {
        # sway cannot do this itself: bindgesture is wired to pointer
        # events, so it covers touchpads and never the touchscreen. Touch
        # gestures have been requested upstream since 2018 with no
        # implementation, and lisgd is what every mobile sway setup uses
        # instead, synthesising swipes from raw touch events.
        systemd.user.services.lisgd = {
          Unit = {
            Description = "Touchscreen gesture daemon";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            ExecStart = lib.getExe launcher;
            Restart = "on-failure";
            RestartSec = 2;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };
      };
    };
}
