{
  lib,
  stdenvNoCC,
  fetchurl,
  fetchFromGitHub,
  runCommand,
  makeBinaryWrapper,
  patchelf,
  versionCheckHook,
  llvmPackages,
  apple-sdk_15,
  callPackage,
  # A checkout of Blood's default branch to build instead of the release.
  unstable ? null,
}:

let
  release = lib.importJSON ./hashes.json;
  inherit (stdenvNoCC.hostPlatform) system isLinux isDarwin;
  archives = {
    aarch64-darwin = "macos-arm64";
    aarch64-linux = "linux-arm64";
    x86_64-linux = "linux-x86_64";
  };

  # The source, its version, and the release whose binary compiles it.
  channel =
    if unstable == null then
      {
        src = fetchFromGitHub {
          owner = "anomalyco";
          repo = "blood";
          inherit (release) rev;
          hash = release.source;
        };
        inherit (release) version seed;
      }
    else
      let
        pin = lib.importJSON "${unstable}/.github/release/seed.json";
        seedVersion = lib.removePrefix "v" pin.tag;
        date = unstable.lastModifiedDate;
        systems = lib.mapAttrs' (system: archive: lib.nameValuePair archive system) archives;
      in
      {
        src = unstable;
        version = "${seedVersion}-unstable-${builtins.substring 0 4 date}-${builtins.substring 4 2 date}-${builtins.substring 6 2 date}";
        seed = {
          version = seedVersion;
          # seed.json lists no arm64 Linux archive; hashes.json has it for its release and that
          # release's seed.
          hashes =
            lib.optionalAttrs (seedVersion == release.seed.version) release.seed.hashes
            // lib.optionalAttrs (seedVersion == release.version) release.hashes
            // lib.mapAttrs' (archive: hex: lib.nameValuePair systems.${archive} "sha256:${hex}") pin.sha256;
        };
      };

  # On Linux Blood links with lld when it finds ld.lld; GNU ld rejects the
  # standard library archive of 0.0.19 (anomalyco/blood#59).
  clang =
    if isLinux then
      llvmPackages.clang.override { inherit (llvmPackages) bintools; }
    else
      llvmPackages.clang;

  # Blood builds for macOS 15.0 and its std-store is compiled for it, so these are set, not
  # defaults: another SDK or target does not match std-store.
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

  # Only what Nix needs; Blood's own defaults stay as upstream sets them.
  wrapperFlags = toString (
    lib.mapAttrsToList (name: value: "--set ${name} ${value}") darwinEnv
    ++ [
      "--set-default BLOOD_CC ${lib.getExe clang}"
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

  # Blood seals std-store to the exact bytes of the compiler, so binaries are
  # stripped before sealing. On macOS Blood already links with -x, and leaving
  # the binary alone keeps the linker's ad-hoc signature.
  optionalLinux = lib.optionalString isLinux;

  wrap =
    compiler:
    runCommand "${compiler.name}-wrapped" { nativeBuildInputs = [ makeBinaryWrapper ]; } ''
      makeWrapper ${compiler}/bin/blood $out/bin/blood ${wrapperFlags}
    '';

  # An official release build. It only compiles the compiler, and compiles std
  # from source for that (BLOOD_STD_STORE=0), so its own std-store is left out.
  official =
    pname: version: hash:
    stdenvNoCC.mkDerivation {
      inherit pname version;
      src = fetchurl {
        url = "https://github.com/anomalyco/blood/releases/download/v${version}/blood-${version}-${archives.${system}}.tar.gz";
        inherit hash;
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

  seed =
    official "blood-seed" channel.seed.version
      channel.seed.hashes.${system}
        or (throw "blood: no hash for Blood ${channel.seed.version}'s ${archives.${system}} archive; seed.json has none and hashes.json has ${release.version} and its seed ${release.seed.version}");

  # Blood's bootstrap: the compiler and the packages in tools/bootstrap-members.txt,
  # built by `compiler` in a workspace of their own.
  compile =
    stage: compiler:
    stdenvNoCC.mkDerivation {
      pname = "blood-${stage}";
      inherit (channel) version;
      inherit (channel) src;
      nativeBuildInputs = [ (wrap compiler) ];
      env = {
        BLOOD_STD_STORE = "0";
        BLOOD_OBJ_CACHE = "0";
        BLOOD_DIRECT_LD = "0";
        BLOOD_LTO = "thin";
      }
      # The release archive for arm64 Linux is built for generic CPUs too.
      // lib.optionalAttrs (system == "aarch64-linux") { BLOOD_CPU = "generic"; };
      buildPhase = ''
        runHook preBuild
        export HOME=$TMPDIR BLOOD_JOBS=$NIX_BUILD_CORES BLOOD_THREADS=$NIX_BUILD_CORES
        sh tools/stage-bootstrap-ws.sh $TMPDIR/ws .
        cd $TMPDIR/ws
        blood --db $TMPDIR/db build blood.drive.main -o blood
        ${optionalLinux "${clang.bintools}/bin/strip --strip-all blood"}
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
  inherit (channel) version src;

  nativeBuildInputs = [ makeBinaryWrapper ];

  dontConfigure = true;

  env = {
    BLOOD_STD_STORE = "0";
    BLOOD_DIRECT_LD = "0";
  };

  # As Blood's release workflow: seal std-store with the final compiler, build
  # blood-dev in a workspace of its own, then stage share/ with blood-dev.
  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR BLOOD_JOBS=$NIX_BUILD_CORES BLOOD_THREADS=$NIX_BUILD_CORES
    mkdir -p stage
    install -Dm755 ${stage1}/bin/blood stage/blood
    makeWrapper $PWD/stage/blood $TMPDIR/blood ${wrapperFlags}
    $TMPDIR/blood build --std-store stage/std-store

    mkdir -p $TMPDIR/bdev/pkg $TMPDIR/bdev/apps
    cp -R std $TMPDIR/bdev/std
    cp -R pkg/binfmt pkg/tar $TMPDIR/bdev/pkg/
    cp -R apps/bdev $TMPDIR/bdev/apps/bdev
    echo 'Workspace { members: ["std", "pkg/binfmt", "pkg/tar", "apps/bdev"] }' > $TMPDIR/bdev/workspace.blood
    (cd $TMPDIR/bdev && $TMPDIR/blood --db $TMPDIR/bdev-db build bdev.main -o $OLDPWD/stage/blood-dev)
    ${optionalLinux "${clang.bintools}/bin/strip --strip-all stage/blood-dev"}

    sh tools/stage-compiler-share.sh --stage --root $PWD --version $($TMPDIR/blood --version | cut -d ' ' -f 2) \
      --bdev stage/blood-dev --share-out stage/share --readme-out stage/README.md \
      --epoch $SOURCE_DATE_EPOCH
    runHook postBuild
  '';

  # Blood looks for std-store and share next to its executable.
  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib
    cp -R stage $out/lib/blood
    cp LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt $out/lib/blood/
    for program in blood blood-dev; do
      makeWrapper $out/lib/blood/$program $out/bin/$program ${wrapperFlags}
    done
    runHook postInstall
  '';
  dontFixup = true;

  # Unstable builds may report a version other than the seed release's.
  doInstallCheck = unstable == null;
  nativeInstallCheckInputs = [ versionCheckHook ];

  passthru = {
    # The release build that compiles this one.
    inherit seed;
    # The bootstrap's parts, for tests/ddc.nix and checks run by hand.
    bootstrap = {
      inherit
        compile
        stage1
        clang
        darwinEnv
        ;
    };
    tests.hello = callPackage ./tests/hello.nix { blood = finalAttrs.finalPackage; };
    # The compiler built by this compiler builds itself again, to the same bytes. Not a flake
    # check, because it builds the compiler twice more: run it by hand after a Blood upgrade.
    tests.fixpoint =
      let
        stage2 = compile "stage2" stage1;
        stage3 = compile "stage3" stage2;
      in
      runCommand "blood-fixpoint" { } ''
        cmp ${stage2}/bin/blood ${stage3}/bin/blood
        touch $out
      '';
  }
  // lib.optionalAttrs (unstable == null) {
    # The official build of this release. The update tool locks test fixtures with it.
    release = official "blood-release" release.version release.hashes.${system};
    updater = callPackage ./update {
      blood = finalAttrs.finalPackage;
      inherit archives;
    };
    updateScript = [ (lib.getExe finalAttrs.passthru.updater) ];
  };

  meta = {
    description = "Compiler and tools for the Blood programming language";
    homepage = "https://blood-lang.org";
    changelog =
      if unstable == null then
        "https://github.com/anomalyco/blood/releases/tag/v${release.version}"
      else
        "https://github.com/anomalyco/blood/commits/${unstable.rev}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.fromSource ];
    platforms = lib.attrNames archives;
    mainProgram = "blood";
  };
})
