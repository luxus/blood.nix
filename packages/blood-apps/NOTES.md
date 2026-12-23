# blood-apps notes

Checked on 2026-12-22 with Blood 0.0.19 (`2d107f1`), on `aarch64-darwin` (Mac) and
`x86_64-linux` (NixOS). `aarch64-linux` was not tried.

## Tests that fail

Each of these apps builds and runs; only its tests fail, so it has `doCheck = false`. "Also
outside" means `blood test apps/<app>/` fails the same way in a checkout outside the Nix sandbox.
The failures were seen on `x86_64-linux`; on `aarch64-darwin` the tests were not run.

| App | Failing tests on x86_64-linux | Kind |
|---|---|---|
| bbat | 9 of 257: pager tests run shell scripts that find no `cat` or `sleep`; git tests need `git` | test setup |
| bbench | 14 of 69 (`--compare`, subprocess e2e), also outside | app |
| bdu | 1 of 149 (`-L` symlinked dirs), also outside | app |
| bfd | 18 of 189: `--tracked` tests need `git`; 2 walk tests fail only in the sandbox | test setup |
| bgrep | 9 of 430: FIFO and short-read tests; 2 also outside | sandbox, app |
| bjq | 1 of 318: the recursion-depth test overflows the stack in the sandbox | sandbox |
| blood-sd | 1 of 56 (regex fast paths), also outside | app |
| blood-tools | 5 of 45 (shim fallback), also outside | app |
| bsed | 2 of 151 (in-place on symlinks), also outside | app |
| bwc | 2 of 93 (`-m` across reads, sparse files), also outside | app |
| psychoscript | 4 of 234 in `host/` and `ffi/` fail in the sandbox (`process.exec`, and a zip test that runs Python); only `psychoscript/src/` is tested | sandbox |

## Not packaged

| Program | System | Error | Kind |
|---|---|---|---|
| bpack | x86_64-linux | `apps/assembly/package.blood hands 'http' the capability 'Clock' it may not reach` (with Blood's `pkg/` from 0.0.19; its build.sh copies `pkg/` from Blood `ff7e320`, for 0.0.3) | app: written for Blood 0.0.3 |
| thermite | x86_64-linux | `blood/pkg/psychoscript/package.blood: 7:39: 'Time' is no longer a capability: it merged into 'Clock' after v0.0.11, so write .Clock in 'caps'` | app: written for Blood 0.0.4 |
| thorn | not tried | build.sh builds Blood 0.0.18 from the private `anomalyco/blood-private` with Thorn, links `native/host.c` against static libgit2, curl and libarchive that Thorn builds, and embeds the `thorn-packages` registry | app's build setup |
| baku | not tried | Rust (Cargo); it has 369 lines of Blood | not a Blood program |
