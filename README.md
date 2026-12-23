# blood.nix

Nix packages for [Blood](https://blood-lang.org), the programming language from Anomaly, and
`buildBloodPackage`, a builder for Blood projects.

`blood` is the Blood compiler, version 0.0.19, built from the source at its release commit, with
the standard library compiled and sealed by that compiler. It is packaged for `aarch64-darwin`,
`aarch64-linux` and `x86_64-linux`.

## Use

Run the compiler:

```sh
nix run github:sakompella/blood.nix#blood -- --version
```

Open a shell with `blood`:

```sh
nix develop github:sakompella/blood.nix
```

The overlay adds `blood`, `blood-src` and `buildBloodPackage` to nixpkgs:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    blood-nix.url = "github:sakompella/blood.nix";
  };

  outputs =
    { nixpkgs, blood-nix, ... }:
    let
      pkgs = import nixpkgs {
        system = "aarch64-darwin";
        overlays = [ blood-nix.overlays.default ];
      };
    in
    {
      devShells.aarch64-darwin.default = pkgs.mkShellNoCC { packages = [ pkgs.blood ]; };
    };
}
```

## The `blood` package

- The compiler is built the way Blood's release scripts build it: the official 0.0.19 release
  binary compiles the packages in `tools/bootstrap-members.txt`, and the result seals its own
  standard library with `blood build --std-store`. A build takes about 10 minutes and up to
  9 GB of memory.
- `blood` runs with clang and lld from nixpkgs, in a shell and inside Nix builds. It sets
  `BLOOD_TOOLCHAIN=local`, so a `toolchain:` pin in a workspace does not download another compiler.
- On macOS it uses the macOS 15 SDK and builds programs for macOS 15.0, which Blood requires.
- On Linux it links with lld, because GNU ld rejects the 0.0.19 standard library archive
  ([anomalyco/blood#59](https://github.com/anomalyco/blood/issues/59)).
- `blood-src` is the source tree at the release commit, with `version` and `rev` attributes.
  Blood's own library packages are in `${blood-src}/pkg`.

## Building Blood projects

`buildBloodPackage` builds a Blood package or workspace into one program. Use it as
`pkgs.buildBloodPackage` with the overlay, or as `blood-nix.lib.<system>.buildBloodPackage`:

```nix
{
  inputs.blood-nix.url = "github:sakompella/blood.nix";

  outputs =
    { blood-nix, ... }:
    {
      packages.aarch64-darwin.default = blood-nix.lib.aarch64-darwin.buildBloodPackage {
        pname = "hello";
        version = "0.1.0";
        src = ./.;
      };
    };
}
```

Arguments:

- `pname`, `version`, `src`: as for `mkDerivation`. `src` is the directory with `package.blood`
  or `workspace.blood`.
- `entry`: what to build, such as `"app.main"`. By default Blood uses the package's `entry`.
- `buildInputs`: C libraries that the `ffi` sections of the manifests link to, such as `zlib`.
  macOS frameworks come from the SDK.
- `doCheck`: run `blood test`. Defaults to `true`. `blood test` fails when there are no tests,
  so set it to `false` for such a project.
- `lockFile`: `package.lock`, if `src` is built by a derivation such as `fetchFromGitHub`. Nix
  cannot read files from such a `src` during evaluation.

Other arguments go to `mkDerivation`. The program is installed as `bin/<pname>`, or as
`meta.mainProgram` if that is set.

### Outside packages

Outside packages come from `package.lock`, which `blood pkg add` and `blood pkg lock` write.
Commit it as usual. They need no Nix hash.

- `.Blood` packages are taken from Blood's source at the release that `blood` is built from. A
  lock written by another Blood version stops the evaluation; lock again with this one.
- `.Git` packages are fetched with `builtins.fetchGit` at the locked commit.

The build runs without network access, and Blood checks every package against the hash in
`package.lock`.

### Limits

- One program per derivation. Libraries (`--emit dylib`, `staticlib`) and `--target` are not
  supported.
- A `.Path` dependency must be inside `src`.
- `package.lock` entries without a `url` cannot be fetched.
- `buildBloodPackage` has been tested on `aarch64-darwin` and `x86_64-linux`, not on
  `aarch64-linux`.

## Limits

- The build starts from Anomaly's release binary for the same system. There is none for Intel
  macOS, so this repository has no `x86_64-darwin` package.
- The release archives include `blood-dev` and a `share` directory (the agent skill and upgrade
  notes). This package has neither.
