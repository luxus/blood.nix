{
  lib,
  tree-sitter,
  # anomalyco/tree-sitter-blood, the generated grammar. It follows Blood's dev branch.
  src,
}:

let
  date = src.lastModifiedDate;
  # buildGrammar compares the part before "+" with tree-sitter.json.
  upstreamVersion = (lib.importJSON "${src}/tree-sitter.json").metadata.version;
in
tree-sitter.buildGrammar {
  language = "blood";
  version = "${upstreamVersion}+unstable-${builtins.substring 0 4 date}-${builtins.substring 4 2 date}-${builtins.substring 6 2 date}";
  inherit src;

  meta = {
    description = "Blood grammar for tree-sitter";
    homepage = "https://github.com/anomalyco/tree-sitter-blood";
    license = lib.licenses.mit;
  };
}
