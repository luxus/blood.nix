{
  lib,
  stdenvNoCC,
  makeBinaryWrapper,
  blood,
  curl,
  git,
  nix,
  archives,
}:

stdenvNoCC.mkDerivation {
  pname = "blood-update";
  inherit (blood) version;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.fileFilter (file: file.hasExt "blood") ./.;
  };

  nativeBuildInputs = [
    blood
    makeBinaryWrapper
  ];

  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR
    blood --db $TMPDIR/db test
    blood --db $TMPDIR/db build -o blood-update
    runHook postBuild
  '';

  # Run from the root of the repository.
  installPhase = ''
    runHook preInstall
    install -Dm755 blood-update $out/libexec/blood-update
    makeWrapper $out/libexec/blood-update $out/bin/blood-update \
      --suffix PATH : ${
        lib.makeBinPath [
          curl
          git
          nix
        ]
      } \
      --add-flags "packages/blood/hashes.json README.md ${
        toString (lib.mapAttrsToList (system: archive: "${system}=${archive}") archives)
      }"
    runHook postInstall
  '';

  meta.mainProgram = "blood-update";
}
