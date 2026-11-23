{ ... }:
{
  # Home Manager writes the GTK settings through dconf, and its activation
  # fails on a machine without the dconf D-Bus service.
  flake.modules.nixos.gtk =
    { config, lib, ... }:
    {
      programs.dconf.enable = lib.mkIf (lib.any (user: user.brew.gtk.enable) (
        lib.attrValues config.home-manager.users
      )) true;
    };

  flake.modules.homeManager.gtk =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.gtk;
    in
    {
      options.brew.gtk.enable = lib.mkEnableOption "gtk";
      config = lib.mkIf cfg.enable {
        gtk = {
          enable = true;
          theme = {
            name = "Dracula";
            package = pkgs.dracula-theme;
          };
          gtk4.theme = config.gtk.theme;
          iconTheme = {
            name = "Dracula";
            package = pkgs.dracula-icon-theme;
          };
          # GTK applications size their cursor from this setting alone, so it
          # carries the pointer cursor's size along with its theme.
          cursorTheme = {
            inherit (config.home.pointerCursor) name package size;
          };
        };
        home.pointerCursor = {
          enable = true;
          name = "Bibata-Modern-Ice";
          package = pkgs.bibata-cursors;
          gtk.enable = true;
          x11 = {
            enable = true;
            defaultCursor = "Bibata-Modern-Ice";
          };
        };
      };
    };
}
