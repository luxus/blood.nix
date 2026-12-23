# blood.nix

Nix packages for [Blood](https://blood-lang.org/), the programming language from Anomaly, and
`buildBloodPackage`, a builder for Blood packages.

`blood` is the Blood compiler, built from source.

## Use

Run the compiler:

```sh
nix run github:sakompella/blood.nix#blood -- --version
nix run github:sakompella/blood.nix#blood-dev -- --help
```

Open a shell with `blood`:

```sh
nix develop github:sakompella/blood.nix
```

Without flakes, from a checkout, `nix-build -A packages.<system>.blood` builds `blood` and
`nix-shell` opens the same shell.

The overlay adds `buildBloodPackage` and the packages in the table under [`blood`](#blood) to
nixpkgs:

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

## Building Blood packages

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

| Argument | Meaning |
|---|---|
| `pname`, `version` | As for `mkDerivation`. |
| `src` | The directory with `package.blood` or `workspace.blood`. |
| `entry` | What to build, such as `"app.main"`. Default: the package's `entry`. |
| `buildInputs` | C libraries that the manifests' `ffi` sections link to, such as `zlib`. macOS frameworks come from the SDK. |
| `doCheck` | Run `blood test`. Default `true`. `blood test` fails when there are no tests, so set it to `false` for such a package. |
| `lockFile` | `package.lock`, when `src` is built by a derivation such as `fetchFromGitHub`. Nix cannot read files from such a `src` during evaluation. |

Other arguments go to `mkDerivation`. The program is installed as `bin/<pname>`, or as
`meta.mainProgram` if that is set.

### Outside packages

They come from `package.lock`, which `blood pkg add` and `blood pkg lock` write. Commit it. No Nix
hash is needed.

- `.Blood` packages: taken from the source that `blood` is built from. A lock written by another
  Blood version stops the evaluation; lock again with this one.
- `.Git` packages: fetched with `builtins.fetchGit` at the locked commit. A `.Git` package from
  `https://github.com/anomalyco/blood.git` counts as a `.Blood` one.
- The build runs without network access, and Blood checks every package against the hash in
  `package.lock`.

### Limits

- One program per derivation. Libraries (`--emit dylib`, `staticlib`) and `--target` are not
  supported.
- A `.Path` dependency must be inside `src`.
- `package.lock` entries without a `url` cannot be fetched.

## `blood`

- Current version: 0.0.19
- Platforms: `aarch64-darwin`, `aarch64-linux`, `x86_64-linux`. No Intel macOS: Anomaly ships no
  binary there to start the build from.
- Prebuilt builds come from https://sakompella.cachix.org, which the flake offers as a substituter.
  The cache keeps every release and the latest nightly that passed. Building `blood` yourself
  takes 10 to 20 minutes and up to 11 GB of memory.
- `blood-dev` is Blood's developer tool, installed next to `blood`.

| Attribute | Follows | Cached |
|---|---|---|
| `blood` | the latest Anomaly release | yes |
| `blood-nightly` | Blood's `dev` branch, moved daily | when it builds and passes its checks |
| `blood-head` | Blood's `dev` branch, moved daily; use `--override-input blood-head github:anomalyco/blood/dev` for the newest commit | no |

`buildBloodPackage` uses `blood` and takes `.Blood` packages from its source. To build with the
nightly, use `buildBloodPackage.override { blood = blood-nightly; }`.
