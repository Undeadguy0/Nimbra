![Nimbra logo](Nimbra_logo.jpg)

# Nimbra

[English](README.md) | [Русский](README.ru.md)

Nimbra builds command-line applications in Nim. It is inspired by
[Cobra](https://github.com/spf13/cobra) and
[Cligen](https://github.com/c-blake/cligen): a command tree, POSIX-style flags,
lifecycle hooks, shell completion, and two ways to declare a command —
explicitly with `newCommand` or declaratively with `defineCommand`.

## Features

- Nested commands, aliases, and persistent (inherited) flags.
- POSIX-style parsing: interspersed flags, short clusters, `--`, `--name=value`.
- Automatic `--help` and `--version` with `Flags:` / `Global Flags:` sections.
- Lifecycle hooks: local and persistent, sync and async.
- Errors through exceptions or `Result`, with consistent exit codes.
- Dynamic shell completion for bash, zsh, fish, PowerShell, and Nushell.
- Typed path flags: `DirPath`, `FilePath`, `SymPath`, `FreePath`.

## Install

```sh
nimble install nimbra
```

Requires Nim 2.2.10 or newer. `nimble` installs the `results` dependency
automatically. For a plain `nim c` build, add Nimbra's `src` directory to the
search path (`--path:<nimbra>/src`).

## Quick start

```nim
import std/options
import nimbra

var loud = false

let app = newCommand("greet", help = "print a greeting")
app.addFlag("loud", loud, short = some('l'), help = "uppercase the name")
app.argLimit = atMost(1)

app.setRun proc(args: seq[string]) =
  let who = if args.len == 0: "world" else: args[0]
  echo (if loud: "HELLO, " else: "Hello, "), who

when isMainModule:
  app.executeOrQuit()
```

```sh
nimble install nimbra
nim c app.nim
./app --loud Ann
HELLO, ANN
```

`executeOrQuit()` is the single process boundary: it parses argv, runs hooks and
the handler, prints CLI errors to stderr, and exits with the right code.

## Documentation

Full guides and the API reference live in [`docs/`](docs/README.md):

- [Getting started](docs/getting-started.md)
- [Commands and flags](docs/guide/commands.md)
- [Parsing rules](docs/guide/parsing.md)
- [Declarative commands](docs/guide/define-command.md)
- [Error handling](docs/guide/error-handling.md)
- [Hooks and async](docs/guide/hooks-and-async.md)
- [Completion](docs/guide/completion.md)
- [API reference](https://undeadguy0.github.io/Nimbra/) (generated from source)

## Examples

[`examples/`](examples/README.md) contains eight runnable programs that cover the
public API: `hello`, `notes`, `complete`, `errors`, `hooks_async`, `paths`,
`config`, and `simple_calc`.

```sh
nimble examples
```

## Project

- [Repository layout](docs/project/structure.md)
- [Roadmap](docs/project/roadmap.md)
- [Contributing](docs/project/contributing.md)

## License

MIT. See [LICENSE](LICENSE).
