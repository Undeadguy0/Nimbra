# paths

Demonstrates Nimbra's path-typed flags (`DirPath`, `FilePath`, `SymPath`, `FreePath`). Each type validates the value at parse time and resolves a relative path to an absolute one, so the handler receives a checked absolute path instead of a raw string.

## Build

From the repository root:

```sh
nim c --path:src examples/paths/src/paths.nim
```

## Run

Portable setup (no symlink required for the happy path):

```sh
mkdir -p work
printf 'hello\n' > work/input.txt
./examples/paths/src/paths --dir work --file work/input.txt --out work/result.txt
```

Windows PowerShell variant:

```powershell
New-Item -ItemType Directory -Force work | Out-Null
Set-Content -Path work\input.txt -Value hello
```

Sample output (the absolute prefix depends on your current directory; `<repo>` stands for it):

```text
dir:  <repo>/work
file: <repo>/work/input.txt
link: (none)
out:  <repo>/work/result.txt
```

Invalid value (a file passed where a directory is required). `ParsingFlagError` is printed to stderr by `executeOrQuit` and the process exits with code 2:

```sh
./examples/paths/src/paths --dir work/input.txt --file work/input.txt --out work/result.txt
```

```text
Error parsing flag --dir from 'work/input.txt': DirPath: not a directory: <repo>/work/input.txt
```

Another rejection: `FreePath` refuses to overwrite an existing path (parent must exist, target must not):

```sh
./examples/paths/src/paths --dir work --file work/input.txt --out work/input.txt
```

```text
Error parsing flag --out from 'work/input.txt': FreePath: path already exists: <repo>/work/input.txt
```

Windows symlink caveat: `SymPath` validates symlinks, but creating symlinks on Windows may require Developer Mode or administrator privileges. The happy path above omits `--link`, so it works the same on Linux, macOS, and Windows.

## What to look at

- `var ...` + `addFlag` in `src/paths.nim`: flag variables live in the same scope as `executeOrQuit`, which satisfies the "variable lifetime" rule (addFlag stores an address).
- `fromString` for path types (`src/pathutils.nim`): a relative value is resolved with `absolutePath()` against the current directory, then the kind is checked once at parse time.
- `DirPath`/`FilePath` reject symlinks, while `SymPath` requires one (even a broken symlink). This makes the symlink policy explicit instead of silently following links.
- `FreePath` requires an existing parent directory but rejects an existing target, so an output path cannot accidentally overwrite a file or directory.
- `executeOrQuit()` turns `ParsingFlagError` into a stderr message and a non-zero exit code (2 for usage/parse errors).

## Docs

See the main README section "Path flag types" (`README.md`) for the full path-type reference. Future guide page: `docs/guide/path-flags.md`.
