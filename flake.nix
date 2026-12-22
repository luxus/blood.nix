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
      eachSystem =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f (
            import nixpkgs {
              inherit system;
              overlays = [ self.overlays.default ];
            }
          )
        );
    in
    {
      overlays.default = final: _prev: {
        blood = final.callPackage ./packages/blood/package.nix { };
        blood-src = final.callPackage ./packages/blood-src/package.nix { };
      };

      packages = eachSystem (pkgs: {
        inherit (pkgs) blood blood-src;
        default = pkgs.blood;
      });

      formatter = eachSystem (pkgs: pkgs.nixfmt-tree);
    };
}
