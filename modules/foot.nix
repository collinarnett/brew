{ ... }:
{
  flake.modules.homeManager.foot =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.brew.foot;
    in
    {
      options.brew.foot = {
        enable = lib.mkEnableOption "foot terminal";
        fontSize = lib.mkOption {
          type = lib.types.int;
          default = 12;
          description = "Terminal font size in points";
        };
        longPressDelay = lib.mkOption {
          type = lib.types.int;
          default = 400;
          description = ''
            Milliseconds a touch must be held before it selects text instead
            of scrolling. foot's own default.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        # foot renders on the CPU, so it needs no OpenGL. That is what makes
        # it usable on a Mali-400, whose lima driver stops at OpenGL ES 2.0.
        # It also handles touch natively: tap clicks, drag scrolls the
        # scrollback, and a long press selects.
        programs.foot = {
          enable = true;
          server.enable = true;
          settings = {
            main = {
              font = "Fira Code:size=${toString cfg.fontSize}";
              pad = "4x4";
            };
            touch.long-press-delay = cfg.longPressDelay;
            scrollback.lines = 10000;
            # Dracula, matching the sway colours.
            colors = {
              background = "282a36";
              foreground = "f8f8f2";
              regular0 = "21222c";
              regular1 = "ff5555";
              regular2 = "50fa7b";
              regular3 = "f1fa8c";
              regular4 = "bd93f9";
              regular5 = "ff79c6";
              regular6 = "8be9fd";
              regular7 = "f8f8f2";
              bright0 = "6272a4";
              bright1 = "ff6e6e";
              bright2 = "69ff94";
              bright3 = "ffffa5";
              bright4 = "d6acff";
              bright5 = "ff92df";
              bright6 = "a4ffff";
              bright7 = "ffffff";
            };
          };
        };
      };
    };
}
