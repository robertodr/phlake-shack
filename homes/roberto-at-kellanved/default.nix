{ pkgs, ... }:
let
  t3code = pkgs.llm-agents.t3code.override { providerPackages = [ ]; };
in
{
  home.stateVersion = "24.11";
  home.packages = [
    pkgs.llm-agents.beads
    pkgs.oleafly
    pkgs.vibefeld
    (pkgs.llm-agents.t3code-desktop.override { inherit t3code; })
  ];

  profiles.agent-clis = {
    egm.enable = true;
    rtkHooks.enable = true;
    sonarqube.enable = true;
  };

  programs = {
    claude-code.enable = true;
    codex.enable = true;
    antigravity-cli.enable = true;
    mistral-vibe.enable = true;
    t3code = {
      enable = true;
      package = t3code;
    };

    ssh.settings = {
      dancer.hostname = "dancer.tail99ea27.ts.net";
      dancer-lan = {
        hostname = "192.168.68.104";
        user = "roberto";
        forwardAgent = false;
      };
    };
  };

  imports = [
    ../profiles/base
    ../profiles/development
    ../profiles/desktop
    ../profiles/git/desktop.nix
    ../profiles/git/onepassword.nix
    ../profiles/ssh/onepassword.nix
    ../profiles/kenn-forge
  ];
}
