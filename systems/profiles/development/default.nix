{
  imports = [
    ../programs/nix-ld
  ];

  # A preference in config.toml alone loses to profiles and command-line flags.
  environment.etc."codex/requirements.toml".text = ''
    [features]
    code_mode = true
  '';
}
