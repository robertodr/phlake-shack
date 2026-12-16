# Oleafly

This directory packages [Oleafly v0.4.15](https://github.com/Oleafly/Oleafly/releases/tag/v0.4.15)
from source, based on the recipe from
[Nixpkgs PR #596607](https://github.com/NixOS/nixpkgs/pull/596607).
Neither of this flake's locked Nixpkgs inputs provides `oleafly`. The flake's
`.#oleafly` and Kellanved's `pkgs.oleafly` both use the local `default.nix`
with the locked stable package set, not the PR's package set or the unstable
input. The package is exposed on x86-64 Linux only.

At the current lock, Oleafly uses Typst **0.15.1**, Tinymist **0.15.12**, and
TexLab **5.26.0**. Typst and Tinymist must match on the `0.15` minor line.
The packaged catalog offers no vendor toolchain downloads.

## Usage

```sh
nix build .#oleafly
nix run .#oleafly -- --version
nix build .#checks.x86_64-linux.oleafly
nix build .#oleafly.tests.toolchain .#oleafly.tests.templates
```

Use `path:.#…` when testing newly added files that Git does not yet track.

## Cachix

Kellanved's shared NixOS profile already configures `robertodr.cachix.org`
and its signing key. Before a switch, check whether the cache has the exact
output Kellanved will install:

```sh
out=$(nix eval --raw --no-update-lock-file .#nixosConfigurations.kellanved.pkgs.oleafly.outPath)
nix path-info --store https://robertodr.cachix.org "$out"
```

Cache hits depend on the store path, not the Oleafly version string. To publish
an authorized build, use a read/write token for the `robertodr` cache. Run this
from the repository root in Bash with shell tracing off. It pushes only the
Oleafly output and its runtime closure, not an entire host generation:

```bash
(
  set -e
  out=$(nix build --no-link --print-out-paths --no-update-lock-file .#oleafly)
  read -rs -p 'Cachix write token: ' token
  printf '\n'
  test -n "$token"
  CACHIX_AUTH_TOKEN="$token" cachix push robertodr "$out"
  nix path-info --store https://robertodr.cachix.org "$out"
)
```

The hidden prompt keeps the token out of shell history. Cache readers do not
need a token, `cachix use`, or changes to daemon settings on Kellanved.

## Packaging

- Rust/Tauri and TypeScript/Vite build from pinned sources. Some npm dependencies
  ship precompiled WASM; see [wasm-sources.md](wasm-sources.md) for provenance and
  limits. No upstream desktop binary or AppImage is used.
- Dictation builds the vendored whisper.cpp from source and uses Nixpkgs ALSA
  for microphone capture. Upstream's x86 CPU checks still apply; speech models
  are downloaded separately on demand.
- Nix supplies the compilers, Biber, and language servers. The wrapper uses
  fixed TexLab and Tinymist paths; the Typst catalog describes only compatible
  packaged tools and offers no vendor downloads. See [UPSTREAM.md](UPSTREAM.md).
- Update through Nix. In-app vendor updates are disabled. Quick Capture and the
  background helper use the wrapped desktop launcher, preferring a matching
  profile path over a direct store path.
- Task execution uses packaged Bubblewrap and a restricted, read-only runtime
  closure. This is not a sandbox for ordinary desktop document compilation.
- Both application binaries link to Nixpkgs SQLite. ACP explicitly enables
  foreign-key enforcement, and copied templates are writable without loosening
  group or world permissions.

## Validation and testing

Run the package checks above against this flake's lock. They cover installed
binaries and resources, offline Typst builds and pin handling, the packaged LSP
servers, writable template copies, and launchers. The v0.4.14 PR build also
ran an isolated Xvfb/D-Bus smoke test for IPC. These checks do not cover real
sign-in, native tray behavior, or notification clicks.

To exercise a local build, quit any existing Oleafly instance and use a separate
library. `OLEAFLY_DATA_DIR` relocates settings as well as projects:

```sh
OLEAFLY_DATA_DIR="$(mktemp -d)" nix run .#oleafly
```

Do not rewrite existing project pins just because the package changes. Verify
pin rejection with a disposable project and an unavailable version such as
`999.0.0`, checking for a new build result rather than an old cached PDF.

## Updating the recipe

Review `default.nix` and its build helpers together, then rerun the checks
against the flake's lock. When the stable pin provides `oleafly`, compare its
behavior with the local build (including templates, toolchain pins, and Nix-only
updates) before replacing the local recipe and overlay entry.
