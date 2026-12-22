# `blood new`, `blood test` and `blood build` inside a Nix build. runCommandCC
# brings the default SDK and compiler setup of stdenv, which the wrapper overrides.
{ runCommandCC, blood }:

runCommandCC "blood-hello" { nativeBuildInputs = [ blood ]; } ''
  export HOME=$TMPDIR
  cd $TMPDIR
  blood new hello
  cd hello
  blood test
  blood build -o hello
  [ "$(./hello)" = "hello from hello" ]
  touch $out
''
