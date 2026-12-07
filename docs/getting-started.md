# Getting started

## Requirements

Nimbra requires Nim 2.2.10 or newer and the
[`results`](https://github.com/arnetheduck/nim-results) package.

```sh
nimble install nimbra
```

`nimble` installs `results` automatically. For a plain `nim c` build without
`nimble`, install it once:

```sh
nimble install results
```

## A first command

Create `hello.nim`:

```nim
import std/options
import std/strutils
import nimbra

# Top-level so the address stored by addFlag stays valid until executeOrQuit.
var loud = false

let cmd = newCommand("hello", help = "Print a greeting.")
cmd.addFlag("loud", loud, short = some('l'), help = "Uppercase the greeting.")
cmd.argLimit = atMost(1)

cmd.setRun proc(args: seq[string]) =
  let name = if args.len == 0: "world" else: args[0]
  let message = "Hello, " & name & "!"
  echo(if loud: message.toUpperAscii() else: message)

when isMainModule:
  cmd.executeOrQuit()
```

Build and run it:

```sh
nim c hello.nim
./hello Ann
./hello -l Ann
```

```text
Hello, Ann!
HELLO, ANN!
```

`--path` is only needed when Nimbra is not installed through `nimble`. Inside
the Nimbra repository, build examples with `nim c --path:src` so the local
sources win over an installed copy.

## What just happened

- `newCommand` creates the command tree. `help` is the one-line description
  shown in the parent's command list and in `--help`.
- `addFlag` registers `--loud` with the short form `-l` and stores parsed values
  directly in `loud`.
- `argLimit = atMost(1)` allows zero or one positional argument. More than one
  is a usage error, reported before the handler runs.
- `setRun` is the handler. It only reads already-parsed values.
- `executeOrQuit()` is the single exit point: it parses, runs hooks and the
  handler, prints a CLI error to stderr, and exits with the right code.

## Next steps

- Walk through the same program line by line in [Hello, world](guide/hello.md).
- Learn the explicit API in [Commands and flags](guide/commands.md).
- Prefer a function signature over manual registration? Read
  [Declarative commands](guide/define-command.md).
- Run the full set of runnable programs in the
  [examples gallery](../examples/README.md).

## See also

- [Documentation index](README.md).
- [Examples gallery](../examples/README.md).
- [API reference](https://undeadguy0.github.io/Nimbra/).
