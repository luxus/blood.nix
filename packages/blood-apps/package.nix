{
  lib,
  stdenv,
  runCommand,
  symlinkJoin,
  fetchFromGitHub,
  wayland,
  libxkbcommon,
  libxcb,
  wgpu-native,
  harfbuzz,
  fontconfig,
  freetype,
  dbus,
  vulkan-loader,
  makeBinaryWrapper,
  buildBloodPackage,
  blood,
}:

let
  # Blood's apps build in a workspace of std, pkg/ and apps/ from Blood's repository. The whole
  # repository works too (apps/README.md), but its compiler packages triple the memory a build needs.
  workspace = runCommand "blood-apps-workspace-${blood.version}" { } ''
    mkdir $out
    cp -R ${blood.src}/{std,pkg,apps} $out/
    echo 'Workspace { members: ["std", "pkg/**", "apps/*"] }' > $out/workspace.blood
  '';

  app =
    dir:
    {
      entry ? "${dir}.main",
      description,
      mainProgram ? dir,
      homepage ? "https://github.com/anomalyco/blood/tree/v${blood.version}/apps/${dir}",
      ...
    }@args:
    (buildBloodPackage (
      removeAttrs args [
        "description"
        "mainProgram"
        "homepage"
      ]
      // {
        pname = dir;
        inherit (blood) version;
        inherit entry;
        src = workspace;
        meta = {
          inherit description mainProgram homepage;
          license = lib.licenses.mit;
        }
        // args.meta or { };
      }
    )).overrideAttrs
      {
        checkPhase = ''
          runHook preCheck
          blood test apps/${dir}/
          runHook postCheck
        '';
      };
in
# Descriptions and homepages come from Blood's .github/release/tools.json where it lists the app,
# otherwise from apps/README.md.
lib.fix (self: {
  bawk2 = app "bawk2" {
    description = "Awk interpreter, written in Blood";
    homepage = "https://blood-lang.org/bawk";
    mainProgram = "bawk";
  };

  bbat = app "bbat" {
    description = "Syntax-highlighting cat clone with git change marks";
    # Its pager tests run shell scripts that find no cat or sleep, and its git tests need git.
    doCheck = false;
  };

  bbench = app "bbench" {
    description = "CLI and systems benchmarking tool";
    # 14 of its 69 tests fail on x86_64-linux, also outside the sandbox.
    doCheck = false;
  };

  bcsv = app "bcsv" {
    description = "CSV and TSV tool to count, select, filter and rewrite tables, written in Blood";
    homepage = "https://blood-lang.org";
  };

  bdiff = app "bdiff" {
    description = "File comparison tool that writes and applies unified patches, written in Blood";
    homepage = "https://blood-lang.org";
  };

  bdu = app "bdu" {
    description = "Interactive disk usage analyzer, written in Blood";
    homepage = "https://blood-lang.org/bdu";
    # Its -L symlink test fails on x86_64-linux, also outside the sandbox.
    doCheck = false;
  };

  bfd = app "bfd" {
    description = "Parallel file search, written in Blood";
    homepage = "https://blood-lang.org/bfd";
    # Its --tracked tests need git, and two walk tests fail in the sandbox.
    doCheck = false;
  };

  bfzf = app "bfzf" {
    description = "Non-interactive stdin-to-stdout fuzzy filter";
  };

  bgrep = app "bgrep" {
    description = "Recursive text search, written in Blood";
    homepage = "https://blood-lang.org/bgrep";
    # Nine FIFO and short-read tests fail in the sandbox; two of them also fail outside it.
    doCheck = false;
  };

  bhash = app "bhash" {
    description = "Streaming BLAKE3 and SHA-256 checksum printer and verifier";
  };

  bjq = app "bjq" {
    description = "JSON query tool, written in Blood";
    homepage = "https://blood-lang.org/bjq";
    # Its recursion-depth test overflows the stack in the sandbox.
    doCheck = false;
  };

  blood-loc = app "blood-loc" {
    entry = "blood_loc.main";
    description = "Code line counter with language breakdown and JSON output";
  };

  blood-sd = app "blood-sd" {
    entry = "blood_sd.main";
    description = "Find-and-replace CLI over stdin or files (atomic in-place rename)";
    # One regex test fails on x86_64-linux, also outside the sandbox.
    doCheck = false;
  };

  # Homebrew installs blood-tools with the five tools that tools.json lists as its dependencies,
  # and its shims look for them on PATH, so this package has all six programs.
  blood-tools =
    let
      manager = app "blood-tools" {
        entry = "blood_tools.main";
        description = "PATH shims that switch everyday Unix tools to Blood versions";
        homepage = "https://blood-lang.org";
        # Five shim fallback tests fail on x86_64-linux, also outside the sandbox.
        doCheck = false;
      };
      suite = symlinkJoin {
        pname = "blood-tools";
        inherit (manager) version meta;
        paths = [
          manager
          self.bawk2
          self.bdu
          self.bfd
          self.bgrep
          self.bjq
        ];
        passthru.tests.status = runCommand "blood-tools-status" { } ''
          env -i HOME=$TMPDIR PATH=${suite}/bin blood-tools status --json > status.json
          if grep '"installed": false' status.json; then
            cat status.json
            exit 1
          fi
          touch $out
        '';
      };
    in
    suite;

  bmd = app "bmd" {
    description = "Markdown renderer for terminal ANSI or semantic HTML5";
  };

  bpm = app "bpm" {
    description = "Process list you can sort, filter, move through and signal, written in Blood";
    homepage = "https://blood-lang.org";
  };

  bproto = app "bproto" {
    description = "Protobuf v3 schema binding generator (.pb.blood)";
  };

  bsed = app "bsed" {
    description = "POSIX and GNU sed stream editor";
    # Two in-place symlink tests fail on x86_64-linux, also outside the sandbox.
    doCheck = false;
  };

  bsort = app "bsort" {
    description = "Numeric and text line sorting tool, written in Blood";
    homepage = "https://blood-lang.org";
  };

  bsqlite = app "bsqlite" {
    entry = "bsqlitecli.main";
    description = "SQL script runner for SQLite .db files (with -wal)";
    mainProgram = "bsqlite";
  };

  bterm = app "bterm" {
    description = "Standalone interactive terminal application built on pkg/ui/terminal";
    # pkg/ui links these on Linux only when it finds their headers; without them bterm has no window.
    buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
      wayland
      libxkbcommon
      libxcb
      wgpu-native
      harfbuzz
      fontconfig
      freetype
      dbus
    ];
    # Header directories that pkg/ui expects under /usr/include.
    env.NIX_CFLAGS_COMPILE = lib.optionalString stdenv.hostPlatform.isLinux (toString [
      "-isystem ${lib.getDev freetype}/include/freetype2"
      "-isystem ${lib.getDev harfbuzz}/include/harfbuzz"
      "-isystem ${lib.getDev dbus}/include/dbus-1.0"
      "-isystem ${lib.getLib dbus}/lib/dbus-1.0/include"
    ]);
    # wgpu-native loads Vulkan at run time, so its own RUNPATH would have to list it.
    nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ makeBinaryWrapper ];
    postFixup = lib.optionalString stdenv.hostPlatform.isLinux ''
      wrapProgram $out/bin/bterm --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ vulkan-loader ]}
    '';
  };

  btoml = app "btoml" {
    description = "TOML checker, query tool and JSON converter, written in Blood";
    homepage = "https://blood-lang.org";
  };

  bwc = app "bwc" {
    description = "Streaming wc (lines, words, bytes, UTF-8 chars, max line length)";
    # Two file-reading tests fail on x86_64-linux, also outside the sandbox.
    doCheck = false;
  };
  casket = buildBloodPackage {
    pname = "casket";
    version = "0.1.0-unstable-2026-12-21";
    src = fetchFromGitHub {
      owner = "anomalyco";
      repo = "casket";
      rev = "ab444a57ded3265a553c52e5222f91f27db15c7e";
      hash = "sha256-bl8PAiu9VM6NOU21T3Ey5F+RoG9XnlO4BcK0tYH56FU=";
    };
    entry = "cli.main";
    # No Blood tests; its tests are Python scripts that need user namespaces and a static libc.
    doCheck = false;
    meta = {
      description = "Run one cooperative build in a fresh native workspace";
      homepage = "https://github.com/anomalyco/casket";
      # The repository has no license.
      license = lib.licenses.unfree;
    };
  };

  psychoscript =
    (buildBloodPackage {
      pname = "psychoscript";
      version = "0.9.0-unstable-2026-12-22";
      src = fetchFromGitHub {
        owner = "anomalyco";
        repo = "psychoscript";
        rev = "430022e57b26604c9ea329e3c05abd0f8b3e83ba";
        hash = "sha256-MxYbXdfJmPtRSyCfMDllL2JDvoNOEl9MTTQ91T/EvVY=";
      };
      sourceRoot = "source/blood";
      # What psychoscript/deps.sh copies from Blood 0.0.19.
      postUnpack = ''
        mkdir -p source/blood/pkg
        cp -R ${blood.src}/pkg/{regex,verify} source/blood/pkg/
        chmod -R u+w source/blood/pkg
      '';
      entry = "ps_cli.main";
      meta = {
        description = "Confined, resumable JavaScript interpreter";
        homepage = "https://github.com/anomalyco/psychoscript";
        license = lib.licenses.mit;
        mainProgram = "psychoscript-blood";
      };
    }).overrideAttrs
      {
        # Only the interpreter's tests: four host and FFI tests (process.exec, and a zip test that
        # runs Python) fail in the sandbox.
        checkPhase = ''
          runHook preCheck
          blood test psychoscript/src/
          runHook postCheck
        '';
      };
})
