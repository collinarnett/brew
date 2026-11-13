{ inputs, ... }:
let
  # Radicle 1.x carries a transport that is neither encrypted nor
  # authenticated
  # (radicle.dev/2026/09/23/disclosure-of-vulnerability-in-network-protocol),
  # fixed only by the iroh-based 2.0. Every node in the fleet peers over
  # Yggdrasil alone, which supplies both. The exact version stops matching
  # once nixpkgs ships another release, which forces this to be revisited.
  insecureRadicleNode = "radicle-node-1.10.3";
in
{
  flake.modules.nixos.radicle =
    { config, lib, ... }:
    {
      options.brew.radicle.enable = lib.mkEnableOption "radicle";
      config = lib.mkMerge [
        # The homelab seed (services.radicle) evaluates radicle-node on its
        # own, so it needs the permit on a host with no user-level node.
        (lib.mkIf (config.brew.radicle.enable || config.services.radicle.enable) {
          nixpkgs.config.permittedInsecurePackages = [ insecureRadicleNode ];
        })
        (lib.mkIf config.brew.radicle.enable {
          home-manager.sharedModules = [ { brew.radicle.enable = true; } ];
        })
      ];
    };

  flake.modules.homeManager.radicle =
    {
      config,
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.radicle;
      # The azathoth seed's node ID, derived from
      # vars/per-machine/azathoth/radicle/radicle_key.pub.
      seedNid = "z6MkgH2Be7jdCoDa177oMpLFatqHyLQmc8Hy2zcH1wkNYASd";
      seedAddress = "${seedNid}@azathoth.clan:8776";
      # radicle-desktop builds against playwright-webkit, which needs libmanette
      # (nixpkgs#563824); the main nixpkgs pin predates that fix.
      pkgs-radicle-desktop = import inputs.nixpkgs-radicle-desktop {
        inherit (pkgs.stdenv.hostPlatform) system;
        # Only radicle-desktop's test suite evaluates radicle-node from this
        # nixpkgs; the running node is the main pin's, firewalled to Yggdrasil.
        config.permittedInsecurePackages = [ insecureRadicleNode ];
      };
    in
    {
      options.brew.radicle.enable = lib.mkEnableOption "radicle";
      config = lib.mkIf cfg.enable {
        programs.radicle = {
          enable = true;
          uri.rad.browser.preferredNode = "garden.trexd.dev";
          settings = {
            publicExplorer = "https://garden.trexd.dev/nodes/$host/$rid$path";
            preferredSeeds = [ seedAddress ];
            node = {
              # Each device carries its own Radicle identity (upstream forbids
              # sharing keys between devices), so name nodes after the host.
              alias = osConfig.networking.hostName;
              # The lazy node starts on the first `rad` command; dialing the
              # seed at startup gives that command an address to fetch from.
              connect = [ seedAddress ];
            };
          };
        };

        home.packages = [
          pkgs.radicle-tui
          pkgs-radicle-desktop.radicle-desktop
        ];

        # The node only binds its control socket (node.listen is empty), so it
        # coexists with the system seed on azathoth. ConditionPathExists on the
        # keypair keeps it inactive until `rad auth` has created an identity.
        services.radicle.node = {
          enable = true;
          lazy.enable = true;
        };
      };
    };
}
