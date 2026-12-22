{ lib, fetchFromGitHub }:

let
  release = lib.importJSON ../blood/hashes.json;
in
fetchFromGitHub {
  name = "blood-src-${release.version}";
  owner = "anomalyco";
  repo = "blood";
  inherit (release) rev;
  hash = release.source;
  passthru = { inherit (release) version rev; };
  meta = {
    description = "Source of the Blood compiler, standard library and library packages";
    homepage = "https://blood-lang.org";
    license = lib.licenses.mit;
  };
}
