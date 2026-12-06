# Commands and flags

The explicit API builds a command tree by hand. It is the Cobra-like style: you
create `Command` objects, register flags, and attach a run handler.

## Core types

Everything is built on three types:

- **`Command`** — a node in the tree. A command may have child commands, flags,
  help text, aliases, hooks, and a run handler.
- **`Flag`** — one command-line flag. It has a long name, optional aliases and a
  short name, an optional default, a `required` flag, and can be `persistent`
  (inherited by children added later).
- **`ArgLimit`** — the allowed number of positional arguments.

## Building a tree

```nim
import std/options
import nimbra

# Flag variables outlive `execute`: here they are globals.
var
  verbose = false
  port = 8080

let root = newCommand("app", help = "demo application")
root.addFlag("verbose", verbose, short = some('v'), persistent = true,
             help = "talk more")

let serve = newCommand("serve", help = "start the server", aliases = @["s"])
serve.addFlag("port", port, short = some('p'), default = some(8080),
              help = "port to listen on")
serve.argLimit = atMost(1)
serve.setRun proc(args: seq[string]) =
  echo "serving on ", port, (if verbose: " (verbose)" else: "")
root.add serve

when isMainModule:
  # A CLI error: message on stderr, exit code 1.
  root.executeOrQuit()
```

```sh
$ app -v serve -p 9000
serving on 9000 (verbose)
$ app s cfg.toml --port=1
serving on 1
$ app bogus
unknown command 'bogus' for 'app'; available: serve
```

`newCommand` accepts:

| Parameter | Meaning |
|-----------|---------|
| `name` | The command name used in argv. An empty name is allowed only for the root. |
| `help` | Description. The first line is shown in the parent's command list. |
| `aliases` | Extra names accepted in argv. Aliases also appear in lookup and completion. |
| `hidden` | Leave the command out of help and completion. It still runs when named. |
| `deprecated` | Warning text. A non-empty value also hides the command from help and completion. |

Add a child with `root.add child` (or `root.add(child)`).

## Flags

There are three `addFlag` overloads. All of them store the **address** of the
output variable and write into it during parsing.

### Scalar flags

```nim
# excerpt
var port = 8080
cmd.addFlag("port", port,
            default = some(8080),
            required = false,
            short = some('p'),
            help = "port to listen on",
            persistent = false,
            hidden = false,
            deprecated = "")
```

- The last mention in one parse wins.
- Without `required` and without an explicit default, an absent flag leaves the
  variable untouched.
- `required = true` raises `MissingFlagError` (exit code 2) when the flag is
  absent.
- `default = some(value)` writes the default when the flag is absent.
- A bool flag takes no value (`-v` means true) but accepts `--verbose=false`.
- A string flag accepts `--name=` as an explicit empty string. For other types,
  an empty value falls back to the default or raises a parse error.

### List flags

```nim
# excerpt
var tags: seq[string]
cmd.addFlag("tag", tags, sep = some(','), help = "tags")
```

- The first mention in one parse replaces the current value and drops the
  default. Later mentions in the same parse append.
- Nothing accumulates between `parse` calls.
- Without `sep`, each mention is one element, and an empty value stores `""`.
- With `sep`, the value is split (`--only a,b`), empty segments are skipped, and
  an empty value clears the list on the first mention.
- A parse error leaves the variable unchanged. `ParsingFlagError.raw` carries the
  failing segment, not the whole token.

`examples/notes` shows list flags, separators, and `changed()` together. See
[Notes: flags in practice](notes.md).

### Optional flags

```nim
# excerpt
var level: Option[int]
cmd.addFlag("level", level, help = "optional level")
```

The third overload stores `some(value)` when the flag is present and `none(T)`
otherwise.

### Persistent flags

`persistent = true` copies the flag to every child added **after** the
registration. A persistent flag works before the subcommand (`app -v serve`) and
after it (`app serve -v`).

## Positional arguments

`argLimit` controls how many positionals the handler may receive:

| Constructor | Accepts |
|-------------|---------|
| `noArgs()` | exactly 0 |
| `exact(n)` | exactly `n` |
| `atLeast(n)` | `n` or more |
| `atMost(n)` | 0 to `n` |
| `between(a, b)` | `a` to `b` |

The default is "any number" (`min = 0`, no upper bound). The check runs after
parsing and before the handler. A mismatch raises `ArgCountError` (exit code 2).
Use `argsHint` to show positionals in the usage line:

```nim
# excerpt
let cmd = newCommand("set", help = "activate a preset", argsHint = "<preset>")
```

## Run handlers

`setRun` has five overloads and one command has one run handler; setting a new
one clears the previous sync or async handler.

| Handler | Return | Execute with |
|---------|--------|--------------|
| `proc(args: seq[string])` | nothing | `execute`, `executeCode`, `executeAsync` |
| `proc(args: seq[string]): int` | exit code | `executeCode`, `tryExecuteCode`, `executeOrQuit` |
| `proc(args: seq[string]): Result[T, E]` | `Err` raises | any executor |
| `proc(args: seq[string]): Future[void]` | async | `executeAsync` only |
| `proc(args: seq[string]): Future[int]` | async code | `executeAsync` only |

An async handler requires `executeAsync`; `execute` and `executeCode` raise
`CliSettingError` (`async run handler requires executeAsync`) instead of calling
`waitFor`. See [Hooks and async](hooks-and-async.md).

A command with no `setRun` prints its help and exits 0. That applies to a leaf
always, and to a parent with subcommands only when it receives no positionals.
Required flags of such a command are not checked and its hooks do not run.

## Executing

| Call | On success | On `CliError` |
|------|-----------|---------------|
| `execute()` | returns normally | raises |
| `executeCode()` | returns the handler's `int` | raises |
| `executeAsync()` | returns normally | raises |
| `tryExecute()` | `ok()` | returns `err` |
| `tryExecuteCode()` | `ok(code)` | returns `err` |
| `tryExecuteAsync()` | `ok()` | returns `err` |
| `executeOrQuit()` | returns or exits with the handler's code | prints to stderr and exits |

`executeOrQuit(prefix = "")` prints `prefix & $err` to `root.err` and exits with
`exitCode(err)`. `root.silenceErrors = true` keeps the exit code but skips the
message. See [Error handling](error-handling.md).

## Flag variable lifetime

`addFlag` and `defineCommand` store the **address** of the variable. The variable
must stay alive until the last `parse` / `execute` of the tree: use a global, or
a local of the same procedure that calls `execute`.

```nim
# excerpt
# Correct: the variable outlives execute.
var verbose = false
let app = newCommand("app")
app.addFlag("verbose", verbose)
app.executeOrQuit()
```

Do not build the tree in a helper that returns the `Command` while the flag
variables are its locals. After the helper returns, parsing writes through a
dangling pointer.

## See also

- [Parsing rules](parsing.md).
- [Help and version](help-and-version.md).
- [Error handling](error-handling.md).
- [Notes: flags in practice](notes.md).
- [Example: hello](../../examples/hello/README.md).
