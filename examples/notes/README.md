# Notes

A small persistent notes CLI that stores notes as JSON. It demonstrates a root
persistent `--data` flag, subcommand aliases, positional text, a `seq[string]`
tag flag with separator behavior, `changed()` to distinguish "no tags given"
from an explicit empty value, and a custom `CliError` subtype for missing ids.

## Build

From the repository root:

```sh
nim c --path:src examples/notes/src/notes.nim
```

## Run

Use a local, gitignored data file (for example `examples/notes/notes.json`).
The first `add` creates it; delete it to reset the example. When `--data` is
omitted, the example defaults to `notes.json` in the current directory.

```sh
./examples/notes/src/notes --data examples/notes/notes.json add --tag=work,home "buy milk"
./examples/notes/src/notes --data examples/notes/notes.json add "call mom"
./examples/notes/src/notes --data examples/notes/notes.json add --tag= "quiet note"
./examples/notes/src/notes --data examples/notes/notes.json ls
./examples/notes/src/notes --data examples/notes/notes.json rm 2
./examples/notes/src/notes --data examples/notes/notes.json list
./examples/notes/src/notes --data examples/notes/notes.json remove abc
./examples/notes/src/notes --data examples/notes/notes.json remove 999
```

Sample output:

```text
added 1: buy milk ["work","home"]
added 2: call mom ["untagged"]
added 3: quiet note []
1: buy milk ["work","home"]
2: call mom ["untagged"]
3: quiet note []
removed 2
1: buy milk ["work","home"]
3: quiet note []
invalid note id: abc
note not found: 999
```

(`remove abc` prints `invalid note id: abc` to stderr and exits with code 2.
`remove 999` prints `note not found: 999` to stderr and exits with code 1.)

## What to look at

- `--data` is registered as `persistent = true` on the root, so it is copied to
  subcommands added afterwards and works before or after the subcommand name.
- `--tag` is a `seq[string]` flag with `sep = some(',')`: one token like
  `work,home` is split, repeated `--tag` mentions append within one parse, and
  the next parse replaces again.
- `lastParsed.changed("tag")` distinguishes "no `--tag` given" (code applies
  `["untagged"]`) from an explicit cleared value like `--tag=` (changed is true,
  tags are empty).
- `InvalidNoteIdError` (exit code 2, usage error) is raised for bad id syntax;
  `NoteNotFoundError` (exit code 1, domain error) is raised when a valid numeric
  id does not exist. `executeOrQuit()` prints the message to stderr.
- `add` uses `argLimit = atLeast(1)` and joins positional args so the note text
  can be several words; `remove` uses `exact(1)`.

## Docs

See [Notes: flags in practice](../../docs/guide/notes.md),
[Parsing rules](../../docs/guide/parsing.md), and
[Error handling](../../docs/guide/error-handling.md).
