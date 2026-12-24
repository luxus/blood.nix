# buildBloodPackage internals

For people who change `buildBloodPackage`. Line numbers refer to the Blood source at the release commit
(`blood.src`, 0.0.19 = 2d107f1).

## Files

| File | What it does |
|---|---|
| `default.nix` | `buildBloodPackage`, the cache derivation, and the helper build |
| `lock.nix` | Reads package.lock at evaluation time |
| `pkgcache/` | The helper, a Blood program that writes `$BLOOD_PKG_CACHE` |
| `tests/default.nix` | The checks in `checks.<system>.buildBloodPackage-*` |
| `tests/oracle/` | A Blood program that compares the helper's cache with Blood's own |

## Reading package.lock

The lock must be read during evaluation, so that each entry can become a fetch. Running Blood for
this would be import-from-derivation, so `lock.nix` parses the file in Nix. For the same reason
the lock is never read from a derivation's output: `builtBy` looks at the string context of `src`
and `lockFile`. A `src` that a derivation builds is not searched for package.lock (the build stops
if it has one), and such a `lockFile` stops the evaluation.

package.lock is a Blood data value (`parse_package_lock`, `compiler/drive_core/workspace/lock.blood:180`).
`lock.nix` splits it into tokens with one regular expression, parses the tokens recursively, and
then checks the result against the schema in `lock.blood:28-48` and `:122-177`:

- It accepts only `Lock { .. }` with `schema_version` (only 1), `root_digest` and `deps`, and only
  `LockedDep` fields that Blood knows, each with the type Blood expects.
- `name` and `hash` are required, as well as `rev` or `commit`. A missing `rev` becomes `commit`,
  as in Blood (`lock.blood:146-154`).
- Strings may contain the escapes `\\ \" \n \r \t` and `$$`. Anything else, such as a single `$`
  or an unknown field, stops the evaluation with the file name and the problem.
- The parser keeps the record name apart from the fields, so any field name that Blood does not
  know is refused, including `_tag`, `record` and `fields`.

These are the shape checks of `lock_dep_value` and `parse_package_lock`. `treeOf` also refuses a
`path` that is absolute or has a `..` part, before it uses the path. Blood's other checks (valid
Git ref names, known capability names, no duplicate names, the form of `root_digest`) are not
repeated here; Blood makes them when it reads the lock during the build.
`lock.nix` may refuse spellings that Blood's data syntax allows but its lock writer never uses,
such as raw strings, `\u{..}` escapes or a `\0` escape (Nix strings cannot hold a NUL byte).

Blood writes the lock in one form (`render_package_lock`, `lock.blood:261-287`): commas are
optional and a field holding its default value is left out.

## Where trees come from

`treeOf` in `default.nix` decides for each entry:

- `url` is `https://github.com/anomalyco/blood.git` (`PKG_OFFICIAL_REPO_URL`,
  `pkg_mount.blood:177`): the folder `path` of `blood.src`, the source of the
  `blood` that `buildBloodPackage` uses. The locked commit must equal `blood.src.rev`, otherwise
  evaluation stops. This covers `.Blood` dependencies and the packages they depend on.
- Any other `url`: `builtins.fetchGit { url; rev = commit; }` with `ref` when the lock has one,
  otherwise with `allRefs = true`, and then the folder `path`.
- No `url`: refused, because nothing says where the tree is.

No Nix hash is needed. Nix pins Git trees by commit, and Blood checks every tree against the lock's
BLAKE3 hash when it loads it (`pkg_cached`, `pkg_mount.blood:745-750`).

## The cache

The derivation `<pname>-blood-pkgs` runs the helper. `$BLOOD_PKG_CACHE` points to its output, and
the build itself runs without network. The cache holds:

- `<64 hex>/`: a copy of the package folder, named by the hex digits of `hash`, without nested
  packages: folders whose `package.blood` is a regular file. The tree hash leaves them out, and
  since 0.0.21 Blood refuses a cached tree that has them; a `package.blood` that is a link fails
  (`pkg_mount.blood:384-400`). The copy keeps permission bits, because the tree hash includes the
  executable bit (`lock.blood:610-650`).
- One receipt file per fact that Blood checks before it uses a tree. Blood's fetcher writes them
  after it has checked a tree. Without them an offline load stops with "run blood pkg fetch".

Every receipt id is the hex BLAKE3 key derived from a domain string and a list of strings packed
with `bind.Pack` (`blood.codec.pack`, `compiler/codec/packed.blood:10-14`; `blood.digest`,
`compiler/ir/hash.blood:113`). `bind.Pack` is part of std, so the helper calls it directly and
copies nothing.

| File | Domain and packed list | Content | When | Source |
|---|---|---|---|---|
| `.git-<id>` | `blood.pkg.git.v1`, `[url, rev, path, hash]` | `<id>` | every entry | written `fetch.blood:387-388`, read `pkg_mount.blood:1103-1108`, `:1239-1249` |
| `.git-<id>` | the same with `commit` instead of `rev` | `<id>` | `commit` is set and differs from `rev` | `pkg_mount.blood:1112-1115`, `:1134-1141` |
| `.tag-<id>` | `blood.pkg.tag.v1`, `[url, ref, rev]` | `<id>` | `ref` starts with `refs/tags/` and `rev` is a 40-hex commit | `pkg_mount.blood:1143-1164`, `fetch.blood:392-394` |
| `.ws-<id>` | `blood.pkg.ws-member.v1`, `[url, commit, name]` | `<id>\n<path>\n` | the entry is from Blood's repository, or another entry from the same repository and commit lists it in `deps` | `ws_sibling.blood:28-33`, `:59-78`, `:135-163`; required for `.Blood` dependencies in `locked_cache.blood:292-302`, `:395-401` |

Blood keys these receipts by `pkg_fetch_url(url)` (`pkg_mount.blood:204-209`), which differs from
`url` only when `BLOOD_PKG_OFFICIAL_REPO` or `BLOOD_TOOLCHAIN_REPO` is set. Builds must not set
them.

Blood's fetcher writes three more things that the cache leaves out: `git/` (its mirrors),
`ffi-symbols/` (a cache that Blood fills when it can; a read-only cache only makes it skip that,
`native_link.blood:399-412`), and `.ws-none-<id>`, which records a repository without a
workspace.blood and matters only for a load that fails anyway.

Writing receipts is our decision, not Blood's: in Blood only the fetcher writes them. They are
sound here because Nix fetched the tree at the locked commit and Blood still hashes each tree.
What is checked: the commit (Nix fetches exactly it) and the tree (Blood compares its BLAKE3 hash
with the lock). What is taken from the lock without a check: that `ref` names a tag pointing at
that commit (the `.tag-` receipt), and which repository member a name is (the `.ws-` receipt). The
path in a `.ws-` receipt comes from the lock. Blood's fetcher instead looks the name up in the
repository's workspace.blood, but Blood also checks that the package at that path has the locked
name (`locked_cache.blood:424-425`).

## The helper

`pkgcache/` is a Blood package with no outside packages. `default.nix` builds it with
`buildBloodPackage` itself and runs its tests. The cache derivation passes it a JSON list from
`builtins.toJSON`, with the lock fields plus `tree`, the store path of the package folder. The JSON
exists only inside that derivation.

`pkgcache_tests.blood` checks the receipt names and contents that `blood pkg fetch` of 0.0.19
wrote for `csv`, and the rules in the table above.

## The oracle test

This test needs the network, so it is not a Nix check. Run it after every Blood upgrade and after
any change to the helper:

```sh
cache=$(nix build --no-link --print-out-paths .#checks.aarch64-darwin.buildBloodPackage-external-http.pkgCache)
cd lib/build-blood-package/tests/oracle
blood run -- ../external "$cache"
```

It runs `blood pkg fetch` for `tests/external` into a new cache, then compares that cache with the
helper's: the same trees, file by file with the same bytes and executable bits, and the same
receipts with the same contents. It ignores `git/` and `ffi-symbols/` and prints every
difference. Use `tests/git-dep` the same way for a `.Git` dependency.

`blood pkg fetch` leaves `.blood/` in the fixture, with the fetched packages already mounted.
Git ignores it, so the flake's checks do not see it. Delete it before you build a fixture from a
plain path: Blood uses a mounted package without reading the cache, which hides cache bugs and
makes the `tampered-tree` check fail.

## When a Blood upgrade breaks it

The fixtures in `tests/` lock `.Blood` packages to one Blood commit. The daily update
(`blood-update --commit`) locks them again with the new release's own binary, so the candidate
commit moves them together with `blood`.

Symptoms: an offline build stops with "missing or invalid package provenance receipt", "release
tag receipt", "run blood pkg fetch" or "path cannot be verified", or the oracle prints
differences.

1. Run the oracle. A receipt that exists only in Blood's cache, or one with different contents,
   names the rule that changed.
2. Read the functions named in the table above at the new release commit. Look for new domain
   strings (`blood.pkg.*.v2`), new fields in the packed lists, and new conditions for writing a
   receipt. `grep -rn 'blood.pkg\.' compiler/drive*` finds all of them.
3. Change `receipts` in `pkgcache/pkgcache.blood`, replace the expected names in
   `pkgcache_tests.blood` with what the new `blood pkg fetch` writes, and update this file.
4. If package.lock changed, update the types in `lock.nix` from `lock.blood`.
5. Run `blood test` in `pkgcache/`, the oracle, and the checks.
