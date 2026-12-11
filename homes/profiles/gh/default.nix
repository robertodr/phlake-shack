{ pkgs, ... }:
{
  programs.gh = {
    enable = true;
    extensions = [
      pkgs.gh-dash
      pkgs.gh-stack
    ];
  };

  programs.github-copilot-cli = {
    enable = true;
    package = pkgs.llm-agents.copilot-cli;
  };
}
