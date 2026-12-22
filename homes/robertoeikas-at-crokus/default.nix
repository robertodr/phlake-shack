{
  config,
  lib,
  pkgs,
  ...
}:
let
  fish = lib.getExe config.programs.fish.package;
  herdrPiExtension = "${config.programs.pi-coding-agent.configDir}/extensions/herdr-agent-state.ts";
in
{

  imports = [
    ../profiles/base
    ../profiles/development
    ../profiles/git/onepassword.nix
    ../profiles/ssh/onepassword.nix
  ];
  home = {
    username = "robertoeikas";
    homeDirectory = "/Users/robertoeikas";
    stateVersion = "26.05";
    packages = [
      (pkgs.llm-agents.t3code-desktop.override {
        t3code = pkgs.llm-agents.t3code.override {
          # Finder launches do not inherit the shell's PATH.
          providerPackages = [
            config.programs.codex.package
            config.programs.claude-code.finalPackage
          ];
        };
      })
    ];
    # Home Manager cannot clean up this regular file left by the old installer.
    activation.removeLegacyHerdrPiIntegration = lib.mkIf (!config.programs.herdr.enable) (
      lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        herdrPiExtension=${lib.escapeShellArg herdrPiExtension}
        if [[ -f "$herdrPiExtension" && ! -L "$herdrPiExtension" ]] && {
          IFS= read -r header && [[ "$header" == '// installed by herdr' ]] &&
          IFS= read -r header && [[ "$header" == '// managed by herdr; reinstalling or updating the integration overwrites this file.' ]]
        } < "$herdrPiExtension"; then
          run rm -- "$herdrPiExtension"
        fi
      ''
    );
    # Home Manager 26.11 generates this file even with an empty profileExtra.
    # Keep the existing login-shell profile (including the Homebrew hook) local.
    file."./.zprofile".enable = false;
  };

  # Standalone Home Manager on a non-NixOS Nix installation: enable flakes in
  # ~/.config/nix/nix.conf. nix.package is only used to validate the file.
  nix = {
    package = pkgs.nix;
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      # Prebuilt llm-agents packages (pkgs.llm-agents). The multi-user daemon
      # only honours this if /etc/nix/nix.conf lists the cache in
      # trusted-substituters and its key in trusted-public-keys; keys set
      # here would be ignored (restricted setting) and only cause warnings.
      extra-substituters = [ "https://cache.numtide.com" ];
    };
  };

  profiles.agent-clis = {
    egm.enable = true;
    rtkHooks.enable = true;
    sonarqube.enable = true;
  };

  programs = {
    claude-code.enable = true;
    codex.enable = true;
    herdr.enable = false;

    # fish's macOS login setup (__fish_macos_set_env) rebuilds PATH from
    # /etc/paths, pushing the Nix profiles behind /usr/bin; move them back in
    # front so Nix-installed tools win over the system ones, as in zsh.
    fish.loginShellInit = ''
      fish_add_path --global --move --path $HOME/.nix-profile/bin /nix/var/nix/profiles/default/bin
    '';

    # The macOS login shell stays /bin/zsh; bootstrap fish from interactive zsh,
    # like the NixOS hosts do from bash. Managed ~/.zshenv loads the Home Manager
    # session variables. Startup files stay in $HOME so the existing, unmanaged
    # ~/.zprofile (Homebrew) is still read before ~/.zshrc.
    zsh = {
      enable = true;
      dotDir = config.home.homeDirectory;
      # The module already loads these in .zshenv for non-login shells.
      envExtra = ''
        if [[ -o login ]]; then
          . "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh"
        fi
      '';
      initContent = lib.mkBefore ''
        if [[ $(/bin/ps -o comm= -p $PPID) != *fish && -z $ZSH_EXECUTION_STRING ]]; then
          [[ -o login ]] && exec ${fish} --login
          exec ${fish}
        fi
      '';
    };
  };

}
