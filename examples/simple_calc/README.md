# simple_calc

A small canonical `defineCommand` example: a procedure signature becomes a CLI command with a required enum flag, positional number arguments, a custom `CliError`, and a single `executeOrQuit` exit point.

## Build

From the repository root:

```sh
nim c --path:src examples/simple_calc/src/simple_calc.nim
```

## Run

The samples use POSIX shell syntax; in Windows PowerShell check `$LASTEXITCODE` instead of `$?`.

```sh
# 1) Computes a result (Add 1 + 2.5)
$ ./examples/simple_calc/src/simple_calc -o Add 1 2.5
3.5

# 2) Reports errors on stderr with a non-zero exit
$ ./examples/simple_calc/src/simple_calc --nope 1
Error parsing flag --nope from '--nope': unknown flag
$ echo $?
2

$ ./examples/simple_calc/src/simple_calc 1
Missing required flag --operation: flag not present
$ echo $?
2

# 3) Rejects a number with trailing junk (whole-token parse)
$ ./examples/simple_calc/src/simple_calc -o Add 12abc
12abc cannot be parsed into float
$ echo $?
1

# 4) Takes negative numbers and a flag after positionals
$ ./examples/simple_calc/src/simple_calc 1 -2.5 -o Add
-1.5

# 5) Automatic --help
$ ./examples/simple_calc/src/simple_calc --help
Usage:
  calc [flags]

Flags:
  -o, --operation <Add|Min|Mul>  operation to apply (required)
  -h, --help                     show this help
```

## What to look at

- `proc calc(...)` signature: `operation` has no default, so `defineCommand` makes `-o/--operation` required; `{.short: 'o'.}` and `{.help: ...}` are parameter pragmas read at compile time.
- `OperationType` enum: nimbra parses enum values by name via `fromString`, so the allowed values appear in help as `<Add|Min|Mul>` with no manual parser.
- `args: seq[string]` plus `mainCmd.argLimit = atLeast(1)`: positionals are collected into `args`, and `argLimit` enforces "at least one number".
- `BadNumberError = object of CliError` and the `parseFloat` whole-token check: domain validation raises a typed CLI error; `12abc` is rejected instead of being read as `12`.
- `mainCmd.executeOrQuit()`: the only quit point. It parses, runs the command, writes CLI errors to stderr, and exits with the command's code.

## Docs

- `docs/guide/` (guide pages planned) and the "Cligen-like: `defineCommand`" section in the main `README.md`.
