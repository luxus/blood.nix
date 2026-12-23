{
  lib,
  stdenv,
  runCommand,
  blood,
}:

let
  lockReader = import ./lock.nix { inherit lib; };

  # `.Blood` dependencies are locked to this URL.
  officialUrl = "https://github.com/anomalyco/blood.git";

  # Whether `x` (a path, a string or a derivation) refers to a derivation's output. A store path
  # that Nix copied from a file has no such context and can be read during evaluation.
  builtBy =
    x:
    lib.any (c: c ? outputs || c.allOutputs or false) (
      lib.attrValues (builtins.getContext (toString x))
    );

  # The folder of a package.lock entry at its locked commit.
  treeOf =
    e:
    let
      commit =
        if lockReader.isCommit e.commit then
          e.commit
        else if lockReader.isCommit e.rev then
          e.rev
        else
          null;
      repo =
        if e.url == officialUrl then
          if commit == blood.src.rev then
            blood.src
          else
            throw "package.lock: ${e.name} is locked to Blood ${
              if commit == null then e.rev else commit
            }, but the toolchain is Blood ${blood.version} (${blood.src.rev}). Lock again with this toolchain, or use the one that wrote the lock."
        else if e.url == "" then
          throw "package.lock: ${e.name} has no url, so it cannot be fetched"
        else if commit == null then
          throw "package.lock: ${e.name} is not locked to a commit"
        else
          builtins.fetchGit (
            {
              inherit (e) url;
              rev = commit;
            }
            // (if e.ref != "" then { inherit (e) ref; } else { allRefs = true; })
          );
    in
    if e.path == "" then
      "${repo}"
    # As Blood requires before it fetches (`lock.blood:170-175`).
    else if lib.hasPrefix "/" e.path || lib.elem ".." (lib.splitString "/" e.path) then
      throw "package.lock: ${e.name} has the path ${e.path}, which leaves its repository"
    else
      "${repo}/${e.path}";

  # The trees and receipts that `blood pkg fetch` would put in $BLOOD_PKG_CACHE.
  pkgCacheFor =
    pname: entries:
    runCommand "${pname}-blood-pkgs"
      {
        entries = builtins.toJSON (
          map (e: {
            inherit (e)
              name
              url
              ref
              rev
              commit
              path
              hash
              deps
              ;
            tree = treeOf e;
          }) entries
        );
        passAsFile = [ "entries" ];
      }
      ''
        ${lib.getExe pkgcache} "$entriesPath" "$out"
      '';

  pkgcache = buildBloodPackage {
    pname = "blood-pkgcache";
    inherit (blood) version;
    src = ./pkgcache;
  };

  buildBloodPackage =
    {
      pname,
      version,
      src,
      # The entry point, such as "app.main". Without it, Blood picks the package's `entry`.
      entry ? null,
      # package.lock, when it cannot be read from `src` at evaluation time.
      lockFile ? null,
      doCheck ? true,
      meta ? { },
      ...
    }@args:
    let
      mainProgram = meta.mainProgram or pname;
      lockPath =
        if lockFile != null then
          if builtBy lockFile then
            throw "buildBloodPackage: lockFile ${toString lockFile} is built by a derivation, and reading it would be import-from-derivation; pass a package.lock from your own tree"
          else if !builtins.pathExists lockFile then
            throw "buildBloodPackage: lockFile ${toString lockFile} does not exist"
          else
            lockFile
        # Nix cannot look into a src that a derivation builds without import-from-derivation.
        else if builtBy src then
          null
        else if builtins.isPath src then
          src + "/package.lock"
        else
          "${src}/package.lock";
      entries =
        if lockPath != null && builtins.pathExists lockPath then lockReader.read lockPath else [ ];
      pkgCache = if entries == [ ] then null else pkgCacheFor pname entries;
    in
    stdenv.mkDerivation (
      removeAttrs args [
        "entry"
        "lockFile"
      ]
      // {
        inherit doCheck;
        nativeBuildInputs = [ blood ] ++ args.nativeBuildInputs or [ ];
        env = lib.optionalAttrs (pkgCache != null) { BLOOD_PKG_CACHE = pkgCache; } // args.env or { };

        configurePhase = ''
          runHook preConfigure
          export HOME=$TMPDIR BLOOD_DB=$TMPDIR/blood-db
          export BLOOD_JOBS=$NIX_BUILD_CORES BLOOD_THREADS=$NIX_BUILD_CORES
          ${lib.optionalString (lockPath == null) ''
            if [ -e package.lock ]; then
              echo "buildBloodPackage: set lockFile, because package.lock cannot be read from a src that is built by a derivation" >&2
              exit 1
            fi
          ''}
          runHook postConfigure
        '';
        buildPhase = ''
          runHook preBuild
          blood build ${lib.optionalString (entry != null) (lib.escapeShellArg entry)} -o "$TMPDIR/program"
          runHook postBuild
        '';
        checkPhase = ''
          runHook preCheck
          blood test
          runHook postCheck
        '';
        installPhase = ''
          runHook preInstall
          install -Dm755 "$TMPDIR/program" "$out/bin/${mainProgram}"
          runHook postInstall
        '';

        passthru = {
          inherit pkgCache;
        }
        // args.passthru or { };
        meta = {
          inherit mainProgram;
          inherit (blood.meta) platforms;
        }
        // meta;
      }
    );
in
buildBloodPackage
