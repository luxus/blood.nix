{
  lib,
  vimUtils,
  callPackage,
  blood,
  tree-sitter-blood,
}:

let
  plugin = vimUtils.buildVimPlugin {
    pname = "blood.nvim";
    inherit (blood) version;
    src = "${blood.src}/editors/nvim";

    # Neovim starts Tree-sitter highlighting only when asked, so ftplugin/blood.lua asks.
    # Its comment string is the one editors/nvim/README.md suggests.
    postInstall = ''
      install -Dm644 ${./ftplugin.lua} $out/ftplugin/blood.lua
      mkdir -p $out/parser $out/queries
      ln -s ${tree-sitter-blood}/parser $out/parser/blood.so
      ln -s ${tree-sitter-blood}/queries $out/queries/blood
    '';

    passthru.tests.highlight = callPackage ./tests/highlight.nix { blood-nvim = plugin; };

    meta = {
      description = "Blood filetype detection and Tree-sitter highlighting for Neovim";
      homepage = "https://github.com/anomalyco/blood/tree/dev/editors/nvim";
      license = lib.licenses.mit;
    };
  };
in
plugin
