{
  description = "The Blood programming language, packaged for Nix";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Blood's default branch. The daily update moves both; only blood-nightly is cached.
    blood-nightly = {
      url = "github:anomalyco/blood/dev";
      flake = false;
    };
    blood-head = {
      url = "github:anomalyco/blood/dev";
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
      blood-head,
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

      # Must pass to move main and to publish: the release and buildBloodPackage, which uses it.
      required =
        pkgs:
        {
          blood-hello = pkgs.blood.tests.hello;
          blood-updater = pkgs.blood.updater;
        }
        // import ./lib/build-blood-package/tests { inherit pkgs; };

      # Built and reported, but never blocks: Blood's dev branch.
      optional = pkgs: {
        inherit (pkgs) blood-nightly blood-head;
        blood-nightly-hello = pkgs.blood-nightly.tests.hello;
      };
    in
    {
      overlays.default = final: _prev: {
        blood = final.callPackage ./packages/blood/package.nix { };
        blood-nightly = final.callPackage ./packages/blood/package.nix { unstable = blood-nightly; };
        blood-head = final.callPackage ./packages/blood/package.nix {
          unstable = blood-head;
          pname = "blood-head";
        };
        buildBloodPackage = final.callPackage ./lib/build-blood-package { };
      };

      lib = eachSystem (pkgs: {
        inherit (pkgs) buildBloodPackage;
      });

      packages = eachSystem (pkgs: {
        inherit (pkgs)
          blood
          blood-nightly
          blood-head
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

      # For CI: `nix build .#ci.required` and `nix build .#ci.optional`.
      legacyPackages = eachSystem (pkgs: {
        ci = {
          required = pkgs.linkFarm "required" ({ inherit (pkgs) blood; } // required pkgs);
          optional = pkgs.linkFarm "optional" (optional pkgs);
        };
      });

      formatter = eachSystem (pkgs: pkgs.nixfmt-tree);
    };
}
