# Error handling

Nimbra reports every expected failure as a `CliError` descendant. A handler may
raise one, return a `Result`, or return an `int` exit code. Only
`executeOrQuit()` prints and quits; `execute` and `tryExecute` leave the process
boundary to the caller.

Source: [`examples/errors`](../../examples/errors/README.md).

## Four ways to execute

| Call | On success | On `CliError` |
|------|-----------|---------------|
| `execute()` | returns normally | raises |
| `executeCode()` | returns the handler's `int` | raises |
| `executeAsync()` | returns normally | raises |
| `tryExecute()` | `ok()` | returns `err` |
| `tryExecuteCode()` | `ok(code)` | returns `err` |
| `tryExecuteAsync()` | `ok()` | returns `err` |
| `executeOrQuit()` | returns or exits with the handler's code | prints to stderr and exits |

- `execute` raises a `CliError` descendant and neither prints nor exits.
- `tryExecute` returns `Result[void, ref CliError]`; other exceptions are not
  caught.
- `executeOrQuit(prefix = "")` prints `prefix & $err` to `root.err` (stderr by
  default) and exits with `exitCode(err)`; if an `int` handler returned a
  non-zero code, it exits with that code.
- `root.silenceErrors = true` skips the text and keeps the code.

## Output streams

- Help and version are written to `root.out` (stdout by default).
- Errors are written to `root.err` (stderr by default).
- Only the root passed to `execute*` is used: a child's `out` / `err` is ignored.
- The library does not close these files.

`printError(err, prefix, file)` writes the same line and returns the exit code
without quitting. `gracefulHandle` calls it and then quits.

## Exit codes

- `err.code` when set: `newCliError("unknown preset", 3)`, or assign `code` on
  your own `CliError` subtype.
- Otherwise 2 for usage errors: `ParsingFlagError`, `MissingFlagError`,
  `UnknownCommandError`, `ArgCountError`.
- Otherwise 1 for everything else.

A run handler may return `int`:

```nim
# excerpt
let cmd = newCommand("code")
cmd.setRun proc(args: seq[string]): int =
  7
```

Read the code with `executeCode` / `tryExecuteCode`; `execute` discards it.
`executeOrQuit` exits with it and prints nothing.

## Raising a typed error

```nim
# excerpt
type AppError = object of CliError

raise (ref AppError)(msg: "boom: raised as an exception", code: 0)
```

With `code: 0`, `exitCode` falls back by kind: 1 for a domain error. A custom
subtype keeps failures structured (`msg` / `code`) and still flows through the
normal CLI path.

## Returning `Result`

`setRun` accepts `proc(args: seq[string]): Result[T, E]`. `Err` is converted
through `toCliError` and raised; a successful `T` is discarded. `Result[int, E]`
does **not** become the exit code; only a plain `int` does.

```nim
# excerpt
import results

cmd.setRun proc(args: seq[string]): Result[int, string] =
  err("boom: returned as Result.err")
```

`executeOrQuit` prints `boom: returned as Result.err` and exits 1.

## Observing failures without quitting

```nim
# excerpt
let probe = newCommand("probe")
probe.setRun proc(args: seq[string]) =
  raise (ref AppError)(msg: "caught by tryExecute", code: 0)

let r = probe.tryExecute(@[])
if r.isErr:
  echo "tryExecute err: ", r.error.msg
  echo "tryExecute exitCode: ", exitCode(r.error)
```

`tryExecute` / `tryExecuteCode` never call `quit`. Use them in tests or when the
caller owns the process boundary.

## Parse errors from your own types

A `ValueError` raised by your own `fromString` becomes a `ParsingFlagError` for
that flag. That is why a bad enum or literal value is reported as a normal CLI
error with exit code 2, not as a crash.

## Example cases

| Command | stdout | stderr | Exit | Meaning |
|---------|--------|--------|------|---------|
| `errors raise` | *(empty)* | `boom: raised as an exception` | 1 | Custom `CliError` subtype raised by the handler |
| `errors result` | *(empty)* | `boom: returned as Result.err` | 1 | `Result[int, string]` handler returned `err` |
| `errors code` | *(empty)* | *(empty)* | 7 | `int` handler requested exit code 7 |
| `errors nope` | *(empty)* | `unknown command 'nope' ...` | 2 | Usage error with suggestions |
| `errors try` | four lines | *(empty)* | 0 | `tryExecute*` captured failures as values |

Run them after building the example:

```sh
nim c --path:src examples/errors/src/errors.nim
./examples/errors/src/errors raise
./examples/errors/src/errors result
./examples/errors/src/errors code
./examples/errors/src/errors nope
./examples/errors/src/errors try
```

## See also

- [Parsing rules](parsing.md) — unknown names and suggestions.
- [Commands and flags](commands.md) — `execute*` methods.
- [Hooks and async](hooks-and-async.md) — error priority between hooks.
- [Example source](../../examples/errors/src/errors.nim).
