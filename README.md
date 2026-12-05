![Nimbra-logo](Nimbra_logo.jpg)

# 🌐 Language / Язык
[🇺🇸 English](#english) | [🇷🇺 Русский](#russian)

---

<a name="english"></a>
# 🇺🇸 Nimbra

A library for building CLI applications in Nim, inspired by [Cobra](https://github.com/spf13/cobra) and [Cligen](https://github.com/c-blake/cligen).

## Overview

Key features of the library:

- Simple creation of nested (hierarchical) commands.
- POSIX-compliant argument parser.
- Command aliases.
- Support for two command declaration paradigms:
  1. **Cobra-like**: Explicit command and constructor declaration.
  2. **Cligen-like**: Declarative definition via function signatures using macros.
- Lifecycle hooks similar to Cobra (`PreCommand`, `PostCommand`), with support for "inheritance" via persistent hooks *(Beta: may be unstable)*.
- Support for two error-handling paradigms:
  1. Via exceptions.
  2. Via `Result` type return values.

## Fundamental Concepts

Everything is built upon three core classes: `Command`, `Flag`, and `ArgLimit`.

- **`Command`**: The base class for a command, capable of having child subcommands.
- **`Flag`**: Represents a command-line flag. Supports aliases for long names and can be inherited (persistent).
- **`ArgLimit`**: Defines constraints on the number of positional arguments.

## Usage

The library depends on [`results`](https://github.com/arnetheduck/nim-results). With `nimble` it is installed automatically; for a plain `nim c` run `nimble install results` once. Tests: `nimble test`, examples: `nimble examples`.

### Cobra-like: explicit commands

```nim
import std/options
import nimbra

# Переменные флагов живут дольше `execute`: здесь они глобальные.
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
  # Ошибка CLI: текст в stderr, код выхода 1.
  # A CLI error: message on stderr, exit code 1.
  root.executeOrQuit()
```

```
$ app -v serve -p 9000
serving on 9000 (verbose)
$ app s cfg.toml --port=1
serving on 1
$ app bogus
unknown command 'bogus' for 'app'; available: serve
```

### Cligen-like: `defineCommand`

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
  # `name` без дефолта — обязательный флаг, `loud` — bool-флаг,
  # `args: seq[string]` — позиционные.
  # `name` without a default is a required flag, `loud` is a bool flag,
  # `args: seq[string]` are the positionals.
  defineCommand(greet, cmd)
  cmd.executeOrQuit()
```

```
$ greet --name Ann --times 2 --loud
HELLO, Ann
HELLO, Ann
```

`defineCommand` follows the manual API:

- `Result[T, E]` for any `T` raises `Err` through `toCliError`. The success value is discarded. `Result[void, E]` is unchanged. `Result[int, E]` does **not** become the exit code; only a plain `int` does.
- `{.aliases: ["s", "srv"].}` or `{.aliases: "s".}` on the procedure. An empty string or a duplicate is a compile error. The aliases are passed to `newCommand` and work in `Commands:` and in lookup.
- `{.persistent.}` on a flag parameter. A child added afterwards receives the flag.
- `{.epilog: "...".}` and `{.argsHint: "<port>".}` on the procedure. The strings are stored as written.
- `{.hidden.}` on the procedure or on a flag parameter. The command or flag is left out of help and completion. Parsing and lookup still accept the name.
- `{.deprecated: "use new".}` on the procedure or on a flag parameter. An empty message is a compile error. The command or flag is omitted from help and completion. Using it prints `Command "name" is deprecated: use new` or `Flag --name is deprecated: use new` to `root.err`, once per launch for a command and once per `parse` for a flag.
- An async procedure is a compile error. Set it with `setRun`.

```nim
import nimbra
import results

proc serve(
    config {.persistent, help: "config file".}: string = "app.toml",
) {.aliases: ["s"], help: "start", epilog: "Exit codes: 0 ok, 1 error", argsHint: "<port>".} =
  discard

proc calc(name: string): Result[int, string] =
  if name == "bad":
    return err("nope")
  ok(1)

defineCommand(serve, serveCmd)
defineCommand(calc, calcCmd)
```

### Parsing rules

- Commands come first: `app mid leaf`. Flags known to the command reached so far may stand between the command names, so a persistent root flag works before the subcommand: `app -v serve`. A local (non-persistent) parent flag is not accepted after descending.
- Command lookup stops at the first word that is not a subcommand; from there on everything that is not a flag is a positional.
- Flags of the selected command may appear anywhere: before, after and between positionals (`set pepel --dry-run`).
- Long flags: `--name value`, `--name=value`; a bool flag takes a value only with `=` (`--verbose=false`).
- Short flags: `-p 80`, `-p80`, `-p=80`, clusters `-vx`, `-vp80`; a bool takes `-v=false`.
- `--` ends flags: everything after it is positional.
- `-h`/`--help` and `-V`/`--version` take `=`, work inside clusters, and `=false` turns them off. The last mention wins. A value that is not a bool is a usage error. A user flag with the same name disables the automatic flag only in that form: `--help` does not disable `-h`, and the reverse is true for both help and version. When the final help value is true, help wins over version, over required flags, and over errors in other flags.
- List flags (`seq[T]`): the first mention in one parse replaces the current value and the default; later mentions in that parse append. The next `parse`/`execute` starts from replacement again. `--tag=` without `sep` stores one empty element. `--only=` with `sep` clears the list; empty segments are still skipped. A value that fails to parse leaves the variable unchanged.
- `--name=` gives an explicit empty string for string flags (the default is not used); for other types an empty value keeps the old meaning (default or parse error).
- `-4`, `-1.5`, `-.5`, `-1e3` are positionals unless the command has that digit as a short flag. A lone `-` is a positional.
- A command that has subcommands but no `setRun` rejects positionals with `UnknownCommandError` (word, command, available subcommands).

### Which flags were set

`parse` remembers which flags were present. The marks live on that `Parsed` value, not on `Command`. The next `parse` starts clean, and a parse that raises does not return a `Parsed`.

Help and version short-circuit parsing before flag values are read. A `Parsed` returned for help/version has no changed flags.

- `changed(name)` is true when the flag was written explicitly. `--verbose=false`, `--verbose=0`, `--verbose=no`, and `--verbose=off` all count. A default does not, and an absent flag does not.
- `name` is the long name or an alias. An unknown name raises `CliSettingError`.
- `changedNames` returns the canonical long names in registration order.
- A persistent flag set before the subcommand is marked on the selected command.
- `-h` / `--help` and `-V` / `--version` are not members of the flag set. `changed("help")` raises `CliSettingError`.

```nim
import std/options
import nimbra

var verbose = false
let app = newCommand("app")
app.addFlag("verbose", verbose, default = some(false), aliases = @["v"])
let parsed = app.parse(@["--verbose=false"])
echo parsed.changed("verbose")
echo parsed.changed("v")
echo parsed.changedNames()
```

### Help and version

- `-h` / `--help` work on every command with no declaration: the help of the selected command goes to stdout, exit code 0, no hooks run. It is detected before any value is parsed, so it wins over required flags and over errors in other flags when the final value is true. A command's own `--help` disables only the long automatic flag; its own `-h` disables only the short one.
- Set `root.version = "1.2.3"` to enable `-V` / `--version` on the root: prints `<root name> 1.2.3`. The same split applies: a user `--version` leaves `-V` automatic, and a user `-V` leaves `--version` automatic. On a subcommand, or on a root with no version, an undeclared `--version` is an unknown flag.
- A command with no `setRun` prints its help and exits 0: a leaf always, a parent with subcommands only when there are no positionals (`app`, `app mid`). Required flags of that command are not checked, and its hooks do not run. `--help=false` does not cancel this help, because the command still does not run. A parent with no `setRun` and an unknown positional still raises `UnknownCommandError`.
- Fields on `Command`: `help` (first line goes into the parent's command list), `argsHint` (positionals in the Usage line, e.g. `<preset>`), `epilog` (verbatim text at the end: environment, exit codes).
- `newCommand(..., hidden = true)` and `addFlag(..., hidden = true)` leave the command or flag out of help and completion. A hidden command still runs when named, and a hidden flag still parses. `helpText(root, @["secret"])` returns the hidden command's help. If every child is hidden, the `Commands:` section is omitted. If every flag is hidden and the automatic help names are taken, the `Flags:` section is omitted.
- `deprecated = "use new"` on `newCommand` or `addFlag` does the same hiding. A non-empty string is the warning text. The warning is written to `root.err` when the command is selected (`Command "old" is deprecated: use new`, once per launch) or when the flag is parsed (`Flag --legacy is deprecated: use --new`, once per `parse`). An unused command or flag does not warn. `changed` still reports a deprecated flag.
- Flag lines show the short name, long name with aliases, a `<hint>` (`argHint`, e.g. `<int>`, `<Add|Min|Mul>` for enums, `<string,...>` for separated lists), the help text, `(required)` or `(default: X)`.
- Flags the command owns are printed under `Flags:`. Flags copied from ancestors are printed under `Global Flags:`. A section with no rows is omitted. `-h` / `--help` and `-V` / `--version` stay in `Flags:`. Inherited flags are ordered from the root toward the nearest parent, and within one owner in registration order.
- `helpText(root, @["set"])`, `helpText(parsed)` and `versionText(root)` return the text without printing.

```
$ theme set --help
activate a preset

Usage:
  theme set [flags] <preset>

Flags:
      --only <string,...>  comma-separated parts
  -n, --dry-run            print what would happen
  -h, --help               show this help
```

A child with its own flag and a persistent flag from the root:

```
Flags:
  -v, --verbose  detailed output
  -h, --help     show this help

Global Flags:
      --config <string>  config file
```

### Errors

- `execute` raises a `CliError` descendant and neither prints nor exits.
- `tryExecute` returns `Result[void, ref CliError]`; other exceptions are not caught.
- `executeOrQuit(prefix = "")` prints `prefix & $err` to `root.err` (stderr by default) and exits with `exitCode(err)`; if an int handler returned a non-zero code, it exits with that code. `root.silenceErrors = true` skips the text and keeps the code.
- Help and version are written to `root.out` (stdout by default). Only the root passed to `execute*` is used: a child's `out` / `err` is ignored. The library does not close these files.
- `printError(err, prefix, file)` writes the same line and returns the exit code without quitting. `gracefulHandle` calls it and then quits.
- Exit codes: `err.code` when set (`newCliError("unknown preset", 3)`, or assign `code` on your own `CliError` subtype); otherwise 2 for usage errors (`ParsingFlagError`, `MissingFlagError`, `UnknownCommandError`, `ArgCountError`) and 1 for everything else.
- A run handler may return `int`: `setRun(proc(args: seq[string]): int = 0)` (or an `int` result in `defineCommand`). Read it with `executeCode` / `tryExecuteCode`; `execute` discards it.
- A `ValueError` raised by your own `fromString` becomes a `ParsingFlagError` for that flag.
- An unknown command and an unknown long flag append `; did you mean: name, other?` when a visible name or alias is within Levenshtein distance 2, or when the typed word has at least 2 characters and is a prefix of a candidate. At most three names: closer first, then registration order. A typo in an alias suggests the canonical command or `--flag`. A short unknown flag (`-z`) and a value that fails to parse get no hint. Hidden and deprecated names are not candidates. The same names are on `UnknownCommandError.suggestions` and `ParsingFlagError.suggestions`. `suggest` and `levenshtein` are public. The suffix is part of `$err`, so a message that used to end at the available list can now continue with the hint.

### Hook order

For `app mid leaf` the hooks run in this order:

1. `setPersistentPreRun` of the ancestors, root first: `app`, then `mid`. The selected command's own persistent hook does **not** run, and every ancestor's hook runs, not just the nearest one (Cobra differs on both points).
2. `setPreRun` of `leaf`.
3. `setRun` of `leaf`.
4. `setPostRun` of `leaf`.
5. `setPersistentPostRun` of the ancestors, nearest first: `mid`, then `app`.

Steps 4-5 also run when `setRun` raises. Every post-hook runs even if an earlier one raised; the error of `setRun` is the one reported, and without it, the first post-hook error. When a pre-hook raises, neither `setRun` nor the post-hooks run.

### Async handlers

`setRun` accepts `proc(args: seq[string]): Future[void]` and `proc(args: seq[string]): Future[int]`. One command has one run handler: setting a new one clears the previous sync or async handler.

- `executeAsync` / `tryExecuteAsync` parse, print help and version, check the command and the arguments, run the synchronous hooks, and await the async handler. A synchronous handler works here too.
- `execute` / `executeCode` never call `waitFor`. An async handler raises `CliSettingError` with the message `async run handler requires executeAsync`.
- Hooks may be synchronous or async. Async hooks are `setPreRunAsync`, `setPostRunAsync`, `setPersistentPreRunAsync`, and `setPersistentPostRunAsync` (`proc(args: seq[string]): Future[void]`). `executeAsync` awaits an async hook and calls the sync hook when the async one is not set. The order and the error priority match the sync hooks: a pre error skips run and post; every post hook runs; the run error wins over a post error.
- `execute` / `executeCode` raise `CliSettingError` (`async hook requires executeAsync`) when the path would run an async hook. That includes a local async hook on the selected command and a persistent async hook on an ancestor. `setRun` does not clear hooks.
- Help and version do not need the async dispatcher.
- `tryExecuteAsync` catches only `CliError`, same as `tryExecuteCode`, including a `CliError` raised from a hook.

```nim
import nimbra
import std/asyncdispatch

let app = newCommand("app")
app.setRun proc(args: seq[string]): Future[void] {.async.} =
  discard

discard waitFor app.executeAsync()
```

### Completion

`completionScript(root, shell)` writes a completion script. `shell` is `shBash`, `shZsh`, `shFish`, `shPwsh`, or `shNushell`, or the strings `"bash"`, `"zsh"`, `"fish"`, `"pwsh"` / `"powershell"`, `"nushell"` / `"nu"`. An unknown shell, or a root with an empty name, raises `CliSettingError`.

The script lists subcommands, command aliases, long flags, flag aliases, short flags, and, except in Nushell, `--flag=` for flags that take a value. Automatic help and version are included when they are available. A user flag named `help` is not listed twice. Values that cannot be known from the command tree are not included. Hidden and deprecated commands and flags are omitted.

`completionScript` comes from `nimbra` or from `nimbra/commands/complete`. A direct `import nimbra/commands/command` does not provide it.

Bash, zsh, fish, and PowerShell follow the words already typed. They offer the flags of that command, including persistent flags inherited from its parents, and the names and aliases of its own subcommands. A flag that belongs to another subcommand is not offered. A flag that takes a value consumes the next word, so `app --config serve` stays on `app`. After a completed `--`, no flags are offered. Nushell gets one `extern` per command path, with a type on value flags (`--port(-p): int`) and no `--flag=` token.

```nim
import nimbra
import std/os

let app = newCommand("app")
case paramStr(1)
of "completion":
  stdout.write completionScript(app, paramStr(2))
else:
  app.executeOrQuit()
```

### Flag variable lifetime

`addFlag` (and `defineCommand`) store the **address** of the variable. The variable must stay alive until the last `parse` / `execute` of the tree: use a global, or a local of the same procedure that calls `execute`. Do not build the tree in a helper procedure that returns the `Command` while the flag variables are its locals.

## Roadmap

- [x] Add support for using asynchronous (`async`) functions as executable commands.
- [x] Add `{.aliases.}` pragma support for aliases when using `defineCommand`.
- [x] Add shell autocompletion support for `zsh`, `fish`, `bash`, and `pwsh`.
- [x] Add optional autocompletion support for `nushell`.


---

## Project Structure

```
nimbra/
├── src/                    # Source code
│   ├── nimbra.nim          # Facade module: re-exports all public API
│   ├── nimbra/commands/    # Import path nimbra/commands/* re-exports command, complete, flag
│   ├── commands/           # Core command engine
│   │   ├── command.nim     # Command tree, flag registration, argv parsing, hook execution
│   │   ├── complete.nim    # Contextual completion scripts (own module)
│   │   ├── suggest.nim     # "did you mean" hints (Levenshtein, suggest, suggestCanon)
│   │   ├── flag.nim        # FlagSet: storage, lookup, and invocation of flags
│   │   └── arg_limits.nim  # ArgLimit type and constructors (noArgs, exact, atLeast, atMost, between)
│   ├── exceptions.nim      # CLI error hierarchy (CliError, ParsingFlagError, MissingFlagError, CliSettingError, UnknownCommandError, ArgCountError)
│   ├── stdconv.nim         # Built-in fromString parsers for CliValue concept (int, uint, float, char, string, bool, enum, IpAddress)
│   ├── pathutils.nim       # Path flag types checked at input time (FreePath, DirPath, FilePath, SymPath)
│   └── definecmd.nim       # Cligen-like macro: defineCommand macro for declarative command definition
├── tests/                  # Test suite
│   ├── all_tests.nim       # Test runner
│   ├── test_values.nim     # fromString / CliValue tests
│   ├── test_parse.nim      # argv parsing tests
│   ├── test_hooks.nim      # Hook lifecycle tests
│   ├── test_define_command.nim  # defineCommand macro tests
│   ├── test_flags.nim      # Flag registration and parsing tests
│   ├── test_pathutils.nim  # Path type tests
│   ├── test_examples.nim   # Builds and runs the examples as processes
│   ├── test_readme.nim     # Every nim block of this README must compile
│   ├── test_interspersed.nim  # Flags anywhere, command lookup, unknown command
│   ├── test_list_sep.nim   # List separator, explicit empty string
│   ├── test_exit_codes.nim # Exit codes, int handlers, post hook errors (+ exit_demo_app.nim fixture)
│   ├── test_help.nim       # Automatic help and version, exact help text (+ no_run_app.nim fixture)
│   ├── test_auto_flags.nim # --help/--version as bool flags: =, clusters, false, last mention
│   ├── test_changed.nim    # Explicit flag presence: changed / changedNames
│   ├── test_async.nim      # Async run handlers, executeAsync / tryExecuteAsync
│   ├── test_completion.nim # Contextual completion for bash, zsh, fish, pwsh, nushell
│   ├── test_output.nim     # root.out / root.err, printError (+ silent_app.nim fixture)
│   ├── test_deprecated.nim # Deprecated command and flag warnings
│   ├── test_suggest.nim    # "did you mean" for commands and long flags
│   ├── test_complete_module.nim # Direct import of nimbra/commands/complete
│   ├── test_command_no_complete.nim # command import has no completionScript
│   └── test_fuzz_parse.nim # Fixed-seed parser fuzz and parse invariants
├── .github/workflows/      # CI: Ubuntu, macOS, Windows × Nim 2.2.10 and 2.4.x
│   └── ci.yml
├── examples/               # Example applications
│   └── simple_calc/        # Simple calculator CLI example
├── nimbra.nimble           # Nimble package manifest
└── README.md               # This file
```

### src/ — Module Reference

| File | Responsibility |
|------|----------------|
| `nimbra.nim` | **Facade**. Exports `exceptions`, `stdconv`, `arg_limits`, `command`, `complete`, `suggest`, `definecmd`, `pathutils`. This is the single public import for users. |
| `commands/command.nim` | **Command engine**: `Command` ref object, `Parsed` result, `newCommand`, `add`, `addFlag` (3 overloads: scalar, `seq[T]`, `Option[T]`), `parse`, `changed` / `changedNames`, `execute`, `executeCode`, `executeAsync`, `tryExecute`, `tryExecuteAsync`, `executeOrQuit`, hook setters, `subcommands`, `aliases`, `flagSet`. Does not include completion. |
| `commands/complete.nim` | **Completion**: `Shell`, `completionScript`. Import `nimbra` or `nimbra/commands/complete`. `import nimbra/commands/command` does not provide `completionScript`. |
| `commands/suggest.nim` | **"did you mean"**: `levenshtein`, `suggest` (distance ≤ 2 or a prefix of length ≥ 2, at most 3, closer first), `suggestCanon` (an alias maps to the canonical name). |
| `commands/flag.nim` | **Flag storage**: `Flag` object, `FlagSet` with `seq[Flag]` + `byLong`/`byShort` index tables, `add`/`checkAdd`/`findLong`/`findShort`, `persistentFlags` extraction for inheritance. |
| `commands/arg_limits.nim` | **ArgLimit**: `min`/`max` bounds, constructors (`noArgs`, `exact`, `atLeast`, `atMost`, `between`), `holds` validator. |
| `exceptions.nim` | **Error hierarchy**: `CliError` (base), `ParsingFlagError` (flag + raw + suggestions), `MissingFlagError` (flag), `CliSettingError` (flag), `UnknownCommandError` (word/command/available/suggestions), `ArgCountError` (got/min/max), constructors, `$` formatter, `exitCode`, `printError`, `gracefulHandle`, `toCliError` for Result interop. |
| `stdconv.nim` | **Built-in parsers**: `CliValue` concept (`fromString(typedesc[T], string)`), `argHint` for help, `fromString` overloads for `int`, `uint`, `float`, `char`, `string`, `bool`, enums, `IpAddress`. |
| `pathutils.nim` | **Path flag types**: distinct `FreePath` (parent dir exists, path does not), `DirPath`, `FilePath`, `SymPath`; `fromString` resolves a relative path against the current directory and checks it once, at input time; `toPath`, `$`. |
| `definecmd.nim` | **Cligen-like macro**: `defineCommand` builds a command from a procedure (`newCommand` + `addFlag` + `setRun`). Pragmas: `short`, `sep`, `help`, `aliases`, `persistent`, `hidden`, `deprecated`, `epilog`, `argsHint`. `Result[T, E]` raises `Err` and discards `T`. A plain `int` is the exit code. Async handlers are manual. |

> *Note for contributors: When updating this README, please keep both English and Russian versions in sync.*

---

<a name="russian"></a>
# 🇷🇺 Nimbra

Библиотека для написания CLI-приложений на Nim, вдохновленная [Cobra](https://github.com/spf13/cobra) и [Cligen](https://github.com/c-blake/cligen).

## Обзор

Основные функции библиотеки:

- Простое создание вложенных (иерархических) команд.
- POSIX-совместимый парсер аргументов.
- Псевдонимы (aliases) для команд.
- Совмещение двух способов объявления команд:
  1. **Cobra-like**: явное объявление команд и конструкторов.
  2. **Cligen-like**: декларативное описание по сигнатуре функций через макросы.
- Функции-хуки с привязкой к жизненному циклу программы на манер Cobra (`PreCommand`, `PostCommand`) с возможностью "наследования" через persistent-версии *(Бета: может быть нестабильна)*.
- Поддержка двух парадигм обработки ошибок:
  1. Через исключения.
  2. Через возвращаемое значение с типом `Result`.

## Фундаментальные концепции

Всё базируется на трех основных классах: `Command`, `Flag` и `ArgLimit`.

- **`Command`**: базовый класс команды, поддерживающий дочерние элементы в виде подкоманд.
- **`Flag`**: репрезентация флага. Поддерживает псевдонимы для длинных имен и может быть наследуемым (persistent).
- **`ArgLimit`**: ограничение количества позиционных аргументов.

## Использование

Библиотека зависит от [`results`](https://github.com/arnetheduck/nim-results). Через `nimble` он ставится сам; для голого `nim c` один раз выполните `nimble install results`. Тесты: `nimble test`, примеры: `nimble examples`.

### В стиле Cobra: явные команды

```nim
import std/options
import nimbra

# Переменные флагов живут дольше `execute`: здесь они глобальные.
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
  # Ошибка CLI: текст в stderr, код выхода 1.
  # A CLI error: message on stderr, exit code 1.
  root.executeOrQuit()
```

```
$ app -v serve -p 9000
serving on 9000 (verbose)
$ app s cfg.toml --port=1
serving on 1
$ app bogus
unknown command 'bogus' for 'app'; available: serve
```

### В стиле Cligen: `defineCommand`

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
  # `name` без дефолта — обязательный флаг, `loud` — bool-флаг,
  # `args: seq[string]` — позиционные.
  # `name` without a default is a required flag, `loud` is a bool flag,
  # `args: seq[string]` are the positionals.
  defineCommand(greet, cmd)
  cmd.executeOrQuit()
```

```
$ greet --name Ann --times 2 --loud
HELLO, Ann
HELLO, Ann
```

`defineCommand` повторяет ручной API:

- `Result[T, E]` с любым `T` пробрасывает `Err` через `toCliError`. Успешное значение отбрасывается. `Result[void, E]` работает как раньше. `Result[int, E]` **не** становится кодом выхода; код выхода — только обычный `int`.
- `{.aliases: ["s", "srv"].}` или `{.aliases: "s".}` на процедуре. Пустая строка или дубликат — ошибка компиляции. Псевдонимы попадают в `newCommand`, в список `Commands:` и в поиск.
- `{.persistent.}` на параметре-флаге. Ребёнок, добавленный после `defineCommand`, получает этот флаг.
- `{.epilog: "...".}` и `{.argsHint: "<port>".}` на процедуре. Строки сохраняются как написаны.
- `{.hidden.}` на процедуре или на параметре-флаге. Команда или флаг не попадают в help и completion. Разбор и поиск по имени работают.
- `{.deprecated: "use new".}` на процедуре или на параметре-флаге. Пустое сообщение — ошибка компиляции. Команда или флаг не попадают в help и completion. При использовании в `root.err` пишется `Command "name" is deprecated: use new` или `Flag --name is deprecated: use new`: для команды один раз за запуск, для флага один раз за `parse`.
- Async-процедура — compile error. Её задают через `setRun`.

```nim
import nimbra
import results

proc serve(
    config {.persistent, help: "config file".}: string = "app.toml",
) {.aliases: ["s"], help: "start", epilog: "Exit codes: 0 ok, 1 error", argsHint: "<port>".} =
  discard

proc calc(name: string): Result[int, string] =
  if name == "bad":
    return err("nope")
  ok(1)

defineCommand(serve, serveCmd)
defineCommand(calc, calcCmd)
```

### Правила разбора

- Сначала команды: `app mid leaf`. Между именами команд могут стоять флаги, известные уже найденной команде, поэтому persistent-флаг корня работает до подкоманды: `app -v serve`. Локальный (не persistent) флаг родителя после спуска не принимается.
- Поиск команды останавливается на первом слове, которое не подкоманда; дальше всё, что не флаг, — позиционные.
- Флаги выбранной команды можно писать где угодно: до, после и между позиционными (`set pepel --dry-run`).
- Длинные флаги: `--name value`, `--name=value`; bool-флаг берёт значение только через `=` (`--verbose=false`).
- Короткие флаги: `-p 80`, `-p80`, `-p=80`, кластеры `-vx`, `-vp80`; bool принимает `-v=false`.
- `--` заканчивает флаги: всё после него — позиционные.
- `-h`/`--help` и `-V`/`--version` принимают `=`, работают в кластерах, `=false` их выключает. Последнее упоминание побеждает. Значение, которое не является bool, — ошибка разбора. Свой флаг с тем же именем отключает автофлаг только в этой форме: `--help` не отключает `-h`, и наоборот; то же для version. Если итоговое значение help — true, help важнее version, обязательных флагов и ошибок в других флагах.
- Списочные флаги (`seq[T]`): первое упоминание в одном разборе заменяет текущее значение и default, следующие упоминания дописывают. Следующий `parse`/`execute` снова начинает с замены. `--tag=` без `sep` даёт один пустой элемент. `--only=` с `sep` очищает список; пустые сегменты по-прежнему пропускаются. Ошибка разбора значения переменную не меняет.
- `--name=` у строкового флага — явная пустая строка (дефолт не подставляется); у остальных типов пустое значение работает как раньше (дефолт или ошибка разбора).
- `-4`, `-1.5`, `-.5`, `-1e3` — позиционные, если у команды нет такого короткого флага-цифры. Одиночный `-` — позиционный.
- Команда, у которой есть подкоманды, но нет `setRun`, отвергает позиционные ошибкой `UnknownCommandError` (слово, команда, доступные подкоманды).

### Какие флаги были заданы

`parse` запоминает, какие флаги встретились. Отметки живут в этом значении `Parsed`, а не на `Command`. Следующий `parse` начинает с нуля. Если разбор кинул ошибку, `Parsed` наружу не возвращается.

Help и version обрывают разбор до чтения значений флагов. У `Parsed`, возвращённого для help/version, нет отметок changed.

- `changed(name)` истинен, если флаг указан явно. `--verbose=false`, `--verbose=0`, `--verbose=no` и `--verbose=off` считаются. Default не считается, отсутствие флага тоже.
- `name` — длинное имя или алиас. Неизвестное имя даёт `CliSettingError`.
- `changedNames` возвращает канонические длинные имена в порядке регистрации.
- Persistent-флаг, указанный до подкоманды, отмечен у выбранной команды.
- `-h` / `--help` и `-V` / `--version` не входят в набор флагов. `changed("help")` даёт `CliSettingError`.

```nim
import std/options
import nimbra

var verbose = false
let app = newCommand("app")
app.addFlag("verbose", verbose, default = some(false), aliases = @["v"])
let parsed = app.parse(@["--verbose=false"])
echo parsed.changed("verbose")
echo parsed.changed("v")
echo parsed.changedNames()
```

### Help и версия

- `-h` / `--help` работают у каждой команды без объявления: help выбранной команды уходит в stdout, код выхода 0, хуки не вызываются. Они ищутся до разбора значений, поэтому при итоговом true важнее обязательных флагов и ошибок в других флагах. Свой `--help` отключает только длинный автофлаг, свой `-h` — только короткий.
- `root.version = "1.2.3"` включает `-V` / `--version` у корня: печатает `<имя корня> 1.2.3`. Разделение то же: свой `--version` оставляет `-V` автоматическим, свой `-V` оставляет автоматическим `--version`. У подкоманды и у корня без версии необъявленный `--version` — неизвестный флаг.
- Команда без `setRun` печатает help и выходит с 0: лист — всегда, родитель с подкомандами — только без позиционных (`app`, `app mid`). Required-флаги такой команды не проверяются, хуки не вызываются. `--help=false` этот help не отменяет: команда всё равно не запускается. Родитель без `setRun` и с неизвестным позиционным по-прежнему даёт `UnknownCommandError`.
- Поля `Command`: `help` (первая строка идёт в список подкоманд родителя), `argsHint` (позиционные в строке Usage, например `<preset>`), `epilog` (текст в конце как есть: окружение, коды выхода).
- `newCommand(..., hidden = true)` и `addFlag(..., hidden = true)` убирают команду или флаг из help и completion. Скрытая команда запускается по имени, скрытый флаг разбирается. `helpText(root, @["secret"])` возвращает help скрытой команды. Если все дети скрыты, секции `Commands:` нет. Если все флаги скрыты и имена автоматического help заняты, секции `Flags:` нет.
- `deprecated = "use new"` у `newCommand` или `addFlag` так же скрывает сущность. Непустая строка — текст предупреждения. Оно пишется в `root.err`, когда команда выбрана (`Command "old" is deprecated: use new`, один раз за запуск) или когда флаг разобран (`Flag --legacy is deprecated: use --new`, один раз за `parse`). Неиспользованные команда и флаг молчат. `changed` для устаревшего флага работает как обычно.
- Строка флага: короткое имя, длинное с алиасами, `<hint>` (`argHint`: `<int>`, `<Add|Min|Mul>` у enum, `<string,...>` у списка с разделителем), текст help, `(required)` или `(default: X)`.
- Свои флаги команды печатаются в секции `Flags:`. Флаги, скопированные от предков, — в секции `Global Flags:`. Пустая секция не печатается. `-h` / `--help` и `-V` / `--version` остаются в `Flags:`. Унаследованные флаги идут от корня к ближайшему предку, а внутри одного владельца — в порядке регистрации.
- `helpText(root, @["set"])`, `helpText(parsed)` и `versionText(root)` возвращают текст, ничего не печатая.

Дочерняя команда со своим флагом и persistent-флагом корня:

```
Flags:
  -v, --verbose  detailed output
  -h, --help     show this help

Global Flags:
      --config <string>  config file
```

### Ошибки

- `execute` кидает наследника `CliError`, ничего не печатает и не завершает процесс.
- `tryExecute` возвращает `Result[void, ref CliError]`; прочие исключения не перехватываются.
- `executeOrQuit(prefix = "")` печатает `prefix & $err` в `root.err` (по умолчанию stderr) и выходит с `exitCode(err)`; если int-обработчик вернул не 0, выходит с этим кодом. `root.silenceErrors = true` убирает текст и сохраняет код.
- Help и version пишутся в `root.out` (по умолчанию stdout). Учитывается только корень, переданный в `execute*`: `out` / `err` ребёнка игнорируются. Библиотека эти файлы не закрывает.
- `printError(err, prefix, file)` пишет ту же строку и возвращает код выхода, не завершая процесс. `gracefulHandle` вызывает её и делает `quit`.
- Коды выхода: `err.code`, если задан (`newCliError("unknown preset", 3)` или присвоить `code` у своего наследника `CliError`); иначе 2 для ошибок использования (`ParsingFlagError`, `MissingFlagError`, `UnknownCommandError`, `ArgCountError`) и 1 для остальных.
- Обработчик run может возвращать `int`: `setRun(proc(args: seq[string]): int = 0)` (или `int` в `defineCommand`). Код читают `executeCode` / `tryExecuteCode`; `execute` его отбрасывает.
- `ValueError` из вашего `fromString` превращается в `ParsingFlagError` этого флага.
- Неизвестная команда и неизвестный длинный флаг дописывают `; did you mean: name, other?`, если видимое имя или алиас на расстоянии Левенштейна не больше 2, либо набранное слово длиной от 2 символов является префиксом кандидата. Не больше трёх имён: сначала более близкие, при равном расстоянии — порядок регистрации. Опечатка в алиасе предлагает каноническую команду или `--flag`. Неизвестный короткий флаг (`-z`) и значение, которое не разобралось, подсказки не получают. Скрытые и устаревшие имена не кандидаты. Те же имена лежат в `UnknownCommandError.suggestions` и `ParsingFlagError.suggestions`. `suggest` и `levenshtein` публичны. Суффикс входит в `$err`: сообщение, которое раньше кончалось списком available, теперь может продолжиться подсказкой.

### Порядок хуков

Для `app mid leaf` хуки идут так:

1. `setPersistentPreRun` предков от корня: `app`, затем `mid`. Собственный persistent-хук выбранной команды **не** вызывается, и вызываются хуки всех предков, а не только ближайшего (в Cobra иначе в обоих пунктах).
2. `setPreRun` команды `leaf`.
3. `setRun` команды `leaf`.
4. `setPostRun` команды `leaf`.
5. `setPersistentPostRun` предков от ближайшего: `mid`, затем `app`.

Шаги 4-5 выполняются и тогда, когда `setRun` кинул исключение. Все post-хуки идут, даже если предыдущий кинул ошибку; наружу выходит ошибка `setRun`, а без неё — первая ошибка post-хука. Если исключение кинул pre-хук, ни `setRun`, ни post-хуки не вызываются.

### Асинхронные обработчики

`setRun` принимает `proc(args: seq[string]): Future[void]` и `proc(args: seq[string]): Future[int]`. У команды один run-обработчик: новый вызов стирает предыдущий, sync или async.

- `executeAsync` / `tryExecuteAsync` разбирают argv, печатают help и version, проверяют команду и аргументы, выполняют синхронные хуки и ждут async-обработчик. Синхронный обработчик здесь тоже работает.
- `execute` / `executeCode` не вызывают `waitFor`. Async-обработчик даёт `CliSettingError` с текстом `async run handler requires executeAsync`.
- Хуки бывают синхронными и асинхронными. Async-хуки: `setPreRunAsync`, `setPostRunAsync`, `setPersistentPreRunAsync`, `setPersistentPostRunAsync` (`proc(args: seq[string]): Future[void]`). `executeAsync` ждёт async-хук и вызывает sync-хук, если async-варианта нет. Порядок и приоритет ошибок те же, что у sync-хуков: ошибка pre обрывает run и post; все post-хуки выполняются; ошибка run важнее ошибки post.
- `execute` / `executeCode` кидают `CliSettingError` (`async hook requires executeAsync`), если на пути есть async-хук, который должен выполниться: локальный у выбранной команды или persistent у предка. `setRun` хуки не сбрасывает.
- Help и version не требуют async-диспетчера.
- `tryExecuteAsync` ловит только `CliError`, как `tryExecuteCode`, в том числе `CliError` из хука.

```nim
import nimbra
import std/asyncdispatch

let app = newCommand("app")
app.setRun proc(args: seq[string]): Future[void] {.async.} =
  discard

discard waitFor app.executeAsync()
```

### Дополнение в шелле

`completionScript(root, shell)` пишет скрипт дополнения. `shell` — `shBash`, `shZsh`, `shFish`, `shPwsh` или `shNushell`, либо строки `"bash"`, `"zsh"`, `"fish"`, `"pwsh"` / `"powershell"`, `"nushell"` / `"nu"`. Неизвестный shell и корень с пустым именем дают `CliSettingError`.

Скрипт содержит подкоманды, алиасы команд, длинные флаги, алиасы флагов, короткие флаги и, кроме Nushell, `--flag=` у флагов со значением. Автоматические help и version попадают в скрипт, когда они доступны. Свой флаг `help` не дублируется. Значения, которых нет в дереве команд, не подставляются. Скрытые и устаревшие команды и флаги не попадают в скрипт.

`completionScript` берётся из `nimbra` или из `nimbra/commands/complete`. Прямой `import nimbra/commands/command` его не даёт.

Bash, zsh, fish и PowerShell смотрят на уже введённые слова. Они предлагают флаги этой команды, включая persistent-флаги предков, и имена с алиасами её собственных подкоманд. Флаг другой подкоманды не предлагается. Флаг со значением забирает следующее слово, поэтому `app --config serve` остаётся на `app`. После завершённого `--` флаги не предлагаются. Nushell получает отдельный `extern` на каждый путь команды, с типом у флага-значения (`--port(-p): int`) и без токена `--flag=`.

```nim
import nimbra
import std/os

let app = newCommand("app")
case paramStr(1)
of "completion":
  stdout.write completionScript(app, paramStr(2))
else:
  app.executeOrQuit()
```

### Время жизни переменных флагов

`addFlag` (и `defineCommand`) хранят **адрес** переменной. Переменная должна жить до последнего `parse` / `execute` дерева: глобальная или локальная в той же процедуре, где вызывается `execute`. Не собирайте дерево во вспомогательной процедуре, которая возвращает `Command`, если переменные флагов — её локальные.

## Планы на будущее

- [x] Добавить возможность использования асинхронных (`async`) функций как исполняемых команд.
- [x] Добавить прагму `{.aliases.}` для псевдонимов при использовании `defineCommand`.
- [x] Добавить поддержку автодополнения в `zsh`, `fish`, `bash` и `pwsh`.
- [x] Добавить поддержку автодополнения в `nushell` (опционально).


---

## Структура проекта

```
nimbra/
├── src/                    # Исходный код
│   ├── nimbra.nim          # Фасадный модуль: реэкспортирует весь публичный API
│   ├── nimbra/commands/    # Путь импорта nimbra/commands/* реэкспортирует command, complete, flag
│   ├── commands/           # Ядро команд
│   │   ├── command.nim     # Дерево команд, регистрация флагов, разбор argv, запуск хуков
│   │   ├── complete.nim    # Контекстные скрипты completion (отдельный модуль)
│   │   ├── suggest.nim     # Подсказки «did you mean» (Левенштейн, suggest, suggestCanon)
│   │   ├── flag.nim        # FlagSet: хранение, поиск и вызов флагов
│   │   └── arg_limits.nim  # Тип ArgLimit и конструкторы (noArgs, exact, atLeast, atMost, between)
│   ├── exceptions.nim      # Иерархия ошибок CLI (CliError, ParsingFlagError, MissingFlagError, CliSettingError, UnknownCommandError, ArgCountError)
│   ├── stdconv.nim         # Встроенные парсеры fromString для концепта CliValue (int, uint, float, char, string, bool, enum, IpAddress)
│   ├── pathutils.nim       # Типы путей для флагов, проверяемые при вводе (FreePath, DirPath, FilePath, SymPath)
│   └── definecmd.nim       # Макрос в стиле cligen: defineCommand для декларативного определения команд
├── tests/                  # Набор тестов
│   ├── all_tests.nim       # Запускатель тестов
│   ├── test_values.nim     # Тесты fromString / CliValue
│   ├── test_parse.nim      # Тесты разбора argv
│   ├── test_hooks.nim      # Тесты жизненного цикла хуков
│   ├── test_define_command.nim  # Тесты макроса defineCommand
│   ├── test_flags.nim      # Тесты регистрации и разбора флагов
│   ├── test_pathutils.nim  # Тесты типов путей
│   ├── test_examples.nim   # Сборка и запуск примеров как процессов
│   ├── test_readme.nim     # Каждый nim-блок этого README обязан компилироваться
│   ├── test_interspersed.nim  # Флаги где угодно, поиск команды, неизвестная команда
│   ├── test_list_sep.nim   # Разделитель списка, явная пустая строка
│   ├── test_exit_codes.nim # Коды выхода, int-обработчики, ошибки post-хуков (+ фикстура exit_demo_app.nim)
│   ├── test_help.nim       # Автоматические help и version, точный текст help (+ фикстура no_run_app.nim)
│   ├── test_auto_flags.nim # --help/--version как bool-флаги: =, кластеры, false, последнее упоминание
│   ├── test_changed.nim    # Явное присутствие флага: changed / changedNames
│   ├── test_async.nim      # Async-обработчики, executeAsync / tryExecuteAsync
│   ├── test_completion.nim # Контекстный completion для bash, zsh, fish, pwsh, nushell
│   ├── test_output.nim     # root.out / root.err, printError (+ фикстура silent_app.nim)
│   ├── test_deprecated.nim # Предупреждения устаревших команд и флагов
│   ├── test_suggest.nim    # «did you mean» для команд и длинных флагов
│   ├── test_complete_module.nim # Прямой импорт nimbra/commands/complete
│   ├── test_command_no_complete.nim # импорт command не даёт completionScript
│   └── test_fuzz_parse.nim # Fuzz парсера с фиксированным seed и инварианты разбора
├── .github/workflows/      # CI: Ubuntu, macOS, Windows × Nim 2.2.10 и 2.4.x
│   └── ci.yml
├── examples/               # Примеры приложений
│   └── simple_calc/        # Пример простого калькулятора CLI
├── nimbra.nimble           # Манифест пакета Nimble
└── README.md               # Этот файл
```

### src/ — Справочник модулей

| Файл | Ответственность |
|------|-----------------|
| `nimbra.nim` | **Фасад**. Экспортирует `exceptions`, `stdconv`, `arg_limits`, `command`, `complete`, `suggest`, `definecmd`, `pathutils`. Единая публичная точка входа для пользователей. |
| `commands/command.nim` | **Движок команд**: `Command` (ref object), `Parsed`, `newCommand`, `add`, `addFlag` (3 перегрузки: скаляр, `seq[T]`, `Option[T]`), `parse`, `changed` / `changedNames`, `execute`, `executeCode`, `executeAsync`, `tryExecute`, `tryExecuteAsync`, `executeOrQuit`, сеттеры хуков, `subcommands`, `aliases`, `flagSet`. Completion не включает. |
| `commands/complete.nim` | **Completion**: `Shell`, `completionScript`. Импорт `nimbra` или `nimbra/commands/complete`. `import nimbra/commands/command` не даёт `completionScript`. |
| `commands/suggest.nim` | **«did you mean»**: `levenshtein`, `suggest` (расстояние ≤ 2 или префикс длиной от 2, не больше 3, сначала более близкие), `suggestCanon` (алиас отображается в каноническое имя). |
| `commands/flag.nim` | **Хранилище флагов**: объект `Flag`, `FlagSet` с `seq[Flag]` + индексные таблицы `byLong`/`byShort`, `add`/`checkAdd`/`findLong`/`findShort`, `persistentFlags` для наследования. |
| `commands/arg_limits.nim` | **ArgLimit**: границы `min`/`max`, конструкторы (`noArgs`, `exact`, `atLeast`, `atMost`, `between`), валидатор `holds`. |
| `exceptions.nim` | **Иерархия ошибок**: `CliError` (база), `ParsingFlagError` (флаг + raw + suggestions), `MissingFlagError` (флаг), `CliSettingError` (флаг), `UnknownCommandError` (word/command/available/suggestions), `ArgCountError` (got/min/max), конструкторы, форматтер `$`, `exitCode`, `printError`, `gracefulHandle`, `toCliError` для работы с Result. |
| `stdconv.nim` | **Встроенные парсеры**: концепт `CliValue` (`fromString(typedesc[T], string)`), `argHint` для help, перегрузки `fromString` для `int`, `uint`, `float`, `char`, `string`, `bool`, перечисления, `IpAddress`. |
| `pathutils.nim` | **Типы путей для флагов**: distinct `FreePath` (родитель существует, сам путь — нет), `DirPath`, `FilePath`, `SymPath`; `fromString` разрешает относительный путь от текущего каталога и проверяет его один раз, при вводе; `toPath`, `$`. |
| `definecmd.nim` | **Макрос в стиле cligen**: `defineCommand` строит команду из процедуры (`newCommand` + `addFlag` + `setRun`). Прагмы: `short`, `sep`, `help`, `aliases`, `persistent`, `hidden`, `deprecated`, `epilog`, `argsHint`. `Result[T, E]` пробрасывает `Err` и отбрасывает `T`. Код выхода — обычный `int`. Async задаётся вручную. |

> *Примечание для контрибьюторов: При обновлении этого файла, пожалуйста, синхронизируйте изменения в английской и русской версиях.*