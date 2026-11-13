{ ... }:
{
  flake.modules.nixos.chromium =
    { config, lib, ... }:
    {
      options.brew.chromium.enable = lib.mkEnableOption "Chromium browser";
      config = lib.mkIf config.brew.chromium.enable {
        home-manager.sharedModules = [
          { brew.chromium.enable = true; }
        ];
      };
    };

  flake.modules.homeManager.chromium =
    { config, lib, ... }:
    {
      options.brew.chromium.enable = lib.mkEnableOption "Chromium browser";
      config = lib.mkIf config.brew.chromium.enable {
        programs.chromium.enable = true;
      };
    };
}
