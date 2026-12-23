# Checks for buildBloodPackage. They need no network: outside packages come from package.lock.
{ pkgs }:

let
  inherit (pkgs) lib buildBloodPackage blood;

  # Runs the program and keeps its output, so that a check fails when the program does.
  run =
    drv:
    pkgs.runCommand "${drv.pname}-run" { passthru = { inherit (drv) pkgCache; }; } ''
      ${lib.getExe drv} > $out 2>&1
      cat $out
    '';

  lockReader = import ../lock.nix { inherit lib; };
  canRead =
    text:
    let
      entries = lockReader.readText "package.lock" text;
    in
    (builtins.tryEval (builtins.deepSeq entries true)).success;
  pin = ''hash: "blake3:${lib.strings.replicate 64 "0"}"'';

  # Blood's source with one byte changed in pkg/csv.
  tamperedSrc =
    pkgs.runCommand "blood-src-tampered" { } ''
      cp -R ${blood.src} $out
      chmod -R u+w $out
      f=$out/pkg/csv/package.blood
      { printf '/'; tail -c +2 $f; } > $f.new
      mv $f.new $f
    ''
    // {
      inherit (blood.src) rev;
    };
  buildTampered = pkgs.callPackage ../. {
    blood = blood // {
      src = tamperedSrc;
    };
  };

  external =
    entry:
    buildBloodPackage {
      pname = "external-${entry}";
      version = "0";
      src = ./external;
      entry = "${entry}.main";
    };
in
lib.mapAttrs' (name: lib.nameValuePair "buildBloodPackage-${name}") (
  {
    hello = buildBloodPackage {
      pname = "hello";
      version = "0";
      src = ./hello;
    };

    workspace = buildBloodPackage {
      pname = "app";
      version = "0";
      src = ./workspace;
      entry = "app.main";
    };

    # C sources, an include directory, zlib, and on macOS a framework.
    native = run (buildBloodPackage {
      pname = "app";
      version = "0";
      src = ./native;
      entry = "app.main";
      buildInputs = [ pkgs.zlib ];
    });

    # csv and http from package.lock; `other` also needs the workspace's grants.
    external-csv = run (external "app");
    external-http = external "other";

    # casket comes from its own repository, with `.Git` in package.blood.
    git-dep = run (buildBloodPackage {
      pname = "git-dep";
      version = "0";
      src = ./git-dep;
    });

    # Blood hashes each tree again and refuses the changed one.
    tampered-tree =
      pkgs.runCommand "tampered-tree"
        {
          failed = pkgs.testers.testBuildFailure (buildTampered {
            pname = "tampered-tree";
            version = "0";
            src = ./external;
            entry = "app.main";
            doCheck = false;
          });
        }
        ''
          grep -F "hash mismatch" $failed/testBuildFailure.log
          touch $out
        '';

    lock-reader =
      assert canRead "Lock { deps: [] } // a comment";
      assert canRead
        ''Lock { deps: [LockedDep { name: "a", url: "https://x/$$\"\\", rev: "main", ${pin} }] }'';
      assert
        !canRead ''Lock { deps: [LockedDep { name: "a", url: "https://x/$", rev: "main", ${pin} }] }'';
      assert !canRead ''Lock { deps: [LockedDep { name: "a", rev: "main", ${pin}, extra: true }] }'';
      assert !canRead ''Lock { deps: [LockedDep { name: "a", ${pin} }] }'';
      assert !canRead "Lock { schema_version: 2, deps: [] }";
      assert !canRead ''Lock { _tag: "Lock", record: "Lock", fields: [], deps: [] }'';
      pkgs.emptyFile;

    # A src that a derivation builds: no package.lock is read, so no import-from-derivation.
    src-in-derivation = buildBloodPackage {
      pname = "hello";
      version = "0";
      src = "${pkgs.runCommand "hello-tree" { } "mkdir $out; cp -R ${./hello} $out/hello"}/hello";
    };

    # A lockFile that a derivation builds, one that does not exist, and a lock path that leaves
    # its repository stop the evaluation.
    bad-lock-files =
      let
        fails = lockFile: !(builtins.tryEval (hello lockFile).drvPath).success;
        hello =
          lockFile:
          buildBloodPackage {
            pname = "hello";
            version = "0";
            src = ./hello;
            inherit lockFile;
          };
      in
      assert fails (pkgs.writeText "package.lock" "Lock { deps: [] }");
      assert fails ./missing.lock;
      assert fails ./escaping-path.lock;
      pkgs.emptyFile;

    # A `.Blood` package locked to another Blood commit stops the evaluation.
    other-blood-commit =
      let
        stale = buildBloodPackage {
          pname = "stale";
          version = "0";
          src = ./hello;
          lockFile = ./other-blood-commit.lock;
        };
      in
      assert !(builtins.tryEval stale.drvPath).success;
      pkgs.emptyFile;
  }
  // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
    # The window demo of Blood's `ui` package: Objective-C, Metal, and members from Blood's source.
    ui = buildBloodPackage {
      pname = "ui-smoke";
      version = "0";
      src = pkgs.runCommand "ui-smoke-src" { } ''
        mkdir -p $out/pkg
        cp -R ${blood.src}/pkg/{abi,diff,verify,ui} $out/pkg/
        cp ${./ui-workspace.blood} $out/workspace.blood
      '';
      entry = "ui.smoke.main";
      doCheck = false;
    };
  }
)
