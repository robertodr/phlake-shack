{
  config,
  lib,
  pkgs,
  ...
}:
let
  agy = pkgs.llm-agents.antigravity-cli;
  tools = [
    pkgs.bashInteractive
    pkgs.git
    pkgs.llm-agents.rtk
  ];
  # Derive the small ELF runtime set, not the entire Git closure or /nix/store.
  # Include both the RPATH target and its resolved output (notably libgcc).
  rules = pkgs.runCommand "agy-sandbox-runtime-rules.json" { } ''
    set -euo pipefail
    export LC_ALL=C
    # llm-agents can ship bin/agy as a shell wrapper around this ELF.
    # Keep using the public launcher at runtime; inspect only its payload here.
    agy_elf=${lib.getExe agy}
    if [[ -x ${agy}/bin/.agy-wrapped ]]; then
      agy_elf=${agy}/bin/.agy-wrapped
    fi
    for bin in "$agy_elf" ${pkgs.bashInteractive}/bin/bash ${lib.getExe pkgs.git} ${lib.getExe pkgs.llm-agents.rtk}; do
      echo "$bin"
      if ! ${pkgs.glibc.bin}/bin/ldd "$bin" | awk '
        /=> not found/ { print > "/dev/stderr"; exit 1 }
        { for (i=1; i<=NF; i++) if ($i ~ /^\//) print $i }
      '; then
        echo "Failed to resolve runtime libraries for $bin" >&2
        exit 1
      fi
    done | while read -r file; do
      echo "$file"
      realpath -e "$file"
    done | cut -d/ -f1-4 | sort -u | ${lib.getExe pkgs.jq} -Rn '[inputs | "read_file(" + . + ")"]' > "$out"
  '';
in
{
  config = lib.mkIf (pkgs.stdenv.hostPlatform.isLinux && config.programs.antigravity-cli.enable) {
    programs.antigravity-cli.package = pkgs.writeShellScriptBin "agy" ''
      export PATH=${lib.makeBinPath tools}:"$PATH"
      exec ${lib.getExe agy} "$@"
    '';
    home.activation.agySandboxRuntime = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      run ${lib.getExe pkgs.python3} ${./merge-agy-runtime.py} ${rules} \
        "$HOME/.gemini/antigravity-cli/settings.json" \
        ${lib.escapeShellArg "${config.xdg.stateHome}/agy-sandbox/managed-rules.json"}
    '';
  };
}
