{
  lib,
  stdenvNoCC,
  fetchurl,
  runCommand,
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

  # Blood builds for macOS 15.0 and its std-store is compiled for it.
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

  # BLOOD_DIRECT_LD=0 links through clang, so that the nixpkgs wrapper adds its flags.
  # BLOOD_TOOLCHAIN=local keeps a `toolchain:` pin in a workspace from downloading a compiler.
  wrapperFlags = toString (
    lib.mapAttrsToList (name: value: "--set ${name} ${value}") darwinEnv
    ++ [
      "--set-default BLOOD_CC ${lib.getExe clang}"
      "--set-default BLOOD_DIRECT_LD 0"
      "--set-default BLOOD_TOOLCHAIN local"
      "--set-default BLOOD_CALLS off"
      "--set-default NIX_CC_WRAPPER_SUPPRESS_TARGET_WARNING 1"
      "--prefix PATH : ${
        lib.makeBinPath (
          [
            clang
            clang.bintools
          ]
          ++ lib.optional isDarwin llvmPackages.lld
        )
      }"
    ]
  );

  wrap =
    compiler:
    runCommand "${compiler.name}-wrapped" { nativeBuildInputs = [ makeBinaryWrapper ]; } ''
      makeWrapper ${compiler}/bin/blood $out/bin/blood ${wrapperFlags}
    '';

  # The official release build. It only compiles the compiler, and compiles std
  # from source for that (BLOOD_STD_STORE=0), so its own std-store is left out.
  seed = stdenvNoCC.mkDerivation {
    pname = "blood-seed";
    inherit (release) version;
    src = fetchurl {
      url = "https://github.com/anomalyco/blood/releases/download/v${release.version}/blood-${release.version}-${archives.${system}}.tar.gz";
      hash = release.hashes.${system};
    };
    sourceRoot = ".";
    nativeBuildInputs = lib.optional isLinux patchelf;
    installPhase = ''
      install -Dm755 blood $out/bin/blood
    ''
    + lib.optionalString isLinux ''
      patchelf --set-interpreter ${clang.bintools.dynamicLinker} $out/bin/blood
    '';
    dontFixup = true;
  };

  # Blood's bootstrap: the compiler and the packages in tools/bootstrap-members.txt,
  # built by `compiler` in a workspace of their own.
  compile =
    stage: compiler:
    stdenvNoCC.mkDerivation {
      pname = "blood-${stage}";
      inherit (release) version;
      src = blood-src;
      nativeBuildInputs = [ (wrap compiler) ];
      env = {
        BLOOD_STD_STORE = "0";
        BLOOD_OBJ_CACHE = "0";
      }
      # The release archive for arm64 Linux is built for generic CPUs too.
      // lib.optionalAttrs (system == "aarch64-linux") { BLOOD_CPU = "generic"; };
      buildPhase = ''
        runHook preBuild
        export HOME=$TMPDIR BLOOD_JOBS=$NIX_BUILD_CORES BLOOD_THREADS=$NIX_BUILD_CORES
        sh tools/stage-bootstrap-ws.sh $TMPDIR/ws .
        cd $TMPDIR/ws
        blood --db $TMPDIR/db load .
        blood --db $TMPDIR/db build blood.drive.main -o blood
        runHook postBuild
      '';
      installPhase = ''
        runHook preInstall
        install -Dm755 blood $out/bin/blood
        runHook postInstall
      '';
      dontFixup = true;
    };

  stage1 = compile "stage1" seed;
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "blood";
  inherit (release) version;

  src = blood-src;

  nativeBuildInputs = [ makeBinaryWrapper ];

  dontConfigure = true;
  dontBuild = true;

  # Blood looks for std-store next to its executable, and seals the standard
  # library to the exact bytes of the compiler that seals it.
  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/blood
    install -Dm755 ${stage1}/bin/blood $out/lib/blood/blood
    cp LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt $out/lib/blood/
    makeWrapper $out/lib/blood/blood $out/bin/blood ${wrapperFlags}
    HOME=$TMPDIR BLOOD_JOBS=$NIX_BUILD_CORES $out/bin/blood build --std-store $out/lib/blood/std-store
    runHook postInstall
  '';
  dontFixup = true;

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];

  passthru = {
    updater = callPackage ./update {
      blood = finalAttrs.finalPackage;
      inherit archives;
    };
    updateScript = [ (lib.getExe finalAttrs.passthru.updater) ];
    # The compiler built by this compiler builds itself again, to the same bytes.
    tests.fixpoint =
      let
        stage2 = compile "stage2" stage1;
        stage3 = compile "stage3" stage2;
      in
      runCommand "blood-fixpoint" { } ''
        cmp ${stage2}/bin/blood ${stage3}/bin/blood
        touch $out
      '';
  };

  meta = {
    description = "Compiler and tools for the Blood programming language";
    homepage = "https://blood-lang.org";
    changelog = "https://github.com/anomalyco/blood/releases/tag/v${release.version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.fromSource ];
    platforms = lib.attrNames archives;
    mainProgram = "blood";
  };
})
