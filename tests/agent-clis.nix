{ self, pkgs }:
let
  inherit (pkgs) lib;
  linux = lib.genAttrs [ "dancer" "kellanved" ] (name: {
    inherit (self.nixosConfigurations.${name}) pkgs;
    config = self.nixosConfigurations.${name}.config.home-manager.users.roberto;
  });
  homes = linux // {
    crokus = self.homeConfigurations."robertoeikas@crokus";
  };
  managed =
    home:
    lib.mapAttrs' (_: file: lib.nameValuePair file.target file) (
      lib.filterAttrs (_: file: file.enable) home.config.home.file
    );
  sonarCli = home: lib.findFirst (p: lib.getName p == "sonarqube-cli") null home.config.home.packages;
  sonarMcpEnabled = host: host != "dancer";
  codexActivation =
    home:
    let
      data = home.config.home.activation.codexMutableSettings.data;
      assignment = "display_path=${lib.escapeShellArg "${home.config.home.homeDirectory}/.codex/config.toml"}";
    in
    assert lib.hasInfix assignment data;
    lib.replaceStrings [ assignment ] [ ''display_path="$CODEX_HOME/config.toml"'' ] data;
  checkMcp =
    mode: home:
    let
      files = managed home;
    in
    ''
      ${lib.getExe pkgs.python3} ${./agent-clis-mcp.test.py} ${mode} \
        ${lib.getExe home.pkgs.llm-agents.codegraph} ${lib.getExe (sonarCli home)} \
        "$CODEX_HOME/config.toml" \
        ${files.".gemini/config/mcp_config.json".source} \
        ${files.".pi/agent/mcp.json".source} \
        ${lib.optionalString home.config.programs.claude-code.enable
          files.".claude/skills/claude-code-home-manager".source
        }
    '';
  kellanvedMcpOptOut = linux.kellanved // {
    config =
      (self.nixosConfigurations.kellanved.extendModules {
        modules = [ { home-manager.users.roberto.profiles.agent-clis.sonarqube.mcp.enable = false; } ];
      }).config.home-manager.users.roberto;
  };
  checks = lib.mapAttrs (
    host: home:
    let
      inherit (home.config) programs;
      agents = home.pkgs.llm-agents;
      files = managed home;
      installed = package: builtins.elem package.outPath (map (p: p.outPath) home.config.home.packages);
      context = ../homes/profiles/agent-clis/AGENTS.md;
      antigravity = host != "crokus";
      claude = host != "dancer";
      piSonarqube = ".pi/agent/hm-packages/sonarqube";
      piBundle = toString files.${piSonarqube}.source;
      noTree =
        root:
        !lib.any (target: target == root || lib.hasPrefix "${root}/" target) (builtins.attrNames files);
      checksForHome = {
        packages =
          installed agents.rtk
          && installed agents.annot
          && installed agents.plannotator
          && installed agents.beads == (linux ? ${host})
          && installed agents.claude-code == claude
          && programs.codex.enable
          && programs.codex.package == agents.codex
          && installed agents.codex
          && programs.antigravity-cli.enable == antigravity
          && !installed agents.antigravity-cli
          && (!antigravity || installed programs.antigravity-cli.package)
          && (home.config.home.activation ? agySandboxRuntime) == antigravity
          && programs.claude-code.enable == claude
          && (
            if claude then
              programs.claude-code.package == agents.claude-code
              && programs.claude-code.finalPackage == agents.claude-code
            else
              !lib.any (p: lib.getName p == "claude-code") home.config.home.packages
          );
        mistral-vibe =
          programs.mistral-vibe.enable == (linux ? ${host})
          && installed agents.mistral-vibe == programs.mistral-vibe.enable
          && (!programs.mistral-vibe.enable || programs.mistral-vibe.package == agents.mistral-vibe)
          && noTree ".vibe";
        code-mode =
          !(home.config.home.sessionVariables ? CLAUDE_CODE_EXPERIMENTAL_CODE_MODE)
          &&
            (programs.claude-code.settings.env.CLAUDE_CODE_EXPERIMENTAL_CODE_MODE or null)
            == (if claude then "1" else null)
          && programs.codex.settings.features.code_mode
          && (
            !(linux ? ${host})
            || (
              let
                requirements = self.nixosConfigurations.${host}.config.environment.etc."codex/requirements.toml";
              in
              requirements.enable
              && requirements.mode == "symlink"
              && builtins.fromTOML requirements.text == { features.code_mode = true; }
            )
          );
        egm =
          let
            pin = "elephant-goldfish-model-63e239d8d4c3ddc6774faf533b4997405f78c549";
          in
          home.config.profiles.agent-clis.egm.enable
          && (files ? ".gemini/config/plugins/egm") == antigravity
          && files ? ".codex/plugins/cache/egm"
          && files ? ".codex/marketplaces/egm"
          && (files ? ".claude/skills/egm") == claude
          && (!claude || files.".claude/skills/egm".source.name == pin)
          && (
            host != "kellanved"
            || files.".gemini/config/plugins/egm".source == files.".claude/skills/egm".source
          );
        sonarqube =
          home.config.profiles.agent-clis.sonarqube.enable
          && sonarCli home != null
          && files ? ${piSonarqube}
          && builtins.elem "./hm-packages/sonarqube" programs.pi-coding-agent.settings.packages
          && (files ? ".gemini/config/plugins/sonarqube") == antigravity
          && files ? ".codex/plugins/cache/sonar"
          && files ? ".codex/marketplaces/sonar"
          && programs.codex.settings.plugins."sonarqube@sonar".enabled
          && programs.codex.settings.marketplaces ? sonar
          && (files ? ".claude/skills/sonarqube") == claude
          && (!claude || toString files.".claude/skills/sonarqube".source == piBundle)
          && (!antigravity || toString files.".gemini/config/plugins/sonarqube".source == piBundle)
          && toString files.".codex/marketplaces/sonar".source == piBundle;
        disabled-files =
          (antigravity || noTree ".gemini")
          && (claude || (noTree ".claude" && noTree ".config/ccstatusline"));
        pi =
          let
            pi = agents.pi.override { useBun = false; };
          in
          programs.pi-coding-agent.enable
          && programs.pi-coding-agent.package == pi
          && lib.any (
            p: lib.getName p == "pi-wrapped" && (map toString (p.paths or [ ])) == [ pi.outPath ]
          ) home.config.home.packages
          && files ? ".pi/agent/extensions/bounded-compaction";
        common-context = lib.all (target: files.${target}.source == context && !files.${target}.force) (
          [
            ".pi/agent/AGENTS.md"
            ".codex/AGENTS.md"
          ]
          ++ lib.optional claude ".claude/CLAUDE.md"
          ++ lib.optional antigravity ".gemini/AGENTS.md"
        );
        mcp =
          programs.mcp.enable
          && (programs.mcp.servers ? sonarqube) == sonarMcpEnabled host
          && (
            !sonarMcpEnabled host
            || (
              programs.mcp.servers.sonarqube.command == lib.getExe (sonarCli home)
              &&
                programs.mcp.servers.sonarqube.args == [
                  "run"
                  "mcp"
                  "--read-only"
                ]
            )
          )
          && programs.codex.enableMcpIntegration
          && programs.claude-code.enableMcpIntegration == claude
          && programs.antigravity-cli.enableMcpIntegration == antigravity
          && (antigravity || programs.antigravity-cli.mcpServers == { })
          && (files ? ".claude/skills/claude-code-home-manager") == claude
          && lib.all (target: files ? ${target} && !files.${target}.force) (
            [ ".pi/agent/mcp.json" ] ++ lib.optional antigravity ".gemini/config/mcp_config.json"
          );
        writable-codex-settings =
          !(files ? ".codex/config.toml")
          && programs.codex.mutableSettings
          && home.config.home.activation ? codexMutableSettings;
        writable-claude-settings =
          !(files ? ".claude.json")
          && !(files ? ".claude/settings.json")
          && programs.claude-code.mutableSettings == claude
          && (home.config.home.activation ? claudeCodeSettings) == claude
          && (files ? ".config/ccstatusline/settings.json") == claude;
      };
    in
    lib.mapAttrsToList (
      name: pass: lib.assertMsg pass "${host}: agent-clis ${name} failed"
    ) checksForHome
  ) homes;
in
assert lib.all lib.id (lib.concatLists (builtins.attrValues checks));
pkgs.runCommand "agent-clis" { } ''
  ${lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      host: home:
      let
        files = managed home;
        jq = lib.getExe pkgs.jq;
      in
      ''
        echo 'Checking ${host} MCP registrations'
        export HOME="$TMPDIR/${host}"
        export CODEX_HOME="$HOME/.codex"
        mkdir -p "$CODEX_HOME"
        merge() { ${codexActivation home} }
        errorEcho() { printf '%s\n' "$*" >&2; }
        DRY_RUN=1 merge
        test ! -e "$CODEX_HOME/config.toml"
        merge
        test ! -L "$CODEX_HOME/config.toml"
        test "$(stat -c %a "$CODEX_HOME/config.toml")" = 600
        ${checkMcp (if sonarMcpEnabled host then "enabled" else "disabled") home}
        ${lib.optionalString (host == "kellanved") ''
          echo 'Checking SonarQube MCP opt-out on an already configured home'
          ${codexActivation kellanvedMcpOptOut}
          ${checkMcp "disabled" kellanvedMcpOptOut}
          ${lib.getExe home.pkgs.llm-agents.codex} mcp get sonarqube --json | ${jq} -e '.enabled == false'
          merge
          ${checkMcp "enabled" home}
        ''}
        ${lib.getExe home.pkgs.llm-agents.codex} mcp add local-test -- true
        printf '\n[projects."/scratch/example"]\ntrust_level = "untrusted"\n' >> "$CODEX_HOME/config.toml"
        sed -i 's/^code_mode = true$/code_mode = false/' "$CODEX_HOME/config.toml"
        grep -Fx 'code_mode = false' "$CODEX_HOME/config.toml"
        cp "$CODEX_HOME/config.toml" before
        DRY_RUN=1 merge
        cmp before "$CODEX_HOME/config.toml"
        merge
        ${lib.getExe pkgs.python3} - "$CODEX_HOME/config.toml" <<'PY'
        import sys, tomllib
        with open(sys.argv[1], "rb") as handle:
            config = tomllib.load(handle)
        assert config["projects"]["/scratch/example"]["trust_level"] == "untrusted"
        assert config["mcp_servers"]["local-test"]["command"] == "true"
        assert config["features"]["code_mode"] is True
        PY
        cp "$CODEX_HOME/config.toml" after
        merge
        cmp after "$CODEX_HOME/config.toml"
        mkdir -p "$CODEX_HOME/marketplaces" "$CODEX_HOME/plugins/cache" "$HOME/.gemini/config/plugins"
        ln -s ${files.".gemini/config/mcp_config.json".source} "$HOME/.gemini/config/mcp_config.json"
        ${lib.getExe home.config.programs.antigravity-cli.package} mcp list > agy-mcp
        grep -Eq '^notion +http +enabled +https://mcp[.]notion[.]com/mcp$' agy-mcp
        grep -Eq '^paperpile +http +enabled +https://mcp[.]paperpile[.]com/$' agy-mcp
        ${lib.optionalString home.config.profiles.agent-clis.egm.enable ''
          bundle=${files.".codex/marketplaces/egm".source}
          ln -s "$bundle" "$CODEX_HOME/marketplaces/egm"
          ln -s ${files.".codex/plugins/cache/egm".source} "$CODEX_HOME/plugins/cache/egm"
          ln -s ${files.".gemini/config/plugins/egm".source} "$HOME/.gemini/config/plugins/egm"
          # Relocate the absolute marketplace path from the real home to this fixture.
          sed -i "s|${home.config.home.homeDirectory}/.codex/marketplaces/egm|$CODEX_HOME/marketplaces/egm|g" "$CODEX_HOME/config.toml"
          ${lib.getExe home.pkgs.llm-agents.codex} plugin list --json --marketplace egm | ${lib.getExe pkgs.jq} -e '
            .installed | length == 1 and .[0].pluginId == "egm@egm" and .[0].enabled and .[0].marketplaceSource.sourceType == "local"'
          test "$(realpath "$CODEX_HOME/plugins/cache/egm/egm/0.1.1/agents/codebase_details.md")" = "$bundle/agents/codebase_details.md"
          ${home.config.programs.antigravity-cli.package}/bin/agy plugin list --json | ${lib.getExe pkgs.jq} -e '
            map(select(.name == "egm" and .enabled)) | length == 1 and (.[0].agents | index("egm-codebase-details") != null)'
        ''}
        echo 'Checking ${host} SonarQube plugin discovery'
        bundle=${files.".codex/marketplaces/sonar".source}
        ln -s "$bundle" "$CODEX_HOME/marketplaces/sonar"
        ln -s ${files.".codex/plugins/cache/sonar".source} "$CODEX_HOME/plugins/cache/sonar"
        ln -s ${files.".gemini/config/plugins/sonarqube".source} "$HOME/.gemini/config/plugins/sonarqube"
        sed -i "s|${home.config.home.homeDirectory}/.codex/marketplaces/sonar|$CODEX_HOME/marketplaces/sonar|g" "$CODEX_HOME/config.toml"
        ${lib.getExe home.pkgs.llm-agents.codex} plugin list --json --marketplace sonar | ${jq} -e '
          .installed | any(.pluginId == "sonarqube@sonar" and .enabled and .marketplaceSource.sourceType == "local")'
        version=$(${jq} -er .version "$bundle/.codex-plugin/plugin.json")
        test "$(realpath "$CODEX_HOME/plugins/cache/sonar/sonarqube/$version/skills/sonar-quality-gate/SKILL.md")" \
          = "$bundle/skills/sonar-quality-gate/SKILL.md"
        ${home.config.programs.antigravity-cli.package}/bin/agy plugin list --json | ${jq} -e '
          any(.name == "sonarqube" and .enabled and (.skills | index("sonar-quality-gate") != null))'
        ${lib.optionalString home.config.programs.claude-code.enable ''
          mkdir -p "$HOME/.claude/skills"
          ${lib.concatMapStringsSep "\n"
            (name: ''
              ln -s ${files.".claude/skills/${name}".source} "$HOME/.claude/skills/${name}"
            '')
            [
              "egm"
              "sonarqube"
              "claude-code-home-manager"
              "hm-rtk"
            ]
          }
          CLAUDE_CONFIG_DIR="$HOME/.claude" ${lib.getExe home.config.programs.claude-code.finalPackage} plugin list --json > claude-plugins.json
          ${jq} -e '
            . as $plugins
            | all(("egm", "sonarqube", "hm", "hm-rtk"); . as $name
                | any($plugins[]; .id == ($name + "@skills-dir") and .enabled and ((.errors // []) | length == 0)))
          ' claude-plugins.json || { cat claude-plugins.json; exit 1; }
        ''}
        export PI_CODING_AGENT_DIR="$HOME/.pi/agent"
        mkdir -p "$PI_CODING_AGENT_DIR/hm-packages" "$HOME/project"
        ln -s "$bundle" "$PI_CODING_AGENT_DIR/hm-packages/sonarqube"
        printf '%s\n' '{"packages":["./hm-packages/sonarqube"]}' > "$PI_CODING_AGENT_DIR/settings.json"
        (cd "$HOME/project" && printf '%s\n' '{"type":"get_commands"}' | \
          ${lib.getExe home.config.programs.pi-coding-agent.package} --offline --no-session --mode rpc) | ${jq} -e '
            select(.command == "get_commands") | .data.commands | map(select(.name == "skill:sonar-quality-gate")) | length == 1'
        ${lib.getExe (sonarCli home)} --version | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
        ${lib.getExe' home.config.programs.mistral-vibe.package "vibe"} --version
        ${lib.getExe' home.config.programs.mistral-vibe.package "vibe-acp"} --version
      ''
    ) linux
  )}
  touch "$out"
''
