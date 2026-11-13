{ inputs, ... }:
{
  flake.modules.nixos.codex =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.brew.codex;
    in
    {
      options.brew.codex = {
        enable = lib.mkEnableOption "Codex CLI";
      };

      config = lib.mkIf cfg.enable {
        home-manager.sharedModules = [
          {
            brew.codex.enable = true;
          }
        ];
      };
    };

  flake.modules.homeManager.codex =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.codex;
    in
    {
      options.brew.codex = {
        enable = lib.mkEnableOption "Codex CLI";
      };

      config = lib.mkIf cfg.enable {
        programs.codex = {
          enable = true;
          package = inputs.codex-cli-nix.packages.${pkgs.stdenv.hostPlatform.system}.default;
          enableMcpIntegration = true;
          mutableSettings = true;
          settings = {
            # Standard Auto Mode Configuration
            sandbox_mode = "workspace-write";
            approval_policy = "on-request";
            approvals_reviewer = "auto_review";
            # Keep project devShell environments out of a shared background daemon.
            features.daemon_auto_start = false;

            projects = {
              "*" = {
                trust_level = "trusted";
              };
            };

            # Explicit paths required since Codex cannot update paths dynamically at runtime
            paths = {
              cache_dir = "${config.home.homeDirectory}/.cache/codex";
              state_dir = "${config.home.homeDirectory}/.local/share/codex";
              log_dir = "${config.home.homeDirectory}/.local/state/codex/log";
            };

            # Multi-Agent & Model Defaults
            agents = {
              enabled = true;
              max_concurrent_threads_per_session = 6;
              default_subagent_model = "gpt-6.1-sol";
            };
          };
        };
      };
    };
}
