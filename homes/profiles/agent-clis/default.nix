{
  config,
  lib,
  pkgs,
  ...
}:
let
  context = ./AGENTS.md;
in
{
  imports = [
    ./egm.nix
    ./rtk-hooks.nix
    ./sonarqube.nix
    ./agy-sandbox.nix
  ];

  options.profiles.agent-clis.codeMode.enable =
    lib.mkEnableOption "native experimental Code Mode for Claude and Codex";

  config = {
    programs = {
      pi-coding-agent = { inherit context; };
      claude-code = lib.mkIf config.programs.claude-code.enable {
        inherit context;
        enableMcpIntegration = true;
      };
      codex = lib.mkIf config.programs.codex.enable {
        # Keep project trust and other undeclared settings writable.
        mutableSettings = true;
        settings.features.code_mode = lib.mkIf config.profiles.agent-clis.codeMode.enable true;
        package = pkgs.llm-agents.codex;
        inherit context;
        enableMcpIntegration = true;
      };
      antigravity-cli = lib.mkIf config.programs.antigravity-cli.enable {
        package = lib.mkDefault pkgs.llm-agents.antigravity-cli;
        context.AGENTS = context;
        enableMcpIntegration = true;
      };
    };
  };
}
