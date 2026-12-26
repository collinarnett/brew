{ inputs, ... }:
{
  flake.modules.nixos.claude-code =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.brew.claude-code;
    in
    {
      options.brew.claude-code = {
        enable = lib.mkEnableOption "Claude Code CLI";
      };

      config = lib.mkIf cfg.enable {
        home-manager.sharedModules = [
          {
            brew.claude-code.enable = true;
            brew.claude-code.ghTokenFile = lib.mkIf config.brew.gh-token.enable config.clan.core.vars.generators.gh_token.files.gh_token.path;
          }
        ];
      };
    };

  flake.modules.homeManager.claude-code =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.brew.claude-code;

      # A .hlint.yaml at the repository root marks a project that has opted
      # into the Haskell baseline: restricted partial functions, ormolu
      # formatting, warnings as errors. Projects without one are left alone.
      lintEditedHaskell = pkgs.writeShellApplication {
        name = "claude-lint-edited-haskell";
        runtimeInputs = with pkgs; [
          git
          hlint
          jq
        ];
        text = ''
          file=$(jq -r '.tool_input.file_path // empty')
          case "$file" in
            *.hs) ;;
            *) exit 0 ;;
          esac
          [ -f "$file" ] || exit 0

          root=$(git -C "$(dirname "$file")" rev-parse --show-toplevel 2>/dev/null) || exit 0
          [ -f "$root/.hlint.yaml" ] || exit 0

          cd "$root"
          # Generated code is checked by regenerating it; a project marks it
          # with the linguist-generated attribute in .gitattributes.
          [[ "$(git check-attr linguist-generated -- "$file")" == *": true" ]] && exit 0
          if ! output=$(hlint "$file" 2>&1); then
            printf '%s\n' "$output" >&2
            exit 2
          fi
        '';
      };

      # Sweeps every Haskell file the working tree has touched, so a violation
      # in a file edited earlier in the session cannot survive to the end of
      # the turn. Compilation is deliberately absent: these projects take
      # minutes to hours to build, and the build gate lives in pre-commit.
      gateChangedHaskell = pkgs.writeShellApplication {
        name = "claude-gate-changed-haskell";
        runtimeInputs = with pkgs; [
          git
          hlint
          jq
          ormolu
        ];
        text = ''
          # Claude Code sets this once it has already been blocked once, and
          # honouring it is what keeps a failing gate from looping forever.
          if [ "$(jq -r '.stop_hook_active // false')" = "true" ]; then
            exit 0
          fi

          root=$(git -C "''${CLAUDE_PROJECT_DIR:-$PWD}" rev-parse --show-toplevel 2>/dev/null) || exit 0
          [ -f "$root/.hlint.yaml" ] || exit 0
          cd "$root"

          mapfile -t files < <(
            {
              git diff --name-only --diff-filter=d HEAD -- '*.hs'
              git ls-files --others --exclude-standard -- '*.hs'
            } | sort -u
          )
          [ ''${#files[@]} -gt 0 ] || exit 0

          status=0
          failures=""
          for f in "''${files[@]}"; do
            [ -f "$f" ] || continue
            # Generated code is checked by regenerating it; a project marks it
            # with the linguist-generated attribute in .gitattributes.
            [[ "$(git check-attr linguist-generated -- "$f")" == *": true" ]] && continue
            if ! out=$(hlint "$f" 2>&1); then
              failures+="$out"$'\n'
              status=2
            fi
            if ! out=$(ormolu --mode check "$f" 2>&1); then
              failures+="$f is not ormolu-formatted; run ormolu --mode inplace on it"$'\n'
              status=2
            fi
          done

          if [ "$status" -ne 0 ]; then
            printf '%s' "$failures" >&2
            exit 2
          fi
        '';
      };

      # Rejects Bash commands that CLAUDE.md forbids, and commit messages
      # that use its banned words. The words are read from CLAUDE.md, the
      # first argument, so the list exists in one place.
      checkBashCommand = pkgs.writers.writePython3Bin "claude-check-bash-command" { } ''
        import json
        import pathlib
        import re
        import shlex
        import sys

        SEPARATORS = {";", "&&", "||", "|", "|&", "&", "(", ")", "\n"}
        PREFIXES = {"sudo", "exec", "time", "nice", "command", "env"}
        SHELLS = {"bash", "sh", "zsh"}
        FORBIDDEN = {
            "uvx": "uvx bypasses the Nix dev shell; use its tools",
            "pip": "pip bypasses Nix; use the dev shell or nix shell",
            "pip3": "pip bypasses Nix; use the dev shell or nix shell",
            "npx": "npx bypasses Nix; use nix run or the dev shell",
            "nix-build": "use the new Nix CLI: nix build",
            "nix-shell": "use the new Nix CLI: nix shell or nix develop",
            "nix-env": "use the new Nix CLI: nix profile or nix shell",
            "chromium": "the browser is firefox-esr --new-tab",
            "chromium-browser": "the browser is firefox-esr --new-tab",
            "google-chrome": "the browser is firefox-esr --new-tab",
            "google-chrome-stable": "the browser is firefox-esr --new-tab",
            "firefox": "the browser is firefox-esr --new-tab",
        }
        UV_FORBIDDEN = {"run", "build", "venv", "pip", "sync", "tool"}
        SCANNERS = {
            "find", "fd", "ls", "tree", "du", "ncdu",
            "grep", "egrep", "fgrep", "rg", "ag", "ack",
        }
        STORE_ROOTS = {"/nix", "/nix/", "/nix/store", "/nix/store/"}
        # A wildcard in the store entry name expands against every store
        # path. A bracket starts a regex, as in grep -o patterns that
        # extract store paths from text.
        STORE_GLOB = re.compile(r"/nix/store/[^/\[\s]*[*?]")
        STORE_ADVICE = (
            "ask Nix for the path: nix eval --raw --read-only "
            "<installable>.outPath for an output, nix flake archive "
            "--json --dry-run for flake inputs, nix path-info -r or "
            "nix derivation show (without -r) for dependencies"
        )


        def tokens(command):
            lexer = shlex.shlex(command, posix=True, punctuation_chars=";&|()<>\n")
            lexer.whitespace = " \t\r"
            lexer.whitespace_split = True
            words = list(lexer)
            # Drop heredoc bodies, which are data rather than commands.
            kept, i = [], 0
            while i < len(words):
                if words[i] in ("<<", "<<-") and i + 1 < len(words):
                    delimiter = words[i + 1]
                    i += 2
                    while i < len(words) and words[i] != "\n":
                        kept.append(words[i])
                        i += 1
                    while i < len(words):
                        if words[i] == "\n" and words[i + 1:i + 2] == [delimiter]:
                            i += 2
                            break
                        i += 1
                    continue
                kept.append(words[i])
                i += 1
            return kept


        def commands(command):
            """Yield (program, arguments) for every simple command."""
            current = []
            for word in tokens(command) + [";"]:
                if word in SEPARATORS:
                    while current and (current[0] in PREFIXES or "=" in current[0]):
                        current = current[1:]
                    if current:
                        program = current[0].rsplit("/", 1)[-1]
                        args = current[1:]
                        yield program, args
                        if program in SHELLS and "-c" in args:
                            index = args.index("-c") + 1
                            if index < len(args):
                                yield from commands(args[index])
                        for flag in ("-c", "--command"):
                            if program == "nix" and flag in args:
                                rest = args[args.index(flag) + 1:]
                                yield from commands(shlex.join(rest))
                    current = []
                else:
                    current.append(word)


        def command_problems(program, args):
            if program in FORBIDDEN:
                yield f"{program}: {FORBIDDEN[program]}"
            if program == "uv" and args and args[0] in UV_FORBIDDEN:
                yield f"uv {args[0]}: run Python through the dev shell instead"
            if program == "emacsclient" and not {"-e", "--eval"} & set(args):
                yield "emacsclient: open files with the emacs binary"
            if program == "firefox-esr" and "--new-tab" not in args:
                yield "firefox-esr: open URLs with --new-tab"
            if program in SCANNERS and STORE_ROOTS & set(args):
                yield f"{program} over /nix/store: {STORE_ADVICE}"
            if any(STORE_GLOB.search(arg) for arg in args):
                yield f"wildcard over /nix/store: {STORE_ADVICE}"


        def commit_messages(args):
            for i, arg in enumerate(args):
                if arg in ("-m", "--message") and i + 1 < len(args):
                    yield args[i + 1]
                elif arg.startswith("--message="):
                    yield arg.split("=", 1)[1]
                elif arg.startswith("-m") and len(arg) > 2:
                    yield arg[2:]
                elif arg in ("-F", "--file") and i + 1 < len(args):
                    path = pathlib.Path(args[i + 1])
                    if path.is_file():
                        yield path.read_text(errors="replace")


        def message_problems(message, banned_words):
            if re.search(r"\b(claude|anthropic)\b", message, re.IGNORECASE):
                yield "commit message mentions Claude or Anthropic"
            if "—" in message:
                yield "commit message uses an em dash"
            for word in banned_words:
                if re.search(rf"\b{re.escape(word)}\b", message, re.IGNORECASE):
                    yield f"commit message uses the banned word {word!r}"


        def main():
            line = next(
                text
                for text in pathlib.Path(sys.argv[1]).read_text().splitlines()
                if text.startswith("**Words to avoid:**")
            )
            banned_words = re.findall(r'"([^"]+)"', line)
            command = json.load(sys.stdin).get("tool_input", {}).get("command", "")
            try:
                parsed = list(commands(command))
            except ValueError:
                return 0
            problems = []
            for program, args in parsed:
                problems.extend(command_problems(program, args))
                if program == "git" and "commit" in args:
                    for message in commit_messages(args):
                        problems.extend(message_problems(message, banned_words))
            if problems:
                print("Blocked by CLAUDE.md:", *problems, sep="\n  ", file=sys.stderr)
                return 2
            return 0


        sys.exit(main())
      '';
    in
    {
      options.brew.claude-code = {
        enable = lib.mkEnableOption "Claude Code CLI";
        ghTokenFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          description = "Path to file containing GitHub personal access token";
        };
      };

      config = lib.mkIf cfg.enable {
        home.packages = with pkgs; [
          recap-triage
          tricorder
        ];
        programs.mcp.enable = true;
        mcp-servers.programs = {
          nixos.enable = true;
          git.enable = true;
          github = {
            enable = true;
            passwordCommand = lib.mkIf (cfg.ghTokenFile != null) {
              GITHUB_PERSONAL_ACCESS_TOKEN = [
                "cat"
                cfg.ghTokenFile
              ];
            };
          };
        };
        programs.mcp.servers = {
          clan.command = lib.getExe pkgs.clan-mcp-wrapped;
          gitlab.command = lib.getExe pkgs.gitlab-mcp;
        };
        programs.claude-code = {
          enable = true;
          enableMcpIntegration = true;
          lspServers.haskell = {
            command = "haskell-language-server-wrapper";
            args = [ "--lsp" ];
            extensionToLanguage = {
              ".hs" = "haskell";
              ".lhs" = "haskell";
            };
          };
          # Skills that read a running tricorder daemon's build and test
          # state through its CLI.
          plugins.tricorder = "${inputs.tricorder}/agent-plugins/tricorder";
          settings = {
            alwaysThinkingEnabled = true;
            enableArtifact = false;
            hooks = {
              PreToolUse = [
                {
                  matcher = "Bash";
                  hooks = [
                    {
                      type = "command";
                      command = "${lib.getExe checkBashCommand} ${../configurations/claude-code/CLAUDE.md}";
                    }
                  ];
                }
              ];
              PostToolUse = [
                {
                  matcher = "Edit|MultiEdit|Write";
                  hooks = [
                    {
                      type = "command";
                      command = lib.getExe lintEditedHaskell;
                    }
                  ];
                }
              ];
              Stop = [
                {
                  hooks = [
                    {
                      type = "command";
                      command = lib.getExe gateChangedHaskell;
                    }
                  ];
                }
              ];
            };
            permissions.defaultMode = "auto";
            permissions.deny = [ "mcp__claude_ai_Claude_Docs" ];
            permissions.allow = [
              # Web
              "WebSearch"
              "WebFetch(domain:raw.githubusercontent.com)"
              "WebFetch(domain:github.com)"
              "WebFetch(domain:discourse.nixos.org)"
              "WebFetch(domain:hackage.haskell.org)"
              "WebFetch(domain:flake.parts)"
              "WebFetch(domain:pyproject-nix.github.io)"
              "WebFetch(domain:inside.java)"
              "WebFetch(domain:wiki.openjdk.org)"
              "WebFetch(domain:bugs.openjdk.org)"
              "WebFetch(domain:gvolpe.com)"
              "WebFetch(domain:greenfield.blog)"
              "WebFetch(domain:thurs.dev)"
              "WebFetch(domain:firefox-source-docs.mozilla.org)"
              "WebFetch(domain:searchfox.org)"
              "WebFetch(domain:cat-in-136.github.io)"
              "WebFetch(domain:intoli.com)"
              "WebFetch(domain:bugzilla.mozilla.org)"

              # Read-only system inspection
              "Bash(ls:*)"
              "Bash(find:*)"
              "Bash(grep:*)"
              "Bash(wc:*)"
              "Bash(sort:*)"
              "Bash(echo:*)"
              "Bash(ps:*)"
              "Bash(top:*)"
              "Bash(ss:*)"
              "Bash(mount:*)"
              "Bash(lsusb:*)"
              "Bash(dmesg:*)"
              "Bash(command:*)"
              "Bash(journalctl:*)"
              "Bash(systemctl status:*)"
              "Bash(systemctl list-timers:*)"
              "Bash(systemctl --user list-timers:*)"
              "Bash(crontab:*)"
              "Bash(sudo crontab:*)"
              "Bash(docker ps:*)"
              "Bash(docker stats:*)"
              "Bash(virsh list:*)"
              "Bash(sudo virsh:*)"

              # Dev tools
              "Bash(gh api:*)"
              "Bash(curl:*)"
              "Bash(python3:*)"
              "Bash(emacs:*)"
              "Bash(nix develop:*)"
              "Bash(tricorder status:*)"
              "Bash(tricorder test suites:*)"
              # tricorder before 1.0, which projects that pin their own
              # tricorder input still run.
              "Bash(tricorder test-results:*)"
              "Bash(tricorder source:*)"
              "Bash(tricorder log:*)"
              "Bash(tricorder eval-comments:*)"
              "Skill(tricorder:tricorder)"
              "Skill(tricorder:tricorder-cli)"
              "Bash(nix-prefetch-git:*)"
              "Bash(nix-prefetch-url:*)"
            ];
          };
          context = ../configurations/claude-code/CLAUDE.md;
          skills = builtins.mapAttrs (name: _: ../configurations/claude-code/skills/${name}) (
            builtins.readDir ../configurations/claude-code/skills
          );
        };
      };
    };
}
