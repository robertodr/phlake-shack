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

  config = {
    # The upstream module links even an empty config. Leave it writable for
    # Vibe's setup wizard and in-app preferences unless we declare settings.
    home.file = lib.mkIf (
      config.programs.mistral-vibe.enable && config.programs.mistral-vibe.settings == { }
    ) { ".vibe/config.toml".enable = lib.mkDefault false; };

    programs = {
      pi-coding-agent = { inherit context; };
      claude-code = lib.mkIf config.programs.claude-code.enable {
        inherit context;
        enableMcpIntegration = true;
      };
      codex = lib.mkIf config.programs.codex.enable {
        # Keep project trust and other undeclared settings writable.
        mutableSettings = true;
        settings.features.code_mode = true;
        package = pkgs.llm-agents.codex;
        inherit context;
        enableMcpIntegration = true;
      };
      mistral-vibe = lib.mkIf config.programs.mistral-vibe.enable {
        package = lib.mkDefault pkgs.llm-agents.mistral-vibe;
      };
      antigravity-cli = lib.mkIf config.programs.antigravity-cli.enable {
        package = lib.mkDefault pkgs.llm-agents.antigravity-cli;
        context.AGENTS = context;
        enableMcpIntegration = true;
      };
    };
  };
}
