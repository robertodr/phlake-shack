{ pkgs, self }:
let
  inherit (pkgs) lib;
  host = name: self.nixosConfigurations.${name}.config.home-manager.users.roberto;
  homes = [
    (host "kellanved")
    (host "dancer")
    self.homeConfigurations."robertoeikas@crokus".config
  ];
  validHome =
    home:
    let
      inherit (home.programs.pi-coding-agent) configDir mutableSettings;
      inherit (home.home) activation file;
    in
    mutableSettings
    && !(file ? "${configDir}/settings.json")
    && lib.elem "linkGeneration" activation.piCodingAgentMutableSettings.after
    && lib.elem "piCodingAgentMutableSettings" activation.piSonarqubePackageMigration.after;
  gitPackage = "git:https://github.com/example/example-plugin@managed";
  localPackage = "./local/addon";
  fixture =
    (self.nixosConfigurations.kellanved.extendModules {
      modules = [
        {
          home-manager.users.roberto.programs.pi-coding-agent.settings.packages = lib.mkAfter [
            gitPackage
            localPackage
          ];
        }
      ];
    }).config.home-manager.users.roberto;
  pi = fixture.programs.pi-coding-agent;
  activationFor =
    name:
    let
      data = fixture.home.activation.${name}.data;
      assignment = "display_path=${lib.escapeShellArg "${pi.configDir}/settings.json"}";
    in
    assert lib.hasInfix assignment data;
    lib.replaceStrings [ assignment ] [ ''display_path="$PI_CODING_AGENT_DIR/settings.json"'' ] data;
  declared = (pkgs.formats.json { }).generate "pi-declared-fixture.json" pi.settings;
in
assert lib.assertMsg (lib.all validHome homes) "Pi settings must be writable on every home";
pkgs.runCommand "pi-settings-activation" { nativeBuildInputs = [ pkgs.jq ]; } ''
  export HOME="$TMPDIR/home"
  export PI_CODING_AGENT_DIR="$HOME/.pi/agent"
  settings="$PI_CODING_AGENT_DIR/settings.json"
  merge_native() { ${activationFor "piCodingAgentMutableSettings"} }
  migrate_sonarqube() { ${activationFor "piSonarqubePackageMigration"} }
  activate() { merge_native; migrate_sonarqube; }
  errorEcho() { printf '%s\n' "$*" >&2; }

  DRY_RUN=1 activate
  test ! -e "$settings"
  activate
  test ! -L "$settings"
  test "$(stat -c %a "$settings")" = 600
  jq -S . ${declared} > declared
  jq -S . "$settings" | cmp - declared

  cat > "$settings" <<'JSON'
  {
    "theme":"personal", "defaultModel":"personal", "defaultTools":["read"],
    "enabledModels":["example-*"], "compaction":{"keepRecentTokens":100,"enabled":false},
    "packages":[
      "npm:personal-extension@2",
      "npm:pi-web-access@old",
      {"source":"npm:@termdraw/pi@old","extensions":[]},
      "git:git@github.com:example/example-plugin.git@old",
      "file://localhost${pi.configDir}/local/../local/addon",
      "~/src/personal-extension",
      "npm:pi-web-access",
      {"source":"/nix/store/00000000000000000000000000000002-sonarqube-agent-plugins-7768a052a3cd3491176a09221ea1f4f609b25696","skills":[]},
      "/nix/store/00000000000000000000000000000000-sonarqube-agent-plugins-7768a052a3cd3491176a09221ea1f4f609b25696",
      "file://localhost${pi.configDir}/hm-packages/sonarqube",
      "/nix/store/00000000000000000000000000000001-sonarqube-agent-plugins-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    ]
  }
  JSON
  cp "$settings" before
  DRY_RUN=1 activate
  cmp before "$settings"
  activate
  jq -e --arg git ${lib.escapeShellArg gitPackage} --arg local ${lib.escapeShellArg localPackage} --slurpfile declared ${declared} '
    .theme == "personal" and .enabledModels == ["example-*"] and
    .defaultModel == $declared[0].defaultModel and .defaultTools == ["+codemode"] and
    .compaction == ($declared[0].compaction + {enabled:false}) and
    .packages == (["npm:personal-extension@2", "npm:pi-web-access", "npm:@termdraw/pi", $git, $local,
      "~/src/personal-extension", "./hm-packages/sonarqube",
      "/nix/store/00000000000000000000000000000001-sonarqube-agent-plugins-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"]
      + ($declared[0].packages - ["npm:pi-web-access", "npm:@termdraw/pi", $git, $local, "./hm-packages/sonarqube"]))
  ' "$settings"
  cp "$settings" after
  activate
  cmp after "$settings"

  # A local install is non-networked and exercises edits by Pi itself.
  mkdir -p "$HOME/local-package"
  printf '%s\n' '{"name":"local-package","version":"1.0.0","pi":{}}' > "$HOME/local-package/package.json"
  pi() { ${lib.getExe pi.package} "$@"; }
  pi install "$HOME/local-package"
  activate
  jq -e '.packages | index("../../local-package") != null' "$settings"
  pi remove "$HOME/local-package"
  activate
  cmp after "$settings"

  # Refuse unknown Git identities without changing an existing file.
  jq '.packages += ["git:odd-malformed-url"]' after > "$settings"
  cp "$settings" unsupported
  if merge_native; then echo 'Unexpected merge of unsupported Git source' >&2; exit 1; fi
  cmp unsupported "$settings"
  touch "$out"
''
