# Diverse double-compiling (David A. Wheeler): the release's official arm64 Linux binary, run with
# QEMU user mode, emits this compiler as x86_64 Linux LLVM IR; clang links that IR; the result
# compiles the compiler again. Its output must equal stage2, which stage1, built by the x86_64
# seed, builds. x86_64 Linux only.
# The seed may be the release before; either way both binaries come from one seed chain, so a
# pass shows that they agree, not that their lineage is clean.
{
  lib,
  stdenvNoCC,
  fetchurl,
  patchelf,
  qemu-user,
  runCommand,
  blood,
  # nixpkgs for aarch64-linux; only its glibc is used, from the binary cache.
  aarch64,
}:

let
  release = lib.importJSON ../hashes.json;
  inherit (blood.bootstrap) compile stage1 clang;

  seed = stdenvNoCC.mkDerivation {
    pname = "blood-seed-arm64";
    inherit (release) version;
    src = fetchurl {
      url = "https://github.com/anomalyco/blood/releases/download/v${release.version}/blood-${release.version}-linux-arm64.tar.gz";
      hash = release.hashes.aarch64-linux;
    };
    sourceRoot = ".";
    nativeBuildInputs = [ patchelf ];
    installPhase = ''
      install -Dm755 blood $out/bin/blood
      patchelf --set-interpreter ${aarch64.glibc}/lib/ld-linux-aarch64.so.1 $out/bin/blood
    '';
    dontFixup = true;
  };

  # About 12 times slower than natively: 51 minutes with two jobs on a Xeon E5-1650 v3.
  ir = stdenvNoCC.mkDerivation {
    pname = "blood-ir-x86_64-unknown-linux-gnu-by-linux-arm64";
    inherit (blood) version src;
    nativeBuildInputs = [
      clang
      clang.bintools
    ];
    env = {
      BLOOD_STD_STORE = "0";
      BLOOD_OBJ_CACHE = "0";
      BLOOD_DIRECT_LD = "0";
      BLOOD_JOBS = "2";
      BLOOD_THREADS = "2";
      BLOOD_CALLS = "off";
    };
    buildPhase = ''
      export HOME=$TMPDIR
      sh tools/stage-bootstrap-ws.sh $TMPDIR/ws .
      cd $TMPDIR/ws
      ${qemu-user}/bin/qemu-aarch64 ${seed}/bin/blood --db $TMPDIR/db build blood.drive.main --target x86_64-unknown-linux-gnu --emit ir -o $out
    '';
    dontInstall = true;
    dontFixup = true;
  };

  # bootstrap.sh, which emit-ir writes, compiles the IR with clang alone.
  stage1FromIR = stdenvNoCC.mkDerivation {
    pname = "blood-stage1-ir-linux-arm64";
    inherit (blood) version;
    src = ir;
    nativeBuildInputs = [
      clang
      clang.bintools
    ];
    buildPhase = ''
      export HOME=$TMPDIR
      JOBS=$NIX_BUILD_CORES CC=clang sh ./bootstrap.sh
      strip --strip-all blood0
    '';
    installPhase = "install -Dm755 blood0 $out/bin/blood";
    dontFixup = true;
  };

  stage2 = compile "stage2" stage1;
  stage2FromIR = compile "stage2" stage1FromIR;
in
runCommand "blood-ddc" { } ''
  cmp ${stage2}/bin/blood ${stage2FromIR}/bin/blood
  touch $out
''
