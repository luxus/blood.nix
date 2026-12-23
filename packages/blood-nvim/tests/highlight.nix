{
  runCommand,
  neovim-unwrapped,
  blood-nvim,
}:

runCommand "blood-nvim-highlight" { nativeBuildInputs = [ neovim-unwrapped ]; } ''
  export HOME=$TMPDIR
  printf 'fn main() -> u8 {\n    let answer = 42\n    0\n}\n' > main.blood
  nvim --headless --clean --cmd 'set rtp^=${blood-nvim}' -c 'luafile ${./highlight.lua}' main.blood
  touch $out
''
