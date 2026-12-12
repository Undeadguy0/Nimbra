# Nimbra documentation

Nimbra is a library for building CLI applications in Nim, inspired by
[Cobra](https://github.com/spf13/cobra) and
[Cligen](https://github.com/c-blake/cligen). It provides a command tree,
a POSIX-style flag parser, lifecycle hooks, shell completion, and two ways to
declare a command: explicitly with `newCommand`, or declaratively with the
`defineCommand` macro.

Русская версия: [docs/ru](ru/README.md).

## Start here

- [Getting started](getting-started.md) — install the package, build the first
  command, and run it.
- [Examples](../examples/README.md) — eight small programs that cover the public
  API end to end.
- [API reference](https://undeadguy0.github.io/Nimbra/) — generated from the
  source doc comments by `nim doc` on every push to `master`.

## Guides

| Page | What it covers |
|------|----------------|
| [Hello, world](guide/hello.md) | The smallest useful command: flags, an optional positional argument, and help. |
| [Commands and flags](guide/commands.md) | The explicit API: `newCommand`, `add`, `addFlag`, `argLimit`, `setRun`, and flag variable lifetime. |
| [Parsing rules](guide/parsing.md) | How argv is split into commands, flags, and positionals; list flags; `changed()`. |
| [Declarative commands](guide/define-command.md) | `defineCommand`, pragmas, and `Result` / `int` returns. |
| [Help and version](guide/help-and-version.md) | Automatic `-h` / `-V`, sections, hidden and deprecated entries. |
| [Error handling](guide/error-handling.md) | Exceptions, `Result`, exit codes, `tryExecute*`, and one `executeOrQuit()` boundary. |
| [Hooks and async](guide/hooks-and-async.md) | Hook order, persistent hooks, async run handlers, and `executeAsync`. |
| [Completion](guide/completion.md) | `validArgs`, `validArgsFunction`, `setFlagCompletion`, `Literal`/`Choice`, directives, and shell scripts. |
| [Path flags](guide/path-flags.md) | `DirPath`, `FilePath`, `SymPath`, and `FreePath`. |
| [Configuration pattern](guide/config-pattern.md) | Loading defaults from JSON before flags are registered. |

## Project

- [Repository layout](project/structure.md) — modules, tests, examples, and CI.
- [Roadmap](project/roadmap.md) — what is done and what is planned.
- [Contributing](project/contributing.md) — build, test, and documentation rules.
- [Publishing to Nimble](project/publishing.md) — the registry entry, release
  tagging, and the submission steps.

## See also

- [README](../README.md) — the short project landing page.
- [Examples gallery](../examples/README.md).
- [API reference](https://undeadguy0.github.io/Nimbra/).
