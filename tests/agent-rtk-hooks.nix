{
  kellanved,
  dancer,
  crokus,
}:
let
  inherit (kellanved) pkgs;
  inherit (pkgs) lib;
  home = host: host.config.home-manager.users.roberto;
  enabled = home kellanved;
  dancerEnabled = home dancer;
  crokusEnabled = crokus.config;
  disabled = home (
    kellanved.extendModules {
      modules = [
        {
          home-manager.users.roberto.profiles.agent-clis.rtkHooks.enable = lib.mkForce false;
        }
      ];
    }
  );
  files =
    cfg:
    lib.mapAttrs' (_: f: lib.nameValuePair f.target f) (lib.filterAttrs (_: f: f.enable) cfg.home.file);
  plugin = ".gemini/config/plugins/rtk";
  claudePlugin = ".claude/skills/hm-rtk";
  codexHook = ".codex/hooks.json";
  agyTargets = [
    "${plugin}/plugin.json"
    "${plugin}/hooks.json"
    "${plugin}/rules/AGENTS.md"
  ];
  targets = [ codexHook ] ++ agyTargets;
  agents = pkgs.llm-agents;
  claudeActivation =
    cfg: name:
    let
      data = cfg.home.activation.${name}.data;
      assignment = "display_path=${lib.escapeShellArg "${cfg.programs.claude-code.configDir}/settings.json"}";
    in
    assert lib.hasInfix assignment data;
    lib.replaceStrings [ assignment ] [ ''display_path="$HOME/.claude/settings.json"'' ] data;
in
assert lib.all (cfg: cfg.profiles.agent-clis.rtkHooks.enable) [
  enabled
  dancerEnabled
  crokusEnabled
];
assert lib.all (p: !(files disabled ? ${p})) targets;
assert lib.all (p: !(files enabled).${p}.force) targets;
assert lib.all (p: files dancerEnabled ? ${p}) targets;
assert lib.all (p: !(files crokusEnabled ? ${p})) agyTargets;
assert files crokusEnabled ? ${codexHook} && !(files crokusEnabled).${codexHook}.force;
assert !(dancerEnabled.home.activation ? claudeCodeRtkMigration);
assert !(disabled.home.activation ? claudeCodeRtkMigration);
assert lib.all (cfg: !(files cfg ? ${claudePlugin})) [
  dancerEnabled
  disabled
];
assert lib.all
  (
    cfg:
    files cfg ? ${claudePlugin}
    && !(files cfg).${claudePlugin}.force
    && !(cfg.programs.claude-code.settings ? hooks)
    && lib.elem "claudeCodeSettings" cfg.home.activation.claudeCodeRtkMigration.after
  )
  [
    enabled
    crokusEnabled
  ];
pkgs.runCommand "agent-rtk-hooks" { nativeBuildInputs = [ pkgs.jq ]; } ''
  export HOME="$TMPDIR/home"
  ${lib.concatMapStringsSep "\n" (p: ''
    mkdir -p "$HOME/${dirOf p}"
    ln -s ${(files enabled).${p}.source} "$HOME/${p}"
  '') targets}
  rtk=${lib.getExe agents.rtk}
  # Activation must work before RTK is visible through the user's profile.
  (
    export PATH=${lib.makeBinPath [ pkgs.gnugrep ]}
    unset PI_CODING_AGENT_DIR
    run() { "$@"; }
    ${enabled.home.activation.installPiRtk.data} 2>pi-rtk-stderr
    test -s "$HOME/.pi/agent/extensions/rtk.ts"
    if grep -F 'is not on your PATH' pi-rtk-stderr; then exit 1; fi
  )
  jq -e --arg cmd "$rtk hook codex" '. == {hooks:{PreToolUse:[{matcher:"Bash", hooks:[{type:"command",command:$cmd}]}]}}' "$HOME/.codex/hooks.json"
  jq -e --arg cmd "$rtk hook antigravity" '. == {"rtk-rewrite":{enabled:true,PreToolUse:[{matcher:"run_command",hooks:[{type:"command",command:$cmd,timeout:10}]}]}}' "$HOME/${plugin}/hooks.json"
  mkdir -p "$HOME/${dirOf plugin}/neighbor"
  echo '{"name":"neighbor","description":"test","version":"1.0.0"}' > "$HOME/${dirOf plugin}/neighbor/plugin.json"
  ${lib.getExe agents.antigravity-cli} plugin list --json | jq -e '
    any(.[]; .name == "neighbor" and .enabled) and
    any(.[]; .name == "rtk" and .enabled and .rules == ["AGENTS.md"] and .hooks == ["rtk-rewrite"])'

  # Exercise the real Linux activation against fixtures, including a previous
  # managed rule and an overlapping rule that already belongs to the user.
  settings="$HOME/.gemini/antigravity-cli/settings.json"
  mkdir -p "$(dirname "$settings")"
  activate_agy() { ${
    lib.replaceStrings [ enabled.xdg.stateHome ] [ "$HOME/state" ]
      enabled.home.activation.agySandboxRuntime.data
  } }
  state="$HOME/state/agy-sandbox/managed-rules.json"
  mkdir -p "$(dirname "$state")"
  old='read_file(/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-old)'
  inherited='read_file(${agents.rtk})'
  jq -n --arg old "$old" '[$old]' > "$state"
  jq -n --arg old "$old" --arg inherited "$inherited" '{theme:"test",permissions:{deny:["other"],ask:["prompt"],allow:[$old,$inherited,"local"]}}' > "$settings"
  cp "$settings" before-agy
  cp "$state" before-agy-state
  # Capture the actual merger and rule template while simulating dry activation.
  run() { agy_merger=("$1" "$2"); wanted="$3"; }
  activate_agy
  cmp before-agy "$settings"
  cmp before-agy-state "$state"
  jq -e --arg inherited "$inherited" --arg agy 'read_file(${agents.antigravity-cli})' '
    index($inherited) != null and index($agy) != null and length == (unique | length) and
    all(.[]; test("^read_file\\(/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._?=-]+\\)$"))' "$wanted"
  run() { "$@"; }
  activate_agy
  jq -S --arg inherited "$inherited" --slurpfile wanted "$wanted" '
    .permissions.allow = ([$inherited,"local"] + ($wanted[0] | map(select(. != $inherited))))' before-agy > expected-agy
  jq -S . "$settings" | cmp - expected-agy
  jq --arg inherited "$inherited" 'map(select(. != $inherited))' "$wanted" > expected-agy-state
  cmp expected-agy-state "$state"
  cp "$settings" after-agy
  activate_agy
  cmp after-agy "$settings"
  cmp expected-agy-state "$state"

  # Simulate rollback to the old rule, then upgrade again. Only rules in the
  # ownership ledger can be removed, even if a personal rule matches a runtime.
  "''${agy_merger[@]}" before-agy-state "$settings" "$state"
  jq -S --arg inherited "$inherited" --arg old "$old" '.permissions.allow = [$inherited,"local",$old]' before-agy > expected-rollback
  jq -S . "$settings" | cmp - expected-rollback
  cmp before-agy-state "$state"
  activate_agy
  cmp after-agy "$settings"
  cmp expected-agy-state "$state"

  # Refuse broad grants without changing settings or ownership.
  printf '["read_file(/nix/store)"]\n' > invalid-agy-rules
  if "''${agy_merger[@]}" invalid-agy-rules "$settings" "$state"; then
    echo 'Unexpected acceptance of a store-wide grant' >&2
    exit 1
  fi
  cmp after-agy "$settings"
  cmp expected-agy-state "$state"

  settings="$HOME/.claude/settings.json"
  status_command=${lib.escapeShellArg (lib.getExe agents.ccstatusline)}
  activate_native() { ${claudeActivation enabled "claudeCodeSettings"} }
  activate_rtk_migration() { ${claudeActivation enabled "claudeCodeRtkMigration"} }
  activate_off() { ${claudeActivation disabled "claudeCodeSettings"} }
  activate() { activate_native; activate_rtk_migration; }
  errorEcho() { printf '%s\n' "$*" >&2; }

  DRY_RUN=1 activate
  test ! -e "$settings"
  activate
  test -f "$settings" && test ! -L "$settings"
  test "$(stat -c %a "$settings")" = 600
  jq -e --arg status "$status_command" '.env.CLAUDE_CODE_EXPERIMENTAL_CODE_MODE == "1" and
    has("hooks") == false and .statusLine == {
    type:"command",command:$status,padding:0,refreshInterval:10
  }' "$settings"

  mkdir -p "$HOME/${dirOf claudePlugin}"
  ln -s ${(files enabled).${claudePlugin}.source} "$HOME/${claudePlugin}"
  CLAUDE_CONFIG_DIR="$HOME/.claude" ${lib.getExe enabled.programs.claude-code.finalPackage} plugin list --json | jq -e '
    [.[] | select(.id == "hm-rtk@skills-dir")] | length == 1 and .[0].enabled and ((.[0].errors // []) | length == 0)'
  jq -e --arg cmd "$rtk hook claude" '. == {hooks:{PreToolUse:[{matcher:"Bash",hooks:[{type:"command",command:$cmd}]}]}}' \
    "$HOME/${claudePlugin}/hooks/hooks.json"
  printf '%s\n' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"ls"}}' | \
    "$rtk" hook claude | jq -e '.hookSpecificOutput.updatedInput.command == "rtk ls"'

  cat > "$settings" <<'JSON'
  {"theme":"dark","model":"local-model","enabledPlugins":{"example@local":true},
   "permissions":{"allow":["Read"],"deny":["Bash(example)"]},
   "statusLine":{"command":"local-status-line","padding":2,"hideVimMode":true},
   "env":{"OTHER":"keep","CLAUDE_CODE_EXPERIMENTAL_CODE_MODE":"0"},"hooks":{"Stop":[],"PreToolUse":[
    {"matcher":"Bash","hooks":[{"type":"command","command":"~/.claude/hooks/rtk-rewrite.sh"},{"type":"command","command":"echo rtk hook claude"}]},
    {"matcher":"Read","hooks":[{"type":"prompt","prompt":"check"}]},
    {"matcher":"Bash","hooks":[{"type":"command","command":"rtk hook claude"},{"type":"command","command":"${lib.getExe agents.rtk} hook claude"},{"type":"command","command":"/old/bin/rtk hook claude"}]}
  ]}}
  JSON
  cp "$settings" before
  DRY_RUN=1 activate
  cmp before "$settings"
  activate_off
  jq -S 'del(.statusLine, ."$schema")' "$settings" > off
  jq -S 'del(.statusLine) | .env.CLAUDE_CODE_EXPERIMENTAL_CODE_MODE = "1"' before | cmp - off
  jq -e --arg status "$status_command" '.statusLine == {
    type:"command",command:$status,padding:0,refreshInterval:10,hideVimMode:true
  }' "$settings"
  for pass in 1 2; do
    activate
    jq -e '.env == {OTHER:"keep",CLAUDE_CODE_EXPERIMENTAL_CODE_MODE:"1"} and
      .hooks == {Stop:[],PreToolUse:[
        {matcher:"Bash",hooks:[{type:"command",command:"echo rtk hook claude"}]},
        {matcher:"Read",hooks:[{type:"prompt",prompt:"check"}]}
      ]}' "$settings"
    jq -S 'del(.statusLine, ."$schema", .env, .hooks)' "$settings" > unrelated
    jq -S 'del(.statusLine, .env, .hooks)' before | cmp - unrelated
    if [ "$pass" = 1 ]; then cp "$settings" first; else cmp first "$settings"; fi
  done
  # Turning off the local merger does not undo changes to writable settings.
  activate_off
  cmp first "$settings"

  # Both mergers must keep writing to the same file if settings is a symlink.
  mv "$settings" "$HOME/real-settings.json"
  ln -s ../real-settings.json "$settings"
  jq '.env.CLAUDE_CODE_EXPERIMENTAL_CODE_MODE = "0" | .statusLine.command = "local-edit"' first > "$settings"
  activate
  test -L "$settings"
  jq -e --arg status "$status_command" '.statusLine.command == $status and
    .env == {OTHER:"keep",CLAUDE_CODE_EXPERIMENTAL_CODE_MODE:"1"}' "$settings"

  printf '{"truncated": ' > "$settings"
  cp "$settings" malformed
  if activate_native; then echo 'Unexpected merge of malformed Claude settings' >&2; exit 1; fi
  cmp malformed "$settings"
  # ccstatusline migrates old schemas in place; the real managed file is read-only.
  mkdir -p "$HOME/.config/ccstatusline"
  ln -s ${
    enabled.xdg.configFile."ccstatusline/settings.json".source
  } "$HOME/.config/ccstatusline/settings.json"
  echo '{"model":{"display_name":"renderer-test"}}' | ${lib.getExe agents.ccstatusline} > rendered
  grep -q 'renderer-test' rendered
  ! grep -qi 'invalid config' rendered || exit 1
  touch "$out"
''
