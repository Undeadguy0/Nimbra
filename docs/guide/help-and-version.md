# Help and version

Help and version are built in. They are handled before flag values are read and
do not run hooks.

## `-h` / `--help`

- `-h` / `--help` work on every command with no declaration: the help of the
  selected command goes to stdout, exit code 0, no hooks run.
- Help is detected before any value is parsed, so it wins over required flags
  and over errors in other flags when the final value is true.
- A command's own `--help` disables only the long automatic flag; its own `-h`
  disables only the short one.

## `-V` / `--version`

Set `root.version = "1.2.3"` to enable `-V` / `--version` on the root. It prints
`<root name> 1.2.3`.

The split rule applies here too: a user `--version` leaves `-V` automatic, and a
user `-V` leaves `--version` automatic. On a subcommand, or on a root with no
version, an undeclared `--version` is an unknown flag.

## Commands without a run handler

A command with no `setRun` prints its help and exits 0:

- a leaf always;
- a parent with subcommands only when there are no positionals (`app`, `app mid`).

Required flags of that command are not checked and its hooks do not run.
`--help=false` does not cancel this help, because the command still does not run.
A parent with no `setRun` and an unknown positional still raises
`UnknownCommandError`.

## Command fields

| Field | Effect |
|-------|--------|
| `help` | Description. The first line goes into the parent's command list. |
| `argsHint` | Positionals in the Usage line, e.g. `<preset>`. |
| `epilog` | Verbatim text at the end of help (environment, exit codes). |
| `version` | Enables `-V` / `--version` on the root. |

## Hidden commands and flags

`newCommand(..., hidden = true)` and `addFlag(..., hidden = true)` leave the
command or flag out of help and completion.

- A hidden command still runs when named.
- A hidden flag still parses.
- `helpText(root, @["secret"])` returns the hidden command's help.
- If every child is hidden, the `Commands:` section is omitted.
- If every flag is hidden and the automatic help names are taken, the `Flags:`
  section is omitted.

## Deprecated commands and flags

`deprecated = "use new"` on `newCommand` or `addFlag` does the same hiding. A
non-empty string is the warning text.

- The warning is written to `root.err` when the command is selected:
  `Command "old" is deprecated: use new`, once per launch.
- For a flag it is written when the flag is parsed:
  `Flag --legacy is deprecated: use --new`, once per `parse`.
- An unused command or flag does not warn.
- `changed` still reports a deprecated flag.

## Help layout

Flag lines show the short name, long name with aliases, a `<hint>` (`argHint`,
e.g. `<int>`, `<Add|Min|Mul>` for enums, `<string,...>` for separated lists), the
help text, and `(required)` or `(default: X)`.

- Flags the command owns are printed under `Flags:`.
- Flags copied from ancestors are printed under `Global Flags:`.
- A section with no rows is omitted.
- `-h` / `--help` and `-V` / `--version` stay in `Flags:`.
- Inherited flags are ordered from the root toward the nearest parent, and within
  one owner in registration order.

```text
$ theme set --help
activate a preset

Usage:
  theme set [flags] <preset>

Flags:
      --only <string,...>  comma-separated parts
  -n, --dry-run            print what would happen
  -h, --help               show this help
```

A child with its own flag and a persistent flag from the root:

```text
Flags:
  -v, --verbose  detailed output
  -h, --help     show this help

Global Flags:
      --config <string>  config file
```

## Returning text without printing

`helpText(root, @["set"])`, `helpText(parsed)`, and `versionText(root)` return the
text without printing it.

## See also

- [Commands and flags](commands.md).
- [Parsing rules](parsing.md).
- [Completion](completion.md).
- [Error handling](error-handling.md).
