{ ... }:
{
  flake.modules.homeManager.mako =
    { config, lib, ... }:
    let
      cfg = config.brew.mako;
    in
    {
      options.brew.mako = {
        enable = lib.mkEnableOption "mako";
        extraSettings = lib.mkOption {
          type = lib.types.attrs;
          default = { };
          description = ''
            Extra mako settings, merged over the shared ones. Use this for
            per-machine geometry and bindings; the colours are fleet-wide.
          '';
        };
      };
      config = lib.mkIf cfg.enable {
        services.mako = {
          enable = true;
          settings = {
            background-color = "#282a36";
            text-color = "#f8f8f2";
            border-color = "#282a36";
            default-timeout = 5000;
          }
          // cfg.extraSettings;
          extraConfig = ''
            [urgency=low]
            border-color=#8be9fd

            [urgency=normal]
            border-color=#6272a4

            [urgency=high]
            border-color=#ff5555
          '';
        };
      };
    };
}
