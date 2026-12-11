{ pkgs, self }:
let
  inherit (pkgs) lib;
  host = self.nixosConfigurations.kellanved;
  homeOf = system: system.config.home-manager.users.roberto;
  home = homeOf host;
  previous = homeOf (
    host.extendModules {
      modules = [
        {
          home-manager.users.roberto.programs.vscode.profiles.default.mutableUserSettings = lib.mkForce false;
        }
      ];
    }
  );
  target = ".config/Code/User/settings.json";
  argv = ".vscode/argv.json";
  path = "${home.home.homeDirectory}/${target}";
  settingsSource = previous.home.file.${path}.source;
  argvSource = home.home.file.${argv}.source;
  data = home.home.activation.vscodeMutableUserSettings.data;
  invocation = "vscodeMutableSettings ${lib.escapeShellArg path}";
  merge = lib.replaceStrings [ invocation ] [ ''vscodeMutableSettings "$HOME/${target}"'' ] data;
  # Exercise Home Manager's real link/unlink code without the rest of either
  # generation touching the fixture. The store-link suffix is significant.
  generationFiles =
    name: withSettings:
    pkgs.runCommand "vscode-${name}-home-manager-files" { } ''
      mkdir -p "$out/.vscode"
      ln -s ${argvSource} "$out/${argv}"
      ${lib.optionalString withSettings ''
        mkdir -p "$out/${dirOf target}"
        ln -s ${settingsSource} "$out/${target}"
      ''}
    '';
in
assert home.home.fileActivator == "legacy";
assert home.programs.vscode.profiles.default.mutableUserSettings;
assert !(home.home.file ? ${path});
assert lib.elem "linkGeneration" home.home.activation.vscodeMutableUserSettings.after;
assert lib.hasInfix invocation data;
assert previous.home.file.${argv}.source == argvSource;
assert previous.home.file.".vscode/extensions".source == home.home.file.".vscode/extensions".source;
assert
  previous.xdg.dataFile."applications/code.desktop".source
  == home.xdg.dataFile."applications/code.desktop".source;
assert !home.programs.vscode.profiles.default.enableMcpIntegration;
assert !(home.home.file ? "${dirOf path}/mcp.json");
pkgs.runCommand "vscode-settings-activation" { nativeBuildInputs = [ pkgs.jq ]; } ''
  export HOME="$TMPDIR/home"
  export VERBOSE_ARG=
  settings="$HOME/${target}"
  mcp="$(dirname "$settings")/mcp.json"
  mkdir -p "$HOME" "$TMPDIR/immutable" "$TMPDIR/mutable"
  ln -s ${generationFiles "immutable" true} "$TMPDIR/immutable/home-files"
  ln -s ${generationFiles "mutable" false} "$TMPDIR/mutable/home-files"
  _i() { :; }
  errorEcho() { printf '%s\n' "$*" >&2; }
  verboseEcho() { :; }
  run() { if [[ ! -v DRY_RUN ]]; then "$@"; fi; }
  link_generation() { ${home.home.activation.linkGeneration.data} }
  activate() { ${merge} }
  rollback_cleanup() { ${previous.home.activation.vscodeImmutableUserSettings.data} }

  newGenPath="$TMPDIR/immutable"
  link_generation
  test -L "$settings"
  cmp "$settings" ${settingsSource}
  oldGenPath="$newGenPath"
  newGenPath="$TMPDIR/mutable"
  link_generation
  test ! -e "$settings" && test ! -L "$settings"
  DRY_RUN=1 activate
  test ! -e "$settings"
  activate
  test ! -L "$settings"
  test "$(stat -c %a "$settings")" = 600
  cmp "$HOME/${argv}" ${argvSource}
  jq -S . ${settingsSource} > declared
  jq -S . "$settings" | cmp - declared

  # An independent upgrade with a preexisting writable JSONC file.
  cat > "$settings" <<'JSONC'
  {
    // VS Code permits comments and trailing commas.
    "editor.rulers": [72],
    "telemetry.telemetryLevel": "all",
    "update.mode": "default",
    "extensions.autoCheckUpdates": true,
    "window.titleBarStyle": "native",
    "workbench.colorTheme": "Default Dark Modern",
    "[git-commit]": {"editor.rulers": [65], "editor.wordWrap": "on"},
    "workbench.colorCustomizations": {
      "tree.indentGuidesStroke": "#ffffff",
      "editor.background": "#001122",
    },
  }
  JSONC
  chmod 640 "$settings"
  printf '%s\n' '{"servers":{}}' > "$mcp"
  cp "$mcp" mcp-before
  cp "$settings" before
  DRY_RUN=1 activate
  cmp before "$settings"
  activate
  test "$(stat -c %a "$settings")" = 640
  jq -S '. + {"workbench.colorTheme":"Default Dark Modern"}
    | .["[git-commit]"]["editor.wordWrap"] = "on"
    | .["workbench.colorCustomizations"]["editor.background"] = "#001122"' declared > expected
  jq -S . "$settings" | cmp - expected
  cmp mcp-before "$mcp"
  cp "$settings" after
  activate
  cmp after "$settings"

  # Normal collision/backup handling remains required for edited files on rollback.
  newGenPath="$TMPDIR/immutable"
  rollback_cleanup
  cmp after "$settings"

  printf '%s\n' '{"editor.rulers": [' > "$settings"
  cp "$settings" malformed
  # Run the generated node in a subshell: it exits on parse failures.
  if (activate); then echo 'Unexpected VS Code settings merge' >&2; exit 1; fi
  cmp malformed "$settings"
  touch "$out"
''
