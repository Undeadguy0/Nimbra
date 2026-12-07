# Declarative commands

`defineCommand` turns a procedure signature into a command tree. This is the
Cligen-like style: flags and positionals come from the parameters, and the body
becomes the run handler.

```nim
import nimbra

proc greet(
    name {.short: 'n', help: "who to greet".}: string,
    times: int = 1,
    loud: bool,
    args: seq[string],
) {.help: "say hello".} =
  for _ in 1 .. times:
    echo (if loud: "HELLO, " else: "Hello, "), name

when isMainModule:
  # `name` without a default is a required flag, `loud` is a bool flag,
  # `args: seq[string]` are the positionals.
  defineCommand(greet, cmd)
  cmd.executeOrQuit()
```

```sh
$ greet --name Ann --times 2 --loud
HELLO, Ann
HELLO, Ann
```

## Parameter mapping

- A parameter without a default becomes a **required flag**
  (`name` above).
- A parameter with a default becomes an optional flag (`times = 1`).
- A `bool` parameter becomes a bool flag (`loud`).
- `args: seq[string]` collects the positional tail.
- `{.short: 'n'.}`, `{.sep: ','.}`, `{.help: "...".}`, and `{.argHint: "...".}`
  on a parameter map to the same-named `addFlag` arguments.
- `{.persistent.}` on a parameter makes the flag inherited by children added
  later.

The command value returned through `defineCommand(proc, name)` is a normal
`Command`. You can adjust rules that a signature cannot express, such as
`cmd.argLimit = atLeast(1)`.

## Pragmas on the procedure

| Pragma | Effect |
|--------|--------|
| `{.help: "...".}` | Command help text. |
| `{.aliases: ["s", "srv"].}` or `{.aliases: "s".}` | Command aliases. An empty string or a duplicate is a compile error. The aliases are passed to `newCommand` and work in `Commands:` and in lookup. |
| `{.epilog: "...".}` | Verbatim text at the end of help (environment, exit codes). |
| `{.argsHint: "<port>".}` | Positionals in the Usage line. |
| `{.hidden.}` | Leave the command out of help and completion. Parsing and lookup still accept the name. |
| `{.deprecated: "use new".}` | Warning text; also hides the command from help and completion. An empty message is a compile error. Using the command prints `Command "name" is deprecated: use new` to `root.err`, once per launch. |

The same `hidden` and `deprecated` pragmas work on a flag parameter. A deprecated
flag warns `Flag --name is deprecated: use new` once per `parse`.

## Return values

- `Result[T, E]` for any `T` raises `Err` through `toCliError`. The success value
  is discarded. `Result[void, E]` is unchanged. `Result[int, E]` does **not**
  become the exit code; only a plain `int` does.
- A plain `int` return value is the exit code. Read it with `executeCode` /
  `tryExecuteCode`; `execute` discards it.
- An async procedure is a compile error. Set an async handler with `setRun`
  after `defineCommand`.

## Full example: a calculator

Source: [`examples/simple_calc`](../../examples/simple_calc/README.md).

```nim
import std/parseutils
import nimbra

type
  OperationType = enum
    ## Enum flag values are parsed by name via `fromString(OperationType, raw)`,
    ## so `Add|Min|Mul` are accepted and shown in help automatically.
    Add
    Min
    Mul

  BadNumberError = object of CliError
    ## A domain parse error derived from `CliError` so Nimbra reports it as a
    ## normal CLI failure (message to stderr, non-zero exit) instead of crashing.

proc calc(operation {.short: 'o', help: "operation to apply".}: OperationType,
          args: seq[string]) =
  var accum =
    case operation
    of Add: 0.0
    of Min: 0.0
    of Mul: 1.0

  for arg in args:
    var val = 0.0
    # Parse the whole token: "12abc" must fail, not silently become 12.
    if arg.len == 0 or parseFloat(arg, val) != arg.len:
      raise newException(BadNumberError, arg & " cannot be parsed into float")
    case operation
    of Add: accum += val
    of Min: accum -= val
    of Mul: accum *= val

  echo $accum

when isMainModule:
  # Keep the Command value so we can tighten rules the signature cannot express.
  defineCommand(calc, mainCmd)
  mainCmd.argLimit = atLeast(1)
  mainCmd.executeOrQuit()
```

```sh
$ ./examples/simple_calc/src/simple_calc -o Add 1 2.5
3.5
$ ./examples/simple_calc/src/simple_calc -o Add 12abc
12abc cannot be parsed into float
$ echo $?
1
$ ./examples/simple_calc/src/simple_calc --help
Usage:
  calc [flags]

Flags:
  -o, --operation <Add|Min|Mul>  operation to apply (required)
  -h, --help                     show this help
```

`operation` has no default, so `defineCommand` makes `-o/--operation` required.
Enum values are parsed by name and rendered in help as `<Add|Min|Mul>`. The
custom `BadNumberError` derives from `CliError`, so `executeOrQuit` prints it to
stderr and exits 1 instead of showing a Nim stack trace.

## See also

- [Commands and flags](commands.md).
- [Error handling](error-handling.md).
- [Help and version](help-and-version.md).
- [Example: simple_calc](../../examples/simple_calc/README.md).
