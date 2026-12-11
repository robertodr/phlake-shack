{ pkgs, self }:
let
  inherit (pkgs) lib;
  linuxHome = host: host.config.home-manager.users.roberto;
  host = self.nixosConfigurations.kellanved;
  home = linuxHome host;
  homes = [
    home
    (linuxHome self.nixosConfigurations.dancer)
  ];
  crokus = self.homeConfigurations."robertoeikas@crokus".config;
  legacyExtension = "extensions/herdr-agent-state.ts";
  cleanup = crokus.home.activation.removeLegacyHerdrPiIntegration.data;
  extensionPath = "${crokus.programs.pi-coding-agent.configDir}/${legacyExtension}";
  cleanupScript =
    lib.replaceStrings
      [ "herdrPiExtension=${lib.escapeShellArg extensionPath}" ]
      [ ''herdrPiExtension="$HOME/.pi/agent/${legacyExtension}"'' ]
      cleanup;
  target = "herdr/config.toml";
  validHome =
    cfg:
    cfg.programs.herdr.enable
    && cfg.programs.herdr.mutableSettings
    && cfg.home.activation ? installHerdrPiIntegration
    && !(cfg.home.activation ? removeLegacyHerdrPiIntegration)
    &&
      cfg.programs.herdr.settings == {
        keys.prefix = "ctrl+b";
        onboarding = false;
      }
    && !(cfg.xdg.configFile ? ${target})
    && lib.elem "linkGeneration" cfg.home.activation.herdrMutableSettings.after;
  previous = linuxHome (
    host.extendModules {
      modules = [ { home-manager.users.roberto.programs.herdr.mutableSettings = lib.mkForce false; } ];
    }
  );
  oldSource = previous.xdg.configFile.${target}.source;
  data = home.home.activation.herdrMutableSettings.data;
  assignment = "display_path=${lib.escapeShellArg "${home.xdg.configHome}/${target}"}";
  script = lib.replaceStrings [ assignment ] [ ''display_path="$XDG_CONFIG_HOME/${target}"'' ] data;
  herdr = lib.getExe home.programs.herdr.package;
in
assert lib.assertMsg (lib.all validHome homes)
  "Herdr must merge the same settings after link generation on both Linux homes";
assert lib.hasInfix assignment data;
assert cleanupScript != cleanup;
assert !crokus.programs.herdr.enable;
assert !(crokus.home.activation ? installHerdrPiIntegration);
assert !(crokus.home.activation ? herdrMutableSettings);
assert !(crokus.xdg.configFile ? ${target});
assert !lib.any (package: lib.getName package == "herdr") crokus.home.packages;
pkgs.runCommand "herdr-settings-activation" { } ''
  export HOME="$TMPDIR/home"
  export XDG_CONFIG_HOME="$HOME/.config"
  export XDG_RUNTIME_DIR="$TMPDIR/run"
  export reload_log="$TMPDIR/reloads"
  export herdr=${lib.escapeShellArg herdr}
  mkdir -p "$XDG_RUNTIME_DIR"
  settings="$XDG_CONFIG_HOME/${target}"
  errorEcho() { printf '%s\n' "$*" >&2; }
  verboseEcho() { :; }
  run() {
    if [[ -v DRY_RUN ]]; then return; fi
    if [[ "$1" == "$herdr" ]]; then
      # Assert reload is requested only after a real, valid merge. Do not
      # start a daemon or send a request to any running Herdr session.
      [[ "$#" == 3 && "$2" == server && "$3" == reload-config ]] || exit 1
      "$herdr" config check >> "$reload_log" || exit 1
    else
      "$@"
    fi
  }
  export -f errorEcho run
  activate() { bash -e -c ${lib.escapeShellArg script}; }
  rollback_cleanup() { ${previous.home.activation.herdrImmutableSettings.data} }
  reject_merge() {
    rm -f "$reload_log"
    if activate; then echo 'Unexpected Herdr config merge' >&2; exit 1; fi
    test ! -e "$reload_log"
  }

  DRY_RUN=1 activate
  test ! -e "$settings"
  test ! -e "$reload_log"
  activate
  test ! -L "$settings"
  test "$(stat -c %a "$settings")" = 600
  cmp "$settings" ${oldSource}
  test -s "$reload_log"

  # An unchanged writable file can go back to an immutable generation.
  newGenPath="$TMPDIR/old-gen"
  mkdir -p "$newGenPath/home-files/.config/herdr"
  ln -s ${oldSource} "$newGenPath/home-files/.config/${target}"
  rollback_cleanup
  test ! -e "$settings"
  ln -s ${oldSource} "$settings"
  reject_merge
  test -L "$settings"
  # The native merger runs after Home Manager removes its old managed link.
  rm "$settings"

  cat > "$settings" <<'TOML'
  onboarding = true
  [keys]
  prefix = "f12"
  clear_pane = "prefix+ctrl+k"
  [theme]
  name = "catppuccin-latte"
  [ui]
  sidebar_width = 32
  [terminal]
  new_cwd = "follow"
  TOML
  chmod 640 "$settings"
  cp "$settings" before
  DRY_RUN=1 activate
  cmp before "$settings"
  test ! -e "$reload_log"
  activate
  test -s "$reload_log"
  test "$(stat -c %a "$settings")" = 640
  ${lib.getExe pkgs.python3} - before "$settings" <<'PY'
  import sys, tomllib
  with open(sys.argv[1], "rb") as before, open(sys.argv[2], "rb") as after:
      expected = tomllib.load(before)
      expected["onboarding"] = False
      expected["keys"]["prefix"] = "ctrl+b"
      assert tomllib.load(after) == expected
  PY
  cp "$settings" after
  activate
  cmp after "$settings"
  rollback_cleanup
  cmp after "$settings"

  printf 'onboarding = [\n' > "$settings"
  cp "$settings" invalid
  reject_merge
  cmp invalid "$settings"

  # Use the real generated Pi extension; only remove recognized installer
  # output from Crokus, never an unrelated extension or symlink.
  cleanup_pi() { ${cleanupScript} }
  export PI_CODING_AGENT_DIR="$HOME/.pi/agent"
  extension="$PI_CODING_AGENT_DIR/${legacyExtension}"
  mkdir -p "$(dirname "$extension")"
  "$herdr" integration install pi
  cp "$extension" installed
  printf '// personal extension\n' > "$PI_CODING_AGENT_DIR/extensions/personal.ts"
  DRY_RUN=1 cleanup_pi
  cmp installed "$extension"
  cleanup_pi
  test ! -e "$extension"
  grep -Fx '// personal extension' "$PI_CODING_AGENT_DIR/extensions/personal.ts"
  ln -s "$PWD/installed" "$extension"
  cleanup_pi
  test -L "$extension"
  rm "$extension"
  printf '// installed by herdr\n// personal override\n' > "$extension"
  cp "$extension" manual
  cleanup_pi
  cmp manual "$extension"
  touch "$out"
''
