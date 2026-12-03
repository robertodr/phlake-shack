# Oleafly

This directory mirrors the source-built Oleafly v0.4.14 derivation from
[Nixpkgs PR #596607](https://github.com/NixOS/nixpkgs/pull/596607), commit
[`0f57cf67f36a`](https://github.com/robertodr/nixpkgs/commit/0f57cf67f36a1ff8c3feeafe9a9daead85a3d7d8).
The PR's `package.nix` is named `default.nix` here for `callPackage`; its contents
and build helpers are unchanged. The local flake still uses its pinned stable
Nixpkgs, not the PR's package set. In particular, this keeps Typst 0.14.2,
Tinymist 0.14.18, and TexLab 5.25.1.

The package is exposed on x86-64 Linux only, matching the PR's support scope.
Kellanved's Home Manager configuration installs it as `pkgs.oleafly`.

## Usage

```sh
nix build .#oleafly
nix run .#oleafly -- --version
nix build .#checks.x86_64-linux.oleafly
nix build .#oleafly.tests.toolchain .#oleafly.tests.templates
```

Use `path:.#…` when testing newly added files that Git does not yet track.

## Packaging

- Rust/Tauri and TypeScript/Vite build from pinned sources. Some npm dependencies
  ship precompiled WASM; see [wasm-sources.md](wasm-sources.md) for provenance and
  limits. No upstream desktop binary or AppImage is used.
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

The PR build on Nixpkgs master passed the three package checks and an isolated
Xvfb/D-Bus smoke test for IPC and generated launcher entries. Those results are
separate from the local pinned build and do not cover real sign-in, native tray
behavior, or notification clicks.

To exercise a local build, quit any existing Oleafly instance and use a separate
library. `OLEAFLY_DATA_DIR` relocates settings as well as projects:

```sh
OLEAFLY_DATA_DIR="$(mktemp -d)" nix run .#oleafly
```

Do not rewrite existing project pins just because the package changes. Verify
pin rejection with a disposable project and an unavailable version such as
`999.0.0`, checking for a new build result rather than an old cached PDF.

## Keeping the mirror current

Until the package is available in the flake's Nixpkgs pin, refresh `default.nix`
and its build helpers together from a reviewed PR commit, then rebuild against
the local pin. Once the pin includes Oleafly, replace the local recipe and overlay
entry with the packaged attribute rather than maintaining two versions.
