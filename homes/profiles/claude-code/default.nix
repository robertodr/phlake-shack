{
  config,
  pkgs,
  lib,
  ...
}:
let
  inherit (config.profiles.agent-clis) rtkHooks codeMode;
  jsonFormat = pkgs.formats.json { };
in
lib.mkIf config.programs.claude-code.enable {
  programs.claude-code = {
    package = pkgs.llm-agents.claude-code;
    # Claude Code rewrites settings.json itself (e.g. /model and /config).
    mutableSettings = true;
    settings.statusLine = {
      type = "command";
      command = lib.getExe pkgs.llm-agents.ccstatusline;
      padding = 0;
      refreshInterval = 10;
    };
  };

  # A declared hook array would replace local hooks, and a declared Code Mode
  # value would override local choices. Keep those two edits conditional.
  home.activation.claudeCodeLocalSettings = lib.mkIf (rtkHooks.enable || codeMode.enable) (
    lib.hm.dag.entryAfter [ "claudeCodeSettings" ] (
      lib.hm.generators.mkImpureConfigMerger {
        inherit pkgs;
        path = "${config.programs.claude-code.configDir}/settings.json";
        format = "json";
        empty = "{}";
        mode = "600";
        staticSettings = jsonFormat.generate "claude-code-local-settings.json" (
          lib.optionalAttrs rtkHooks.enable { rtkCommand = "${lib.getExe pkgs.llm-agents.rtk} hook claude"; }
        );
        jqOperation = ''
          $static.rtkCommand as $rtkCommand | $dynamic
          ${lib.optionalString rtkHooks.enable ''
            | (${builtins.readFile ./rtk-hooks.jq})
          ''}
          ${lib.optionalString codeMode.enable ''
            | if ((.env // {}) | has("CLAUDE_CODE_EXPERIMENTAL_CODE_MODE"))
              then . else .env = ((.env // {}) + {CLAUDE_CODE_EXPERIMENTAL_CODE_MODE: "1"}) end
          ''}
        '';
      }
    )
  );

  xdg.configFile."ccstatusline/settings.json" = {
    # force: ccstatusline writes a default settings.json on first run if the file
    # is absent, which would otherwise abort HM's checkLinkTargets forever after.
    # Darwin adopts existing dotfiles explicitly; preserve Linux's overwrite policy.
    force = pkgs.stdenv.hostPlatform.isLinux;
    source = jsonFormat.generate "ccstatusline-settings.json" {
      # Match the pinned renderer: it cannot migrate a read-only store file.
      version = 4;
      lines = [
        [
          {
            id = "1";
            type = "model";
            color = "cyan";
          }
          {
            id = "2";
            type = "thinking-effort";
          }
          {
            id = "3";
            type = "git-branch";
            color = "magenta";
          }
          {
            id = "4";
            type = "git-changes";
            color = "yellow";
          }
        ]
        [
          {
            id = "5";
            type = "context-bar";
            metadata.display = "progress-short";
          }
        ]
        [
          {
            id = "6";
            type = "current-working-dir";
            rawValue = true;
            metadata.fishStyle = "true";
          }
        ]
      ];
      flexMode = "full-until-compact";
      compactThreshold = 75;
      colorLevel = 2;
      defaultSeparator = "|";
      globalBold = true;
      gitCacheTtlSeconds = 5;
      powerline.enabled = false;
    };
  };
}
