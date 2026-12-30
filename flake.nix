{
  description = "NixOS configuration";
  inputs = {
    clan-core.url = "git+https://git.clan.lol/collinarnett/clan-core?ref=fix/yggdrasil-export-hostname";
    clan-core.inputs.nixpkgs.follows = "nixpkgs";
    clan-core.inputs.flake-parts.follows = "flake-parts";
    claude-code-nix.url = "github:sadjow/claude-code-nix";
    claude-code-nix.inputs.nixpkgs.follows = "nixpkgs";
    codex-cli-nix.url = "github:sadjow/codex-cli-nix";
    codex-cli-nix.inputs.nixpkgs.follows = "nixpkgs";
    emacs-overlay.url = "github:nix-community/emacs-overlay";
    emacs-overlay.inputs.nixpkgs.follows = "nixpkgs";
    flake-parts.url = "github:hercules-ci/flake-parts";
    grocy.url = "github:collinarnett/grocy-haskell";
    grocy.inputs.nixpkgs.follows = "nixpkgs";
    hell.url = "github:chrisdone/hell";
    hell.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager";
    mcp-servers-nix.url = "github:natsukium/mcp-servers-nix";
    mcp-servers-nix.inputs.nixpkgs.follows = "nixpkgs";
    # Mobile NixOS is not a flake; it is consumed by importing
    # lib/configuration.nix for a device. It tracks nixpkgs unstable, which
    # this flake already follows.
    mobile-nixos.url = "github:mobile-nixos/mobile-nixos/development";
    mobile-nixos.flake = false;
    moonshine.url = "github:hgaiser/moonshine/v0.23.0";
    moonshine.inputs.nixpkgs.follows = "nixpkgs";
    import-tree.url = "github:vic/import-tree";
    impermanence.url = "github:nix-community/impermanence";
    impermanence.inputs.nixpkgs.follows = "nixpkgs";
    impermanence.inputs.home-manager.follows = "home-manager";
    nixos-anywhere.inputs.nixpkgs.follows = "nixpkgs";
    nixos-anywhere.inputs.disko.follows = "clan-core/disko";
    nixos-anywhere.inputs.treefmt-nix.follows = "clan-core/treefmt-nix";
    nixos-anywhere.url = "github:nix-community/nixos-anywhere";
    nixos-facter-modules.url = "github:numtide/nixos-facter-modules";
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    nixos-hardware.inputs.nixpkgs.follows = "nixpkgs";
    # DuckDB 2 for dataframe-sql, from NixOS/nixpkgs#579495. Only that one
    # package expression is read. Drop once nixpkgs ships duckdb 2.
    nixpkgs-duckdb.url = "github:TimQuelch/nixpkgs/85e73b5f186ac95af367d3b54045c8919dd2d6ef";
    nixpkgs-duckdb.flake = false;
    nixpkgs-openproject.url = "github:collinarnett/nixpkgs/openproject";
    nixpkgs-prometheus.url = "github:collinarnett/nixpkgs/dcgm-prometheus-exporter";
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nix-topology.url = "github:oddlama/nix-topology";
    nix-topology.inputs.nixpkgs.follows = "nixpkgs";
    sparkyfitness.url = "github:CodeWithCJ/SparkyFitness/v1.14.1";
    sparkyfitness.inputs.nixpkgs.follows = "nixpkgs";
    terranix.url = "github:terranix/terranix";
    terranix.inputs.nixpkgs.follows = "nixpkgs";
    terranix.inputs.flake-parts.follows = "flake-parts";
    terranix.inputs.import-tree.follows = "import-tree";
    terranix.inputs.systems.follows = "clan-core/systems";
    # Its own haskell.nix package set, which tweag-tricorder.cachix.org and
    # cache.iog.io serve prebuilt; following this nixpkgs would rebuild GHC.
    tricorder.url = "github:tweag/tricorder";
    toenail.url = "git+https://garden.trexd.dev/z3PyS59SMW9PRoyz8MSpG2gXiPnq1.git?ref=refs/tags/v0.8.1";
    toenail.inputs.nixpkgs.follows = "nixpkgs";
    newt.url = "git+file:///home/collin/newt";
    newt.inputs.nixpkgs.follows = "nixpkgs";
    newt.inputs.flake-parts.follows = "flake-parts";
    newt.inputs.import-tree.follows = "import-tree";
    walmart.url = "github:collinarnett/walmart-haskell";
    walmart.inputs.nixpkgs.follows = "nixpkgs";
  };
  outputs =
    inputs@{
      self,
      emacs-overlay,
      flake-parts,
      home-manager,
      import-tree,
      newt,
      nixos-hardware,
      nixpkgs,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } (
      { config, inputs, ... }:
      let
        brewNixosModules = builtins.attrValues config.flake.modules.nixos;
        brewHmModules = builtins.attrValues config.flake.modules.homeManager;
        machineBase = {
          # kadath is aarch64; every other machine shares this value.
          nixpkgs.hostPlatform = nixpkgs.lib.mkDefault "x86_64-linux";
          brew.user = "collin";
          # The iroh tunnel exposes sshd to the whole iroh network, leaving
          # SSH authentication as the only barrier. PAM's keyboard-interactive
          # path accepts user passwords even with PasswordAuthentication off,
          # so disable it to keep logins strictly key-based.
          services.openssh.settings.KbdInteractiveAuthentication = false;
          home-manager.sharedModules = brewHmModules ++ [
            inputs.mcp-servers-nix.homeManagerModules.default
          ];
        };
      in
      {
        imports = [
          inputs.flake-parts.flakeModules.modules
          inputs.clan-core.flakeModules.default
          (inputs.import-tree ./modules)
        ];
        systems = [ "x86_64-linux" ];

        clan = {
          meta.name = "brew";
          # clan tries networks from the highest priority down, and
          # p2p-ssh-iroh exports 3000 against yggdrasil's 2000. Ranking iroh
          # below yggdrasil keeps deploys and `clan ssh` on the mesh and
          # leaves the experimental dumbpipe tunnel as the fallback the iroh
          # instance below describes.
          exports."clan-core/p2p-ssh-iroh:iroh::".networking.priority = inputs.nixpkgs.lib.mkForce 1000;
          inventory.instances = {
            sshd-brew = {
              module = {
                name = "sshd";
                input = "clan-core";
              };
              roles.server.tags.all = { };
              roles.server.settings.authorizedKeys = {
                collinarnett = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDq/9Nx7ckExoMDyi2lx5No1Ndv/rz9n83Tyy+yjyaRU collin@zombie";
                ghoul = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAU8UPb5Szy5STfAz8/0KI+RMCVSTvuqcwwEC4RDa1fM collin@ghoul";
                azathoth = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGSPMVlGvq4uWZm1ALkDSoErk1/bhOW4CVhhAWS5J6Gd collin@arnett.it";
                vampire = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICJAakPne69SzkRrlQBBP6m8OZni83eDiq+Et2iruSQA collin@arnett.it";
              };
              roles.client.tags.all = { };
            };
            yggdrasil = {
              roles.default.tags.all = { };
              # Direct LAN peering; UDP 9001 + TCP 5400 opened in host firewall.
              roles.default.machines.azathoth.settings.multicastInterfaces = [
                {
                  Regex = "eno2";
                  Beacon = true;
                  Listen = true;
                  Port = 5400;
                  Priority = 0;
                }
              ];
              # vampire is a libvirt guest on azathoth's NAT bridge, which has no
              # IPv6 link-local address for multicast discovery. Without this
              # peer, traffic between the two relays through a public node.
              roles.default.machines.vampire.settings.extraPeers = [
                "tcp://192.168.122.1:6443"
              ];
              # ghoul roams, and away from the LAN there is no multicast to
              # find azathoth by. This is azathoth's listener as the router
              # forwards it; without the peer, everything between the two
              # relays through a public node.
              roles.default.machines.ghoul.settings.extraPeers = [
                "tls://ygg.trexd.dev:6446"
              ];
              roles.default.settings = {
                extraPeers = [
                  "tls://mo.us.ygg.triplebit.org:993"
                  "tls://mn.us.ygg.triplebit.org:993"
                  "tls://ygg-pa.incognet.io:8884"
                ];
                extraYggdrasilIPs = [
                  # Phone
                  "201:746b:a9c:402a:6a45:a9fe:ab4c:9ffa"
                ];
              };
            };
            # NAT-traversing SSH over iroh (dumbpipe): `clan ssh` falls back
            # to it when direct and yggdrasil routes fail, so machines stay
            # reachable without exposing sshd to the internet.
            iroh = {
              module = {
                name = "p2p-ssh-iroh";
                input = "clan-core";
              };
              roles.server.machines.azathoth = { };
            };
          };
          machines = {
            vampire = {
              imports = brewNixosModules ++ [
                inputs.moonshine.nixosModules.default
                ./hosts/vampire/configuration.nix
                machineBase
              ];
              clan.core.networking.buildHost = "root@azathoth.clan";
              clan.core.networking.forwardAgent = true;
            };
            ghoul = {
              imports = brewNixosModules ++ [
                inputs.impermanence.nixosModules.impermanence
                inputs.nixos-facter-modules.nixosModules.facter
                nixos-hardware.nixosModules.gpd-duo
                ./hosts/ghoul/configuration.nix
                machineBase
              ];
              clan.core.networking.buildHost = "root@azathoth.clan";
              clan.core.networking.forwardAgent = true;
            };
            azathoth = {
              imports = brewNixosModules ++ [
                inputs.impermanence.nixosModules.impermanence
                inputs.nixos-facter-modules.nixosModules.facter
                ./hosts/azathoth/configuration.nix
                machineBase
              ];
            };
            kadath = {
              imports = brewNixosModules ++ [
                (import "${inputs.mobile-nixos}/lib/configuration.nix" {
                  device = "pine64-pinephone";
                })
                ./hosts/kadath/configuration.nix
                machineBase
              ];
              clan.core.networking.buildHost = "root@azathoth.clan";
              clan.core.networking.forwardAgent = true;
            };
            shoggoth = {
              imports = brewNixosModules ++ [
                inputs.impermanence.nixosModules.impermanence
                "${inputs.nixos-hardware}/framework/13-inch/11th-gen-intel"
                ./hosts/shoggoth/configuration.nix
                machineBase
              ];
              clan.core.networking.buildHost = "root@azathoth.clan";
              clan.core.networking.forwardAgent = true;
            };
          };
        };

        perSystem =
          { pkgs, ... }:
          {
            formatter = pkgs.nixfmt;
            # Mobile NixOS builds the boot partition as a whole filesystem
            # image: a bootstrap kernel plus the stage-0 initrd that kexecs
            # into the generation kernel. The system closure carries kernel
            # upgrades on its own, so this is written with dd only when
            # stage-0 itself has to change. Building it is aarch64 work that
            # azathoth's binfmt registration covers.
            packages.kadath-boot-partition =
              self.nixosConfigurations.kadath.config.mobile.outputs.u-boot.boot-partition;
            devShells.default =
              let
                # The overlay defines the local packages and the mcp-server
                # fork; building the shell from it keeps cabal compiling
                # against the same dependency versions the machines deploy.
                brewPkgs = (pkgs.extend (import ./overlays inputs)).extend (import ./pkgs/all-packages.nix);
                localPkgs = [
                  "clan-mcp"
                  "openfoodfacts"
                  "nutrition-mcp"
                  "proton-mail-mcp"
                  "signal-mcp"
                ];
              in
              brewPkgs.haskellPackages.shellFor {
                packages = ps: map (name: ps.${name}) localPkgs;
                nativeBuildInputs = with pkgs; [
                  inputs.clan-core.packages.${pkgs.stdenv.hostPlatform.system}.default
                  sops
                  nixfmt
                  cabal-install
                  haskellPackages.haskell-language-server
                  haskellPackages.stan
                ];
              };
          };
      }
    );
}
