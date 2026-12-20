{ ... }:
{
  flake.modules.nixos.home-assistant-mcp =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.home-assistant-mcp;
    in
    {
      options.brew.home-assistant-mcp = {
        enable = lib.mkEnableOption "home-assistant-mcp";
      };
      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion =
              config.brew.homelab.enable
              && config.brew.homelab.home-assistant.enable
              && config.brew.homelab.homepage.enable;
            message = "brew.home-assistant-mcp talks to the homelab's Home Assistant with the access token the homepage tile holds.";
          }
        ];

        # The server side is Home Assistant's own MCP Server integration.
        # Shipping the component only makes it available: it has no YAML
        # setup and is switched on under Settings → Devices & services.
        services.home-assistant.extraComponents = [ "mcp_server" ];

        # One Home Assistant access token serves both the homepage tile and
        # this server. The homepage generator holds the prompt and stores
        # the token as an environment file; this one lifts the bare token
        # out of it for the user the server runs as.
        clan.core.vars.generators.home-assistant-mcp = {
          files.api_token.owner = config.brew.user;
          dependencies = [ "homepage_home_assistant" ];
          runtimeInputs = [ pkgs.gnused ];
          script = ''
            sed -n 's/^HOMEPAGE_VAR_HOME_ASSISTANT_TOKEN=//p' "$in"/homepage_home_assistant/environment > "$out"/api_token
            if [ ! -s "$out"/api_token ]; then
              echo "homepage_home_assistant/environment holds no HOMEPAGE_VAR_HOME_ASSISTANT_TOKEN" >&2
              exit 1
            fi
          '';
        };

        home-manager.sharedModules = [
          {
            brew.home-assistant-mcp = {
              enable = true;
              apiTokenFile = config.clan.core.vars.generators.home-assistant-mcp.files.api_token.path;
              # The path names the Assist API alone: what the server can
              # read and control is the set of entities exposed to Assist,
              # whichever other LLM APIs the integration is set to serve.
              # Home Assistant runs on this host, and reaching it directly
              # leaves home-assistant.service as the server's only
              # dependency.
              url = "http://127.0.0.1:8123/api/mcp/assist";
            };
          }
        ];
      };
    };

  flake.modules.homeManager.home-assistant-mcp =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.home-assistant-mcp;
      tool = name: "mcp__plugin_hm_home-assistant__${name}";
      # Home Assistant serves MCP over HTTP, and both Claude Code and the
      # connector bridge start their servers as stdio commands. mcp-proxy
      # joins the two, and takes its bearer token only from this variable.
      bridge = pkgs.writeShellApplication {
        name = "home-assistant-mcp";
        runtimeInputs = [ pkgs.mcp-proxy ];
        text = ''
          API_ACCESS_TOKEN=$(< ${lib.escapeShellArg cfg.apiTokenFile})
          export API_ACCESS_TOKEN
          exec mcp-proxy --transport streamablehttp ${lib.escapeShellArg cfg.url}
        '';
      };
    in
    {
      options.brew.home-assistant-mcp = {
        enable = lib.mkEnableOption "home-assistant-mcp";
        # A string on purpose: a Nix path literal would copy the token into
        # the world-readable store, and types.str rejects path values.
        apiTokenFile = lib.mkOption {
          type = lib.types.str;
          description = "Runtime path of the file holding the Home Assistant access token.";
        };
        url = lib.mkOption {
          type = lib.types.str;
          example = "https://home-assistant.example.com/api/mcp/assist";
          description = "Streamable HTTP endpoint of Home Assistant's MCP Server integration.";
        };
      };
      config = lib.mkIf cfg.enable {
        programs.mcp.servers.home-assistant.command = lib.getExe bridge;
        # The two tools Home Assistant marks read-only. Everything else it
        # offers switches something in the house, and asks first.
        programs.claude-code.settings.permissions.allow = map tool [
          "homeassistant__GetLiveContext"
          "llm__GetDateTime"
        ];
      };
    };
}
