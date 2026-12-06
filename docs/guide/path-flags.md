# Path flags

Nimbra ships four path-typed flags. Each one validates the value during parsing
and resolves a relative path to an absolute one, so the handler receives a
checked `Path` instead of a raw string.

Source: [`examples/paths`](../../examples/paths/README.md).

| Type | Valid when | Typical use |
|------|------------|-------------|
| `DirPath` | the path exists and is a directory; a symlink is rejected | input directory |
| `FilePath` | the path exists and is a regular file; a symlink is rejected | input file |
| `SymPath` | the path is a symlink, even a broken one | explicit symlink input |
| `FreePath` | the parent directory exists and the target does not | output that must not overwrite |

## Validation

`fromString` for a path type:

1. Converts the value to `Path`.
2. Resolves a relative value against the current directory with
   `absolutePath()`.
3. Checks the kind once, at parse time.
4. Raises `ParsingFlagError` with a specific message when the check fails.

```nim
# excerpt
var
  dir: DirPath
  file: FilePath
  link: Option[SymPath]
  outPath: FreePath

app.addFlag("dir", dir, required = true)
app.addFlag("file", file, required = true)
app.addFlag("link", link)
app.addFlag("out", outPath, required = true)
```

Because the check happens while parsing, the handler never sees an invalid path.
`executeOrQuit` prints the `ParsingFlagError` to stderr and exits 2.

```text
$ ./examples/paths/src/paths --dir work/input.txt --file work/input.txt --out work/result.txt
Error parsing flag --dir from 'work/input.txt': DirPath: not a directory: <repo>/work/input.txt
```

## Symlink policy

`DirPath` and `FilePath` reject symlinks instead of silently following them.
`SymPath` requires a symlink, even a broken one. This makes the policy explicit:
a command that accepts a symlink says so in its type.

Creating symlinks on Windows may require Developer Mode or administrator
privileges. Examples and tests that need one skip that assertion when creation
fails.

## `FreePath`

`FreePath` is for an output path:

- the parent directory must already exist;
- the target must not exist yet, whether as a file, directory, or symlink.

That prevents an output flag from accidentally overwriting an existing entry.

```text
$ ./examples/paths/src/paths --dir work --file work/input.txt --out work/input.txt
Error parsing flag --out from 'work/input.txt': FreePath: path already exists: <repo>/work/input.txt
```

## Conversion and printing

- `toPath(p)` returns the underlying `std/paths.Path`.
- `$p` returns the string form.
- `PathWrap` is the union `FreePath | DirPath | FilePath | SymPath`.

## Completion

Path types provide automatic completion directives:

| Type | Directives |
|------|------------|
| `DirPath` | `{cdFilterDirs}` |
| `FilePath` | `{cdFilterFiles}` |
| `SymPath` | `{cdFilterFiles}` |
| `FreePath` | `{cdNoFileComp}` |

`setValidArgs(DirPath)` / `setValidArgs(FilePath)` use the same directives. See
[Completion](completion.md).

## Build and run

```sh
nim c --path:src examples/paths/src/paths.nim

mkdir -p work
printf 'hello\n' > work/input.txt
./examples/paths/src/paths --dir work --file work/input.txt --out work/result.txt
```

```text
dir:  <repo>/work
file: <repo>/work/input.txt
link: (none)
out:  <repo>/work/result.txt
```

The absolute prefix depends on the current directory; `<repo>` stands for it.

## See also

- [Commands and flags](commands.md).
- [Completion](completion.md).
- [Example source](../../examples/paths/src/paths.nim).
- [Path utilities source](../../src/pathutils.nim).
