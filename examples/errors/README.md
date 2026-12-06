# Error handling

This example shows how Nimbra reports failures: handlers can raise a `CliError` subtype, return a `Result` that Nimbra maps through `toCliError`, or return an `int` exit code. It also shows `tryExecute`/`tryExecuteCode` for observing failures without quitting, while `executeOrQuit()` remains the only process boundary.

## Build and run

From the repository root:

```sh
nim c --path:src examples/errors/src/errors.nim

./examples/errors/src/errors raise
./examples/errors/src/errors result
./examples/errors/src/errors code
./examples/errors/src/errors nope
./examples/errors/src/errors try
```

The samples use POSIX shell syntax; in Windows PowerShell check `$LASTEXITCODE` instead of `$?`.

## Cases

| Command | stdout | stderr | exit code | Meaning |
| --- | --- | --- | --- | --- |
| `./examples/errors/src/errors raise` | *(empty)* | `boom: raised as an exception` | `1` | Custom `CliError` subtype raised by handler; CLI error default is 1 |
| `./examples/errors/src/errors result` | *(empty)* | `boom: returned as Result.err` | `1` | `Result[int, string]` handler returned `err`; `setRun` maps it via `toCliError` |
| `./examples/errors/src/errors code` | *(empty)* | *(empty)* | `7` | Int handler completed and requested exit code 7 |
| `./examples/errors/src/errors nope` | *(empty)* | `unknown command 'nope' for 'errors'; available: raise, result, code, try; did you mean: code?` | `2` | Usage/parsing error (unknown command) |
| `./examples/errors/src/errors try` | `tryExecute err: caught by tryExecute`<br>`tryExecute exitCode: 1`<br>`tryExecuteCode ok: 7`<br>`usage exitCode: 2` | *(empty)* | `0` | `tryExecute`/`tryExecuteCode` captured failures without quitting |

## Sample output

```text
$ ./examples/errors/src/errors raise
boom: raised as an exception
$ echo $?
1

$ ./examples/errors/src/errors result
boom: returned as Result.err
$ echo $?
1

$ ./examples/errors/src/errors code
$ echo $?
7

$ ./examples/errors/src/errors nope
unknown command 'nope' for 'errors'; available: raise, result, code, try; did you mean: code?
$ echo $?
2

$ ./examples/errors/src/errors try
tryExecute err: caught by tryExecute
tryExecute exitCode: 1
tryExecuteCode ok: 7
usage exitCode: 2
$ echo $?
0
```

(For the error cases above, the message is written to stderr; the shell prompt shows the exit code.)

## What to look at

- `AppError` is a custom `CliError` subtype: raising it keeps failure structured (`msg`/`code`) while still flowing through Nimbra's CLI error path.
- The `result` handler returns `Result[int, string]`; the explicit `setRun` Result overload converts `Err` with `toCliError` instead of requiring a manual raise.
- The `code` handler returns `int`: a non-zero value becomes the process exit code, but it is not an error message.
- The `try` handler uses `tryExecute`/`tryExecuteCode` to inspect `CliError` and handler codes as values; no `quit` happens there.
- `main` ends with `executeOrQuit()` only. That is the single boundary that prints CLI errors and exits with the chosen code.

Docs: see `docs/guide/error-handling.md` (planned) and the "Errors" section in the main `README.md`.
