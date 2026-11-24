{ ... }:
{
  flake.modules.nixos.openproject-mcp =
    { config, lib, ... }:
    let
      cfg = config.brew.openproject-mcp;
    in
    {
      options.brew.openproject-mcp = {
        enable = lib.mkEnableOption "openproject-mcp";
      };
      config = lib.mkIf cfg.enable {
        # An API token from OpenProject's My account → Access tokens. The MCP
        # server acts as the user who created it.
        clan.core.vars.generators.openproject-mcp = {
          files.api_token.owner = config.brew.user;
          prompts.api_token = {
            description = "OpenProject API token for its MCP server";
            type = "hidden";
            persist = true;
          };
        };

        home-manager.sharedModules = [
          {
            brew.openproject-mcp = {
              enable = true;
              apiTokenFile = config.clan.core.vars.generators.openproject-mcp.files.api_token.path;
              url = "https://projects.${config.brew.homelab.domain}/mcp";
            };
          }
        ];
      };
    };

  flake.modules.homeManager.openproject-mcp =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.openproject-mcp;
      tool = name: "mcp__plugin_hm_openproject__${name}";
      readTools = [
        "current_user"
        "list_statuses"
        "list_types"
        "list_work_package_comments"
        "list_work_package_relations"
        "search_custom_field_items"
        "search_custom_fields"
        "search_portfolios"
        "search_programs"
        "search_projects"
        "search_time_entries"
        "search_users"
        "search_versions"
        "search_work_packages"
      ];
      writeTools = [
        "create_time_entry"
        "create_work_package"
        "create_work_package_comment"
        "create_work_package_relation"
        "delete_time_entry"
        "delete_work_package_relation"
        "update_time_entry"
        "update_work_package"
        "update_work_package_relation"
      ];
      # Claude Code runs this for the request headers, so the token stays in
      # its file and never enters the generated MCP config.
      authorizationHeader = pkgs.writeShellApplication {
        name = "openproject-mcp-headers";
        runtimeInputs = with pkgs; [ jq ];
        text = ''
          jq -n --rawfile token ${lib.escapeShellArg cfg.apiTokenFile} \
            '{Authorization: ("Bearer " + ($token | rtrimstr("\n")))}'
        '';
      };
    in
    {
      options.brew.openproject-mcp = {
        enable = lib.mkEnableOption "openproject-mcp";
        # A string on purpose: a Nix path literal would copy the token into
        # the world-readable store, and types.str rejects path values.
        apiTokenFile = lib.mkOption {
          type = lib.types.str;
          description = "Runtime path of the file holding the OpenProject API token.";
        };
        url = lib.mkOption {
          type = lib.types.str;
          description = "URL of the OpenProject MCP endpoint.";
        };
      };
      config = lib.mkIf cfg.enable {
        programs.claude-code.mcpServers.openproject = {
          inherit (cfg) url;
          headersHelper = lib.getExe authorizationHeader;
        };
        # Work packages and time entries are shared project records, so a
        # change always asks first.
        programs.claude-code.settings.permissions = {
          allow = map tool readTools;
          ask = map tool writeTools;
        };
      };
    };
}
