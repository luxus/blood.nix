{
  lib,
  vscode-utils,
  blood,
}:

vscode-utils.buildVscodeExtension {
  pname = "anomalyco-blood";
  # The Blood release the extension comes from; VS Code shows package.json's own version.
  inherit (blood) version;
  src = "${blood.src}/editors/textmate";
  sourceRoot = "textmate";

  vscodeExtPublisher = "anomalyco";
  vscodeExtName = "blood";
  vscodeExtUniqueId = "anomalyco.blood";

  meta = {
    description = "Blood language support: syntax highlighting via TextMate";
    homepage = "https://github.com/anomalyco/blood/tree/dev/editors/textmate";
    license = lib.licenses.mit;
  };
}
