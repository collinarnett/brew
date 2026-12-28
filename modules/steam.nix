{ ... }:
{
  flake.modules.nixos.steam =
    { config, lib, ... }:
    let
      cfg = config.brew.steam;
    in
    {
      options.brew.steam.enable = lib.mkEnableOption "steam";
      config = lib.mkIf cfg.enable {
        programs.steam = {
          enable = true;
          protontricks.enable = true;
          gamescopeSession.enable = true;
          extest.enable = true;
        };

        # Without xpadneo: it renumbers Xbox One pads to the Xbox 360 product ID,
        # and Steam then discards every report it reads from their hidraw node,
        # including those of the virtual pads Moonshine creates.
        hardware.steam-hardware.enable = true;
      };
    };
}
