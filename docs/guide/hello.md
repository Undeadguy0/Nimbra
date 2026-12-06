# Hello, world

This is the smallest useful Nimbra program. It has one command, one bool flag,
one optional positional argument, and a default that belongs to the handler.

Source: [`examples/hello`](../../examples/hello/README.md).

```nim
import std/options
import std/strutils
import nimbra

# Top-level so the address stored by addFlag stays valid until executeOrQuit.
# A local in a builder proc would dangle after return (addFlag stores an address).
var loud = false

let cmd = newCommand("hello", help = "Print a greeting.")

# Bool flags take no value: `-l` / `--loud` means true, `--loud=false` is explicit.
cmd.addFlag("loud", loud, short = some('l'), help = "Uppercase the greeting.")

# atMost(1): zero args uses the default name; more than one is a usage error.
cmd.argLimit = atMost(1)

cmd.setRun proc(args: seq[string]) =
  # The default lives in run, not in parsing: absence is a valid user choice.
  let name = if args.len == 0: "world" else: args[0]
  let message = "Hello, " & name & "!"

  # The flag value was written into `loud` during parsing; run just reads it.
  echo(if loud: message.toUpperAscii() else: message)

when isMainModule:
  # Single quit point: prints CLI errors to stderr and exits with their code.
  cmd.executeOrQuit()
```

Build from the repository root:

```sh
nim c --path:src examples/hello/src/hello.nim
```

Run it:

```sh
./examples/hello/src/hello
./examples/hello/src/hello Ann
./examples/hello/src/hello -l Ann
./examples/hello/src/hello --loud=false Ann
```

```text
Hello, world!
Hello, Ann!
HELLO, ANN!
Hello, Ann!
```

## How it works

- `var loud` is declared at module scope. `addFlag` stores the **address** of
  the variable, not a copy, so it must outlive the last `parse`/`execute`.
  Declaring it inside a builder proc that returns the `Command` would leave a
  dangling pointer.
- `addFlag("loud", loud, short = some('l'), ...)` registers a bool flag. Bool
  flags take no value: `-l` and `--loud` mean true, and `--loud=false` is the
  explicit false form.
- `argLimit = atMost(1)` makes the name optional and rejects extra positionals
  with a usage error (exit code 2) before the handler runs.
- `setRun` owns the default `"world"` because "no argument" is a valid user
  choice, not missing parsed data.
- `executeOrQuit()` is the only place that maps a CLI error to stderr and an
  exit code.

## Help

```sh
./examples/hello/src/hello --help
```

```text
Print a greeting.

Usage:
  hello [flags]

Flags:
  -l, --loud  Uppercase the greeting.
  -h, --help  show this help
```

The `-h` / `--help` flag is automatic. See
[Help and version](help-and-version.md) for the full rules.

## See also

- [Getting started](../getting-started.md).
- [Commands and flags](commands.md).
- [Hello example source](../../examples/hello/src/hello.nim).
