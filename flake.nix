{
  description = "The Blood programming language, packaged for Nix";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Blood's default branch, moved by the daily update.
    blood-nightly = {
      url = "github:anomalyco/blood/dev";
      flake = false;
    };
    # Blood's generated Tree-sitter grammar, synced from Blood's dev branch; moved by the daily
    # update.
    tree-sitter-blood = {
      url = "github:anomalyco/tree-sitter-blood";
      flake = false;
    };
    # For default.nix and shell.nix.
    flake-compat = {
      url = "github:NixOS/flake-compat";
      flake = false;
    };
  };

  nixConfig = {
    extra-substituters = [ "https://sakompella.cachix.org" ];
    extra-trusted-public-keys = [
      "sakompella.cachix.org-1:OjPugcb7pcTP4SjrmPXLV1TdP8v6XvoetfHnigyDtiA="
    ];
  };

  outputs =
    {
      self,
      nixpkgs,
      blood-nightly,
      tree-sitter-blood,
      ...
    }:
    let
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      pkgsFor = nixpkgs.lib.genAttrs systems (
        system:
        import nixpkgs {
          inherit system;
          overlays = [ self.overlays.default ];
        }
      );
      eachSystem = f: nixpkgs.lib.mapAttrs (_: f) pkgsFor;

      # Must pass to move main and to publish: the release, buildBloodPackage, which uses it, and
      # the Neovim plugin, which checks the grammar.
      required =
        pkgs:
        {
          blood-hello = pkgs.blood.tests.hello;
          blood-updater = pkgs.blood.updater;
          blood-nvim-highlight = pkgs.blood-nvim.tests.highlight;
        }
        // import ./lib/build-blood-package/tests { inherit pkgs; };

      # Built and reported, but never blocks: Blood's dev branch.
      optional = pkgs: {
        inherit (pkgs) blood-nightly;
        blood-nightly-hello = pkgs.blood-nightly.tests.hello;
      };
    in
    {
      overlays.default = final: _prev: {
        blood = final.callPackage ./packages/blood/package.nix { };
        blood-nightly = final.callPackage ./packages/blood/package.nix { unstable = blood-nightly; };
        buildBloodPackage = final.callPackage ./lib/build-blood-package { };
        tree-sitter-blood = final.callPackage ./packages/tree-sitter-blood/package.nix {
          src = tree-sitter-blood;
        };
        blood-nvim = final.callPackage ./packages/blood-nvim/package.nix { };
        blood-vscode = final.callPackage ./packages/blood-vscode/package.nix { };
        blood-apps = final.lib.recurseIntoAttrs (final.callPackages ./packages/blood-apps/package.nix { });
      };

      lib = eachSystem (pkgs: {
        inherit (pkgs) buildBloodPackage;
      });

      packages = eachSystem (pkgs: {
        inherit (pkgs)
          blood
          blood-nightly
          tree-sitter-blood
          blood-nvim
          blood-vscode
          ;
        default = pkgs.blood;
      });

      apps = eachSystem (pkgs: {
        blood-dev = {
          type = "app";
          program = nixpkgs.lib.getExe' pkgs.blood "blood-dev";
          meta.description = "Blood's developer tool";
        };
      });

      devShells = eachSystem (pkgs: {
        default = pkgs.mkShellNoCC { packages = [ pkgs.blood ]; };
      });

      checks = eachSystem required;

      # For CI: `nix build .#ci.required`, `.#ci.optional` and `.#ci.apps`.
      legacyPackages = eachSystem (pkgs: {
        inherit (pkgs) blood-apps;
        ci = {
          required = pkgs.linkFarm "required" ({ inherit (pkgs) blood; } // required pkgs);
          optional = pkgs.linkFarm "optional" (optional pkgs);
          # Built by apps.yml; casket is unfree.
          apps = pkgs.linkFarm "apps" (
            removeAttrs pkgs.blood-apps [
              "recurseForDerivations"
              "casket"
            ]
            // {
              blood-tools-status = pkgs.blood-apps.blood-tools.tests.status;
            }
          );
        }
        # Diverse double-compiling takes about 1.5 hours; workflows/ddc.yml runs it.
        // nixpkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
          ddc = pkgs.callPackage ./packages/blood/tests/ddc.nix { aarch64 = pkgsFor.aarch64-linux; };
        }
        // {
          # Bodies for Cachix's pin API. Every release stays; only the latest nightly does.
          pins = {
            blood = builtins.toJSON {
              name = "blood-${pkgs.stdenv.hostPlatform.system}";
              storePath = pkgs.blood.outPath;
              artifacts = [ ];
              keep.tag = "Forever";
            };
            blood-nightly = builtins.toJSON {
              name = "blood-nightly-${pkgs.stdenv.hostPlatform.system}";
              storePath = pkgs.blood-nightly.outPath;
              artifacts = [ ];
              keep = {
                tag = "Revisions";
                contents = 1;
              };
            };
          };
        };
      });

      # treefmt takes the folder of its config file, /nix/store, as the root when git does not
      # answer; flake.nix names the root instead.
      formatter = eachSystem (pkgs: pkgs.nixfmt-tree.override { settings.tree-root-file = "flake.nix"; });
    };
}
