# SonarQube for coding agents

`profiles.agent-clis.sonarqube.enable` installs the pinned [SonarSource plugin](https://github.com/SonarSource/sonarqube-agent-plugins) and the `sonar` CLI from the existing unstable nixpkgs pin. Home Manager registers the same bundle in each enabled client:

| Host | Clients | Read-only MCP |
| --- | --- | --- |
| Kellanved | Claude Code, Codex, Pi, Antigravity CLI | On |
| Dancer | Codex, Pi, Antigravity CLI | Off |
| Crokus | Claude Code, Codex, Pi | On |

Activate your usual host configuration and restart the clients (or run `/reload` in Pi). If the new files are not tracked yet, use a `path:` flake reference, e.g. `sudo nixos-rebuild switch --flake "path:$PWD#kellanved"`.

## Connect your account

In a terminal, run `sonar auth login -o <org-key>` for SonarQube Cloud EU, or `sonar auth login -s <server-url>` for a self-hosted server. For Cloud US or AU, also pass `-s https://sonarqube.us` or `-s https://sonarqube.au`. Use `sonar auth status` to verify the connection. The CLI stores credentials outside Nix in the OS keychain. Then ask the agent to check your SonarQube quality gate, or invoke `/skill:sonar-quality-gate` in Pi.

Read-only SonarQube MCP is on by default; Dancer opts out with `profiles.agent-clis.sonarqube.mcp.enable = false`. This keeps the plugin and CLI, disables the entry in Codex, and omits it from the other managed client configs. Where MCP is enabled, check `sonar system status` for local runtime requirements.

No SonarQube secret-scanning or Vortex hooks are configured automatically. The upstream Claude plugin includes a SessionStart status check.

Do not run the plugin installers, `sonar update`, or the guided `sonar integrate` setup against this Home Manager configuration: those commands can conflict with managed plugin, hook or MCP files. Update the plugin pin or nixpkgs instead. If migrating from a manual installation, remove the duplicate SonarQube plugin from the relevant client before switching, and inspect the existing `sonar` marketplace and cache in Codex. Home Manager merges into the writable Codex config: unrelated plugins are preserved, but declared values win. On activation the managed `sonar` marketplace is set to its managed source and the plugin is re-enabled if locally disabled. Inspect or back up any conflicting marketplace before switching.

## Verify locally

```sh
nix build path:.#checks.x86_64-linux.agent-clis --no-link
```

The check evaluates all three hosts and tests plugin discovery on Linux with temporary homes. It does not authenticate with SonarQube, start its MCP server, or scan any repository.
