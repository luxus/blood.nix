{
  lib,
  stdenvNoCC,
  fetchurl,
  makeBinaryWrapper,
  versionCheckHook,
  clang,
  lld,
}:

let
  release = lib.importJSON ./hashes.json;
  inherit (stdenvNoCC.hostPlatform) system;
  platforms = {
    aarch64-darwin = "macos-arm64";
    aarch64-linux = "linux-arm64";
    x86_64-linux = "linux-x86_64";
  };
in
stdenvNoCC.mkDerivation {
  pname = "blood";
  inherit (release) version;

  src = fetchurl {
    url = "https://github.com/anomalyco/blood/releases/download/v${release.version}/blood-${release.version}-${platforms.${system}}.tar.gz";
    hash = release.hashes.${system};
  };
  sourceRoot = ".";

  nativeBuildInputs = [ makeBinaryWrapper ];

  installPhase = ''
    runHook preInstall

    # Blood looks for std-store and share next to its executable.
    mkdir -p $out/lib/blood
    cp -R blood blood-dev share std-store *LICENSE* THIRD-PARTY-NOTICES.md $out/lib/blood/

    # DIRECT_LD=0 links through clang, so that nixpkgs' wrapper can add its flags.
    makeWrapper $out/lib/blood/blood $out/bin/blood \
      --set-default BLOOD_CC ${lib.getExe' clang "clang"} \
      --set-default BLOOD_DIRECT_LD 0 \
      --set-default BLOOD_TOOLCHAIN local \
      --set-default BLOOD_CALLS off \
      --suffix PATH : ${lib.makeBinPath [ clang lld ]}

    runHook postInstall
  '';
  dontFixup = true;

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];

  meta = {
    description = "Compiler and tools for the Blood programming language";
    homepage = "https://blood-lang.org";
    changelog = "https://github.com/anomalyco/blood/releases/tag/v${release.version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = lib.attrNames platforms;
    mainProgram = "blood";
  };
}
