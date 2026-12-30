{
  lib,
  buildGoModule,
  fetchFromGitHub,
}:

let
  # Upstream tag v1.4.0.
  rev = "5d6e027cdbc0e725f95c99a07f045e1844b11184";
  versionPackage = "github.com/vanderheijden86/b9s/pkg/version";
in
buildGoModule (finalAttrs: {
  pname = "b9s";
  version = "1.4.0";

  src = fetchFromGitHub {
    owner = "vanderheijden86";
    repo = "b9s";
    inherit rev;
    hash = "sha256-LuNCjFbfi/t56AMf17HoIJ34jWtZprgSB4m2Fmgrfpk=";
  };

  # The release source includes both the Go vendor tree and the web bundle.
  vendorHash = null;
  subPackages = [ "cmd/b9s" ];
  env.CGO_ENABLED = 0;

  ldflags = [
    "-s"
    "-w"
    "-X ${versionPackage}.Version=v${finalAttrs.version}"
    "-X ${versionPackage}.Commit=${rev}"
  ];

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/b9s" --version | grep -Fx 'b9s v${finalAttrs.version} (${builtins.substring 0 8 rev})'
    runHook postInstallCheck
  '';

  meta = {
    description = "Keyboard-driven terminal UI for Beads issues, modelled on k9s";
    homepage = "https://github.com/vanderheijden86/b9s";
    license = lib.licenses.mit;
    mainProgram = "b9s";
    platforms = lib.platforms.linux ++ lib.platforms.darwin;
  };
})
