{ ... }:
{
  flake.modules.homeManager.wvkbd =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.wvkbd;
    in
    {
      options.brew.wvkbd = {
        enable = lib.mkEnableOption "wvkbd on-screen keyboard";
        height = lib.mkOption {
          type = lib.types.int;
          default = 260;
          description = "Keyboard height in pixels when the screen is portrait";
        };
        landscapeHeight = lib.mkOption {
          type = lib.types.int;
          default = 140;
          description = "Keyboard height in pixels when the screen is landscape";
        };
        layers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            "full"
            "special"
            "emoji"
            "nav"
          ];
          description = "Layouts reachable by cycling the layer key, portrait";
        };
        landscapeLayers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            "landscape"
            "special"
            "emoji"
          ];
          description = "Layouts reachable by cycling the layer key, landscape";
        };
      };

      config = lib.mkIf cfg.enable {
        home.packages = [ pkgs.wvkbd ];

        # wvkbd stays resident and hidden, and is revealed by signal:
        # SIGUSR1 hides, SIGUSR2 shows, SIGRTMIN toggles. Starting it on
        # demand would cost a visible launch delay on every text field, and
        # the layer-shell surface has to exist before it can be raised.
        #
        # wvkbd can also follow text-input-v3 focus with --auto, which sway
        # has supported since 1.5. It is left off because an app that does
        # not implement the protocol (anything Chromium-based) then has no
        # way to raise the keyboard at all, whereas the signal works
        # everywhere.
        systemd.user.services.wvkbd = {
          Unit = {
            Description = "On-screen keyboard";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            ExecStart = lib.escapeShellArgs [
              (lib.getExe' pkgs.wvkbd "wvkbd-mobintl")
              "--hidden"
              "-H"
              (toString cfg.height)
              "-L"
              (toString cfg.landscapeHeight)
              "-l"
              (lib.concatStringsSep "," cfg.layers)
              "--landscape-layers"
              (lib.concatStringsSep "," cfg.landscapeLayers)
            ];
            Restart = "on-failure";
            RestartSec = 2;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };
      };
    };
}
