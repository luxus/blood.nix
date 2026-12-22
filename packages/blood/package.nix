{
  lib,
  stdenvNoCC,
  fetchurl,
  makeBinaryWrapper,
  patchelf,
  versionCheckHook,
  llvmPackages,
  apple-sdk_15,
  blood-src,
  callPackage,
}:

let
  release = lib.importJSON ./hashes.json;
  inherit (stdenvNoCC.hostPlatform) system isLinux isDarwin;
  archives = {
    aarch64-darwin = "macos-arm64";
    aarch64-linux = "linux-arm64";
    x86_64-linux = "linux-x86_64";
  };

  # On Linux Blood links with lld when it finds ld.lld; GNU ld rejects the
  # standard library archive of 0.0.19 (anomalyco/blood#59).
  clang =
    if isLinux then
      llvmPackages.clang.override { inherit (llvmPackages) bintools; }
    else
      llvmPackages.clang;
  path = [
    clang
    clang.bintools
  ]
  ++ lib.optional isDarwin llvmPackages.lld;

  # Blood builds for macOS 15.0 and its std-store was compiled for it.
  # nixpkgs defaults to the macOS 14.4 SDK and a 14.0 deployment target.
  # Outside a Nix build the clang wrapper reads only the suffixed variables;
  # inside one it fails if the plain and suffixed values differ.
  darwinEnv = lib.optionalAttrs isDarwin {
    DEVELOPER_DIR = apple-sdk_15;
    "DEVELOPER_DIR_${clang.suffixSalt}" = apple-sdk_15;
    MACOSX_DEPLOYMENT_TARGET = "15.0";
    "MACOSX_DEPLOYMENT_TARGET_${clang.suffixSalt}" = "15.0";
    SDKROOT = apple-sdk_15.sdkroot;
  };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "blood";
  inherit (release) version;

  src = fetchurl {
    url = "https://github.com/anomalyco/blood/releases/download/v${release.version}/blood-${release.version}-${archives.${system}}.tar.gz";
    hash = release.hashes.${system};
  };
  sourceRoot = ".";

  nativeBuildInputs = [ makeBinaryWrapper ] ++ lib.optional isLinux patchelf;

  installPhase = ''
    runHook preInstall

    # Blood looks for std-store and share next to its executable.
    mkdir -p $out/lib/blood
    cp -R blood blood-dev share *LICENSE* THIRD-PARTY-NOTICES.md $out/lib/blood/

    # BLOOD_DIRECT_LD=0 links through clang, so that the nixpkgs wrapper adds its flags.
    # BLOOD_TOOLCHAIN=local keeps a `toolchain:` pin in a workspace from downloading a compiler.
    makeWrapper $out/lib/blood/blood $out/bin/blood \
      ${toString (lib.mapAttrsToList (name: value: "--set ${name} ${value}") darwinEnv)} \
      --set-default BLOOD_CC ${lib.getExe clang} \
      --set-default BLOOD_DIRECT_LD 0 \
      --set-default BLOOD_TOOLCHAIN local \
      --set-default BLOOD_CALLS off \
      --set-default NIX_CC_WRAPPER_SUPPRESS_TARGET_WARNING 1 \
      --prefix PATH : ${lib.makeBinPath path}
  ''
  + (
    if isLinux then
      ''
        for tool in blood blood-dev; do
          patchelf --set-interpreter ${clang.bintools.dynamicLinker} $out/lib/blood/$tool
        done

        # The shipped std-store is sealed to the unpatched executable, so seal it again.
        cp -R --no-preserve=mode ${blood-src} $TMPDIR/blood-src
        (
          cd $TMPDIR/blood-src
          HOME=$TMPDIR BLOOD_JOBS=$NIX_BUILD_CORES $out/bin/blood build --std-store $out/lib/blood/std-store
        )
      ''
    else
      ''
        cp -R std-store $out/lib/blood/
      ''
  )
  + ''
    runHook postInstall
  '';
  # Patching or stripping the executables would invalidate the std-store seal.
  dontFixup = true;

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];

  passthru.updateScript = callPackage ./update {
    blood = finalAttrs.finalPackage;
    inherit archives;
  };

  meta = {
    description = "Compiler and tools for the Blood programming language";
    homepage = "https://blood-lang.org";
    changelog = "https://github.com/anomalyco/blood/releases/tag/v${release.version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = lib.attrNames archives;
    mainProgram = "blood";
  };
})
