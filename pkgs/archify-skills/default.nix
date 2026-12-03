{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  installAgentSkills,
}:
let
  skillNames = [
    "archify"
    "archify-pr"
  ];
in
stdenvNoCC.mkDerivation {
  pname = "archify-skills";
  version = "3.3.2";
  src = fetchFromGitHub {
    owner = "tt-a1i";
    repo = "archify";
    rev = "d6b0f71f25a3337ed2fcd09c973cacf67be7baba";
    hash = "sha256-Y2+H64dgIjzBgU/BiCm/OMGwVvnNWkZHAByJ+WZXE4w=";
  };

  nativeBuildInputs = [ installAgentSkills ];
  dontBuild = true;
  dontInstallAgentSkills = true;
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    # Keep the public skills as siblings so archify-pr can find archify.
    ${lib.concatMapStringsSep "\n" (name: "installSkill ${lib.escapeShellArg name}") skillNames}
    runHook postInstall
  '';

  passthru = { inherit skillNames; };
  meta = {
    description = "Archify diagram and pull request walkthrough skills";
    homepage = "https://github.com/tt-a1i/archify";
    license = with lib.licenses; [
      asl20
      mit
    ];
    platforms = lib.platforms.all;
  };
}
