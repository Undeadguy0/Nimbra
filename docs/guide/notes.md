# Notes: flags in practice

`examples/notes` is a small JSON-backed notes CLI. It shows how persistent
flags, list flags, `changed()`, aliases, and custom `CliError` subtypes fit
together in a real command tree.

Source: [`examples/notes`](../../examples/notes/README.md).

## Persistent root flag

```nim
# excerpt
var dataPath = "notes.json"

let root = newCommand("notes", help = "tiny JSON-backed notes")
# Persistent: the flag is registered on root but copied to subcommands added
# afterwards, so `notes add --data ...` and `notes --data ... add` both work.
root.addFlag("data", dataPath, default = some("notes.json"), persistent = true,
             help = "path to the JSON data file")
```

`persistent = true` copies the flag to children added **after** registration.
The child sees the same variable, so `--data` before or after the subcommand
writes to the same place.

## List flag and `changed()`

```nim
# excerpt
var tags: seq[string]

let addCmd = newCommand("add", help = "add a note", aliases = @["a"])
addCmd.addFlag("tag", tags, sep = some(','), help = "tags (comma-separated)")
addCmd.setRun proc(args: seq[string]) =
  let noteTags = if lastParsed.changed("tag"): tags else: @["untagged"]
  echo "tags: ", $noteTags
```

- `--tag=work,home` is split on `,`; empty segments are skipped.
- Repeated `--tag` mentions append within one parse. The next parse replaces.
- `changed("tag")` answers "was the flag written?" rather than "is the list
  non-empty?" That distinction matters for `--tag=`: with `sep`, it clears the
  list, but the flag was still given, so the handler keeps an empty list instead
  of applying the `["untagged"]` default.

The example calls `root.parse(...)` once to capture the `Parsed` value before
`executeOrQuit()` parses the same argv again. Both runs see the same tokens, so
the marks are identical. See [Parsing rules](parsing.md).

## Custom errors and exit codes

```nim
# excerpt
type
  NoteNotFoundError = object of CliError   # unknown note id
  InvalidNoteIdError = object of CliError  # bad note id syntax

proc newInvalidNoteIdError(raw: string): ref InvalidNoteIdError =
  # Usage error (bad syntax): exit code 2.
  (ref InvalidNoteIdError)(msg: "invalid note id: " & raw, code: 2)

proc remove(args: seq[string]) =
  var id = 0
  if args[0].len == 0 or parseInt(args[0], id) != args[0].len:
    raise newInvalidNoteIdError(args[0])
```

- Bad syntax (`remove abc`) is a **usage error**: exit code 2.
- A valid numeric id that does not exist (`remove 999`) is a **domain error**:
  exit code 1 via `NoteNotFoundError`.
- Both derive from `CliError`, so `executeOrQuit()` prints the message to stderr
  and exits with the right code. A bare `ValueError` would escape as an
  unhandled exception instead.

## Build and run

```sh
nim c --path:src examples/notes/src/notes.nim
./examples/notes/src/notes --data examples/notes/notes.json add --tag=work,home "buy milk"
./examples/notes/src/notes --data examples/notes/notes.json add "call mom"
./examples/notes/src/notes --data examples/notes/notes.json add --tag= "quiet note"
./examples/notes/src/notes --data examples/notes/notes.json ls
./examples/notes/src/notes --data examples/notes/notes.json rm 2
```

```text
added 1: buy milk ["work","home"]
added 2: call mom ["untagged"]
added 3: quiet note []
1: buy milk ["work","home"]
2: call mom ["untagged"]
3: quiet note []
removed 2
```

`examples/notes/notes.json` is gitignored. The first `add` creates it; delete it
to reset the example.

## See also

- [Commands and flags](commands.md).
- [Parsing rules](parsing.md).
- [Error handling](error-handling.md).
- [Example source](../../examples/notes/src/notes.nim).
