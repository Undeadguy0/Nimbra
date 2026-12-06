# Parsing rules

Nimbra parses argv with a POSIX-style parser. Commands come first, flags may be
interspersed with positionals, and `--` ends flag parsing.

## Commands and positionals

- Commands come first: `app mid leaf`. Flags known to the command reached so far
  may stand between command names, so a persistent root flag works before the
  subcommand: `app -v serve`. A local (non-persistent) parent flag is not
  accepted after descending.
- Command lookup stops at the first word that is not a subcommand. From there on,
  everything that is not a flag is a positional.
- Flags of the selected command may appear anywhere: before, after, and between
  positionals (`set pepel --dry-run`).
- A command that has subcommands but no `setRun` rejects positionals with
  `UnknownCommandError` (word, command, available subcommands).

## Flag syntax

- Long flags: `--name value` and `--name=value`. A bool flag takes a value only
  with `=` (`--verbose=false`).
- Short flags: `-p 80`, `-p80`, `-p=80`, clusters `-vx`, `-vp80`; a bool takes
  `-v=false`.
- `--` ends flags: everything after it is positional.
- `-h` / `--help` and `-V` / `--version` take `=`, work inside clusters, and
  `=false` turns them off. The last mention wins. A value that is not a bool is a
  usage error. A user flag with the same name disables the automatic flag only
  in that form: `--help` does not disable `-h`, and the reverse is true for both
  help and version. When the final help value is true, help wins over version,
  over required flags, and over errors in other flags.
- `-4`, `-1.5`, `-.5`, and `-1e3` are positionals unless the command has that
  digit as a short flag. A lone `-` is a positional.

## List flags

For `seq[T]` flags:

- The first mention in one parse replaces the current value and the default;
  later mentions in that parse append.
- The next `parse` / `execute` starts from replacement again.
- `--tag=` without `sep` stores one empty element.
- `--only=` with `sep` clears the list; empty segments are still skipped.
- A value that fails to parse leaves the variable unchanged.

## Empty values

`--name=` gives an explicit empty string for string flags (the default is not
used). For other types, an empty value keeps the old meaning: the default, or a
parse error.

## Which flags were set

`parse` remembers which flags were present. The marks live on that `Parsed`
value, not on `Command`. The next `parse` starts clean, and a parse that raises
does not return a `Parsed`.

Help and version short-circuit parsing before flag values are read. A `Parsed`
returned for help/version has no changed flags.

- `changed(name)` is true when the flag was written explicitly.
  `--verbose=false`, `--verbose=0`, `--verbose=no`, and `--verbose=off` all
  count. A default does not, and an absent flag does not.
- `name` is the long name or an alias. An unknown name raises `CliSettingError`.
- `changedNames` returns the canonical long names in registration order.
- A persistent flag set before the subcommand is marked on the selected command.
- `-h` / `--help` and `-V` / `--version` are not members of the flag set.
  `changed("help")` raises `CliSettingError`.

```nim
import std/options
import nimbra

var verbose = false
let app = newCommand("app")
app.addFlag("verbose", verbose, default = some(false), aliases = @["v"])
let parsed = app.parse(@["--verbose=false"])
echo parsed.changed("verbose")
echo parsed.changed("v")
echo parsed.changedNames()
```

```text
true
true
@["verbose"]
```

## Unknown names and suggestions

An unknown command and an unknown long flag append
`; did you mean: name, other?` when a visible name or alias is within
Levenshtein distance 2, or when the typed word has at least 2 characters and is
a prefix of a candidate. At most three names are suggested: closer first, then
registration order.

- A typo in an alias suggests the canonical command or `--flag`.
- A short unknown flag (`-z`) and a value that fails to parse get no hint.
- Hidden and deprecated names are not candidates.
- The same names are on `UnknownCommandError.suggestions` and
  `ParsingFlagError.suggestions`.
- `suggest` and `levenshtein` are public.
- The suffix is part of `$err`, so a message that used to end at the available
  list can now continue with the hint.

## See also

- [Commands and flags](commands.md).
- [Error handling](error-handling.md).
- [Notes: flags in practice](notes.md).
- [Help and version](help-and-version.md).
