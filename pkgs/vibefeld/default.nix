{
  lib,
  buildGoModule,
  fetchFromGitHub,
}:

let
  # Upstream tag v0.1.11.
  rev = "8e8d1c66812c94cf1c3a3d8a695e60dfa1314792";
in
buildGoModule (finalAttrs: {
  pname = "vibefeld";
  version = "0.1.11";

  src = fetchFromGitHub {
    owner = "tobiasosborne";
    repo = "vibefeld";
    inherit rev;
    hash = "sha256-YbAP239QSK8o5+LMPPPeUEEjppsUtPDYcLdQrrOSCSw=";
  };

  vendorHash = "sha256-7K17JaXFsjf163g5PXCb5ng2gYdotnZ2IDKk8KFjNj0=";
  subPackages = [ "cmd/af" ];

  ldflags = [
    "-s"
    "-w"
    "-X main.GitCommit=${builtins.substring 0 7 rev}"
  ];

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    test "$("$out/bin/af" --version)" = "af version ${finalAttrs.version}"
    runHook postInstallCheck
  '';

  meta = {
    description = "Agent-first CLI for constructing and reviewing mathematical proofs";
    homepage = "https://github.com/tobiasosborne/vibefeld";
    license = lib.licenses.mit;
    mainProgram = "af";
  };
})
