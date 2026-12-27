{
  config,
  lib,
  pkgs,
  ...
}:
let
  unlockKeyring = pkgs.writeShellApplication {
    name = "unlock-keyring";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      exec ${pkgs.python3}/bin/python3 -I ${./unlock-keyring.py} "$@"
    '';
  };
in
{

  imports = [
    ../profiles/base
    ../profiles/development
  ];

  home = {
    username = "roberto";
    homeDirectory = "/home/roberto";
    stateVersion = "26.05";
    packages = [
      pkgs.llm-agents.beads
      pkgs.tmux
      pkgs.vibefeld
      unlockKeyring
    ];
  };

  # Dancer updates Pi packages explicitly with `pi update --extensions`.
  # Framework uses the background timer.
  systemd.user.timers.pi-update-extensions.Install.WantedBy = lib.mkForce [ ];

  services.ssh-agent.enable = true;

  systemd.user.services.t3code.Service = {
    WorkingDirectory = "%h";
    Environment = [
      "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin"
      "T3CODE_TAILSCALE_SERVE=false"
    ];
    UMask = "0077";
    # `t3 serve` prints a startup pairing credential on stdout, even without
    # a terminal. Keep it out of the journal; create short-lived links over SSH.
    StandardOutput = "null";
    StandardError = "journal";
  };

  profiles.agent-clis = {
    egm.enable = true;
    rtkHooks.enable = true;
    sonarqube = {
      enable = true;
      mcp.enable = false;
    };
  };

  programs = {
    # Bash hands interactive logins off to Fish on Dancer.
    fish.interactiveShellInit = ''
      if set -q SSH_TTY; and test -n "$SSH_TTY"; and isatty stdin
        ${lib.getExe unlockKeyring} >/dev/null
      end
    '';

    codex.enable = true;
    antigravity-cli.enable = true;
    mistral-vibe.enable = true;
    t3code = {
      enable = true;
      # Use providers from the host profile, not the package's bundled providers.
      package = pkgs.llm-agents.t3code.override { providerPackages = [ ]; };
      userSettings.enableProviderUpdateChecks = false;
      server = {
        enable = true;
        extraArgs = [
          "--no-browser"
          "--host"
          "127.0.0.1"
          "--port"
          "3773"
        ];
      };
    };

    git.settings.user.signingkey = "${config.home.homeDirectory}/.ssh/git_signing_ed25519";

    # Distinguish the headless host in both local and SSH terminals.
    starship.settings = {
      format = lib.mkForce ''
        [┌─](bold blue) $username$hostname:$directory
        [│](bold blue) $time $battery$nix_shell$python$rust
        [└─](bold blue) $git_branch$git_state$git_status$character'';
      # SSH renders with the connecting terminal's font. Use text rather than
      # private-use glyphs; absent modules should leave no empty delimiters.
      nix_shell.symbol = lib.mkForce "nix ";
      python.symbol = lib.mkForce "py";
      rust.symbol = lib.mkForce "rs";
      git_branch.symbol = lib.mkForce "git:";
      git_branch.format = lib.mkForce "[$symbol$branch]($style) ";
      git_status = {
        format = lib.mkForce "($ahead_behind$staged$modified$untracked$deleted )";
        staged = lib.mkForce "[S$count](yellow)";
        modified = lib.mkForce "[M$count](green)";
        untracked = lib.mkForce "[?$count](blue)";
        deleted = lib.mkForce "[D$count](red)";
      };
      directory.read_only = " ro";
      battery = {
        format = "[bat $percentage]($style) ";
        display = [
          {
            threshold = 10;
            style = "bold red";
          }
          {
            threshold = 30;
            style = "bold yellow";
          }
          {
            threshold = 100;
            style = "bold cyan";
          }
        ];
      };
      username.style_user = lib.mkForce "bold cyan";
      hostname.format = lib.mkForce "[@](bold cyan)[$hostname](bold cyan)";
      directory.style = lib.mkForce "bold #5fafff";
      character.success_symbol = lib.mkForce "[>](bold cyan) ";
    };
  };

}
