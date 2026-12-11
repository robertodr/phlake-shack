{
  config,
  lib,
  pkgs,
  pkgsUnstable,
  ...
}:
let
  cfg = config.profiles.agent-clis.sonarqube;
  pi = config.programs.pi-coding-agent;
  piPackage = "hm-packages/sonarqube";
  cli = pkgsUnstable.sonarqube-cli;
  mcpServer = {
    command = lib.getExe cli;
    args = [
      "run"
      "mcp"
      "--read-only"
    ];
  };
  # The 2.7.0 tag predates upstream's Pi package manifest and setup skills.
  rev = "7768a052a3cd3491176a09221ea1f4f609b25696";
  bundle = pkgs.fetchzip {
    name = "sonarqube-agent-plugins-${rev}";
    url = "https://codeload.github.com/SonarSource/sonarqube-agent-plugins/tar.gz/${rev}";
    extension = "tar.gz";
    hash = "sha256-AA9bgjRvTLkIxsDgQT9oaxWDsPU+19LB37YTan5ZLVM=";
  };
  codex =
    if config.home.preferXdgDirectories then
      "${config.xdg.configHome}/codex"
    else
      "${config.home.homeDirectory}/.codex";
  marketplace = "${codex}/marketplaces/sonar";
  # Like EGM, use a real version directory so Codex enumerates it.
  cache = pkgs.runCommand "sonarqube-codex-cache" { nativeBuildInputs = [ pkgs.jq ]; } ''
    version=$(jq -er '.version | select(test("^[0-9]+[.][0-9]+[.][0-9]+$"))' ${bundle}/.codex-plugin/plugin.json)
    mkdir -p "$out/sonarqube/$version"
    cp -rs ${bundle}/. "$out/sonarqube/$version/"
  '';
in
{
  options.profiles.agent-clis.sonarqube = {
    enable = lib.mkEnableOption "the pinned SonarQube plugin in enabled agent CLIs";
    mcp.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to register the read-only SonarQube MCP server (requires login and a supported runtime).";
    };
  };

  config = lib.mkIf cfg.enable {
    programs = {
      # Keep the local package identity stable when the store path changes.
      pi-coding-agent.settings.packages = lib.mkIf pi.enable [ "./${piPackage}" ];
      codex.settings = lib.mkIf config.programs.codex.enable {
        marketplaces.sonar = {
          source_type = "local";
          source = marketplace;
        };
        plugins."sonarqube@sonar".enabled = true;
        # Codex keeps entries in its writable config. Set the flag explicitly so
        # opting out disables an existing registration on the next activation.
        mcp_servers.sonarqube = mcpServer // {
          enabled = cfg.mcp.enable;
        };
      };
      mcp.servers.sonarqube = lib.mkIf cfg.mcp.enable mcpServer;
    };
    home = {
      packages = [ cli ] ++ lib.optional config.programs.claude-code.enable pkgs.nodejs;
      # The immutable profile used this bundle revision's raw store path. Once
      # settings are writable, remove those old identities so only the stable
      # entry loads. Leave other pins and personal paths alone.
      activation.piSonarqubePackageMigration = lib.mkIf (pi.enable && pi.mutableSettings) (
        lib.hm.dag.entryAfter [ "piCodingAgentMutableSettings" ] (
          lib.hm.generators.mkImpureConfigMerger {
            inherit pkgs;
            path = "${pi.configDir}/settings.json";
            format = "json";
            empty = "{}";
            mode = "600";
            staticSettings = pkgs.writeText "pi-sonarqube-migration.json" "{}";
            jqOperation = ''
              def legacy:
                (if type == "object" then .source else . end)
                | test("^/nix/store/[a-z0-9]{32}-sonarqube-agent-plugins-7768a052a3cd3491176a09221ea1f4f609b25696/?\\z");
              $dynamic | .packages |= map(select(legacy | not))
            '';
          }
        )
      );
      file = lib.mkMerge [
        (lib.mkIf pi.enable { "${pi.configDir}/${piPackage}".source = bundle; })
        # Keep claude-hooks/hooks.json inside the plugin's resolved directory.
        (lib.mkIf config.programs.claude-code.enable {
          "${config.programs.claude-code.configDir}/skills/sonarqube".source = bundle;
        })
        (lib.mkIf config.programs.antigravity-cli.enable {
          ".gemini/config/plugins/sonarqube".source = bundle;
        })
        (lib.mkIf config.programs.codex.enable {
          "${marketplace}".source = bundle;
          "${codex}/plugins/cache/sonar".source = cache;
        })
      ];
    };
  };
}
