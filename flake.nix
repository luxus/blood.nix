{
  description = "The Blood programming language, packaged for Nix";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { self, nixpkgs }:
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
    in
    {
      overlays.default = final: _prev: {
        blood = final.callPackage ./packages/blood/package.nix { };
        blood-src = final.callPackage ./packages/blood-src/package.nix { };
        buildBloodPackage = final.callPackage ./lib/build-blood-package { };
      };

      lib = eachSystem (pkgs: {
        inherit (pkgs) buildBloodPackage;
      });

      packages = eachSystem (pkgs: {
        inherit (pkgs) blood blood-src;
        default = pkgs.blood;
      });

      devShells = eachSystem (pkgs: {
        default = pkgs.mkShellNoCC { packages = [ pkgs.blood ]; };
      });

      checks = eachSystem (
        pkgs:
        {
          blood-hello = pkgs.callPackage ./packages/blood/tests/hello.nix { };
          blood-updater = pkgs.blood.updater;
        }
        // import ./lib/build-blood-package/tests { inherit pkgs; }
      );

      formatter = eachSystem (pkgs: pkgs.nixfmt-tree);
    };
}
