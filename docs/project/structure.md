# Repository layout

```text
nimbra/
├── src/                    # Library source
│   ├── nimbra.nim          # Facade: re-exports the public API
│   ├── nimbra/             # Import paths: nimbra/choices and nimbra/commands/*
│   ├── choices.nim         # Literal, Choice, literalType, intoLiteral, renderName
│   ├── commands/           # Command engine and completion
│   ├── exceptions.nim      # CLI error hierarchy
│   ├── stdconv.nim         # Built-in fromString parsers
│   ├── pathutils.nim       # Path flag types
│   └── definecmd.nim       # defineCommand macro
├── tests/                  # Test suite (tests/all_tests.nim is the runner)
├── examples/               # Runnable examples, one directory per program
├── docs/                   # This documentation
├── .github/workflows/      # CI and API docs deployment
├── nimbra.nimble           # Nimble package manifest
└── README.md               # Project landing page
```

## Modules

| File | Responsibility |
|------|----------------|
| `nimbra.nim` | **Facade**. Exports `exceptions`, `stdconv`, `choices`, `arg_limits`, `completion_types`, `command`, `complete`, `suggest`, `definecmd`, `pathutils`. This is the single public import for users. |
| `choices.nim` | **Literals and choices**: `NameStyle`, `splitWords`, `renderName`, `Literal`, `literalType`, `Choice`, `toEnum`, `intoLiteral`. Compile-time checks for lists and rendered names; `argHint` and automatic completions. |
| `commands/command.nim` | **Command engine**: `Command` ref object, `Parsed` result, `newCommand`, `add`, `addFlag` (scalar, `seq[T]`, `Option[T]`), `parse`, `changed` / `changedNames`, `execute`, `executeCode`, `executeAsync`, `tryExecute`, `tryExecuteAsync`, `executeOrQuit`, hook setters, `setValidArgs` / `setValidArgsFunction` / `setFlagCompletion`, `subcommands`, `aliases`, `flagSet`. Does not include shell scripts. |
| `commands/completion_types.nim` | **Completion values**: `Completion`, `CompletionDirective` / `CompletionDirectives`, `CompletionResult`, `CompletionContext`, `CompletionFunc`, `completion`, `completionResult`, `validateDirectives`, `staticCompletions`, `autoCompletions`, `hasStaticCompletion`. |
| `commands/completion_protocol.nim` | **`__complete` core**: context parsing before the current word, positional / flag sources, directive normalization, `completeForContext` and `runComplete`. Calls no `run` and no hooks. |
| `commands/complete.nim` | **Completion entry points**: `Shell`, `completionScript`, `runCompletionCommand`, `handleReservedCommands`. Import `nimbra` or `nimbra/commands/complete`. `import nimbra/commands/command` does not provide `completionScript`. |
| `commands/completion/` | **Shell generators**: `bash.nim`, `zsh.nim`, `fish.nim`, `pwsh.nim`, `nu.nim`. Each script calls `<program> __complete`. |
| `commands/suggest.nim` | **"did you mean"**: `levenshtein`, `suggest` (distance ≤ 2 or a prefix of length ≥ 2, at most 3, closer first), `suggestCanon` (an alias maps to the canonical name). |
| `commands/flag.nim` | **Flag storage**: `Flag` object, `FlagSet` with `seq[Flag]` + `byLong` / `byShort` index tables, `add` / `checkAdd` / `findLong` / `findShort`, `persistentFlags` extraction for inheritance, value completion storage. |
| `commands/arg_limits.nim` | **ArgLimit**: `min` / `max` bounds, constructors (`noArgs`, `exact`, `atLeast`, `atMost`, `between`), `holds` validator. |
| `exceptions.nim` | **Error hierarchy**: `CliError` (base), `ParsingFlagError` (flag + raw + suggestions), `MissingFlagError` (flag), `CliSettingError` (flag), `UnknownCommandError` (word / command / available / suggestions), `ArgCountError` (got / min / max), constructors, `$` formatter, `exitCode`, `printError`, `gracefulHandle`, `toCliError` for Result interop. |
| `stdconv.nim` | **Built-in parsers**: `CliValue` concept (`fromString(typedesc[T], string)`), `argHint` for help, `fromString` overloads for `int`, `uint`, `float`, `char`, `string`, `bool`, enums, `IpAddress`. |
| `pathutils.nim` | **Path flag types**: distinct `FreePath` (parent dir exists, path does not), `DirPath`, `FilePath`, `SymPath`; `fromString` resolves a relative path against the current directory and checks it once, at input time; `toPath`, `$`. |
| `definecmd.nim` | **Cligen-like macro**: `defineCommand` builds a command from a procedure (`newCommand` + `addFlag` + `setRun`). Pragmas: `short`, `sep`, `help`, `aliases`, `persistent`, `hidden`, `deprecated`, `epilog`, `argsHint`. `Result[T, E]` raises `Err` and discards `T`. A plain `int` is the exit code. Async handlers are manual. |

## Tests

`tests/all_tests.nim` imports every test module. The suite covers values, flag
registration, parsing, hooks, `defineCommand`, path types, help and version,
exit codes, output streams, suggestions, completion types, the completion
protocol, each shell generator, choices, async handlers, fuzz parsing, and the
examples themselves.

| Test | Focus |
|------|-------|
| `test_values.nim` | `fromString` / `CliValue` |
| `test_parse.nim` | argv parsing |
| `test_flags.nim` | registration and value handling |
| `test_interspersed.nim` | flags anywhere, command lookup |
| `test_list_sep.nim` | list separator, explicit empty string |
| `test_changed.nim` | `changed` / `changedNames` |
| `test_help.nim` | automatic help and version |
| `test_auto_flags.nim` | `--help` / `--version` as bool flags |
| `test_hooks.nim` | hook lifecycle |
| `test_async.nim` | async handlers, `executeAsync` |
| `test_exit_codes.nim` | exit codes, int handlers, post-hook errors |
| `test_output.nim` | `root.out` / `root.err`, `printError` |
| `test_suggest.nim` | "did you mean" |
| `test_deprecated.nim` | deprecated entries |
| `test_define_command.nim` | `defineCommand` macro |
| `test_pathutils.nim` | path types |
| `test_choices.nim` | `Literal`, `Choice`, rendering |
| `test_completion_types.nim` | completion values and directives |
| `test_completion_fields.nim` | `validArgs` / `setFlagCompletion` fields |
| `test_completion_protocol.nim` | `__complete` context and output |
| `test_completion_runtime.nim` | protocol and shell integration |
| `test_shell_*.nim` | bash, zsh, fish, pwsh, nu scripts |
| `test_complete_module.nim` | direct `nimbra/commands/complete` import |
| `test_command_no_complete.nim` | command import has no `completionScript` |
| `test_examples.nim` | builds and runs every example |
| `test_readme.nim` | every `nim` block in `README.md` compiles |
| `test_docs.nim` | every `nim` block in `docs/` compiles; relative links resolve |
| `test_fuzz_parse.nim` | fixed-seed parser fuzz |

## Examples

`examples/` contains one directory per program:

| Example | Demonstrates |
|---------|--------------|
| `hello` | minimal explicit command |
| `notes` | persistent and list flags, `changed()`, custom errors |
| `complete` | static and dynamic completion |
| `errors` | exceptions vs `Result` vs exit codes |
| `hooks_async` | persistent hooks and async run |
| `paths` | typed path flags |
| `config` | JSON config defaults pattern |
| `simple_calc` | canonical `defineCommand` |

Build all of them from the repository root with `nimble examples`, or build one
with `nim c --path:src examples/<name>/src/<name>.nim`.

## CI

`.github/workflows/ci.yml` runs the test suite on Ubuntu, macOS, and Windows with
Nim 2.2.10 and 2.4.x. Each job runs `nimble test`, `nimble check`, and
`nimble examples`. The API docs workflow publishes `nim doc` output to GitHub
Pages.

## See also

- [Contributing](contributing.md).
- [Roadmap](roadmap.md).
- [Documentation index](../README.md).
