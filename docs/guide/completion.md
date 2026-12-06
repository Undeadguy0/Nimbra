# Completion

`import nimbra` installs dynamic completion. The program answers two reserved
entry points before parsing, before hooks, and before `run`:

- `__complete ...` — the protocol the generated scripts call on `<TAB>`.
- `completion <shell>` — prints a script for `bash`, `zsh`, `fish`, `pwsh`, or
  `nu`.

A user command or alias named `completion` overrides the built-in one;
`__complete` stays reserved. `completion` with no argument, an unknown shell, or
more than one argument prints a usage line to stderr and exits 2.
`completion --help` prints help and exits 0.

The scripts do not embed positional or flag values: they ask the running
program, so subcommands, aliases, flags, and values always match the current
binary. Hidden and deprecated commands and flags are omitted, automatic help and
version are added when available, and no `--flag=` token is emitted for Nushell.

Source: [`examples/complete`](../../examples/complete/README.md).

## Protocol output

`__complete` prints one candidate per line as `value<TAB>description`. The last
line is always `:` plus comma-separated directive tokens. An empty result is a
single `:`.

```text
$ deploy __complete remote ""
dev
prod
:nofile
$ deploy __complete -
--env
-e
--help
-h
:nofile
```

## Positional values: `validArgs` and `validArgsFunction`

- `setValidArgs(values)` stores static positional values. Use strings or
  `Completion(value, description)` entries; empty values are dropped, duplicates
  keep the first occurrence. The default directives are `{cdNoFileComp}`. An
  empty array clears the list and the function.
- `setValidArgs(SomeEnum)` uses the enum names.
- `setValidArgs(DirPath)` / `setValidArgs(FilePath)` use the path directives.
- A type with no values, directives, or extensions is a compile error.
- `setValidArgsFunction(fn)` replaces the list. A
  `proc(ctx: CompletionContext): seq[Completion]` gets `{cdNoFileComp}` and
  cannot set directives; a full `CompletionFunc` returns `CompletionResult` and
  controls directives and extensions.
- A callback that raises produces `{cdError}` plus a diagnostic on stderr;
  `__complete` still exits 0 so the shell does not report a failure.
- `clearValidArgs` removes the list, function, directives, and extensions.
- The fields `validArgs`, `validArgsFunction`, `validArgsDirectives`, and
  `validArgsFileExts` are public.

```nim
import nimbra

let app = newCommand("app")
app.setValidArgs([
  completion("web", "web frontend"),
  completion("api", "JSON API"),
])

let pick = newCommand("pick")
pick.setValidArgsFunction proc(ctx: CompletionContext): CompletionResult =
  completionResult(
    [completion(ctx.current & "-one"), completion(ctx.current & "-two")],
    directives = {cdNoFileComp, cdKeepOrder},
  )
```

## Flag values: `setFlagCompletion`

`setFlagCompletion` resolves the flag by long name, alias, `--name`, short name,
or `-s`, rejects an unknown or bool flag with `CliSettingError`, and then stores
the completion for the flag and its persistent copies in the whole subtree.

- A registration made before `add` is copied to a child added later.
- A registration on a child does not touch parents or siblings.

```nim
import std/options
import nimbra

var env = "dev"
var config = ""
let app = newCommand("app")
app.addFlag("env", env, short = some('e'), default = some("dev"))
app.addFlag("config", config)

app.setFlagCompletion("env", [
  completion("dev", "local"),
  completion("staging", "pre-production"),
  completion("prod", "production"),
])
app.setFlagCompletion("config",
  proc(ctx: CompletionContext): CompletionResult =
    discard ctx
    completionResult(["app.toml"], directives = {cdFilterFileExt},
                     fileExts = ["toml", "yaml"]))
```

A flag whose type is an enum or a path gets completion values or directives
without a call. An explicit `setFlagCompletion` overrides them;
`clearFlagCompletion` removes the completion and does not restore the automatic
one. The function forms follow `setValidArgsFunction`: a list gets
`{cdNoFileComp}`, while a `CompletionFunc` controls the result.

## `Literal` and `Choice`

`Literal[V]` is a `distinct string` whose allowed values are the static list `V`.
`literalType Name, @[...]` creates a hidden constant and
`type Name = Literal[const]`.

`Choice[E, style]` is an enum value rendered to a CLI string with `NameStyle`
(`nsAsIs`, `nsLower`, `nsCamelCase`, `nsPascalCase`, `nsSnakeCase`,
`nsKebabCase`, `nsScreamingSnakeCase`). `intoLiteral(E, style)` renders an enum
for use as a `const` list.

Both types provide:

- `fromString` (`ValueError`, which the parser turns into `ParsingFlagError`);
- `$`;
- `argHint` (`a|b|c`);
- automatic completions (`{cdNoFileComp}`);
- the compile-time constructors `literal(T, "a")` and `choice(T, "a")`;
- `toEnum` for `Choice`.

Validation is a compile error: an empty list, an empty value, a `|` inside a
value, duplicate literal values, and rendered enum names that collide are all
rejected on first use.

```nim
import nimbra

literalType Env, @["dev", "stage", "prod"]

type Format = enum
  fmtJson = "json"
  fmtYaml = "yaml"

const formats = intoLiteral(Format, nsKebabCase)
type FormatArg = Literal[formats]

type Level = enum
  lvDebug = "debug"
  lvInfo = "info"
  lvWarn = "warn"

type LevelArg = Choice[Level, nsLower]

var env: Env
var format: FormatArg
var level: LevelArg
let app = newCommand("app")
app.addFlag("env", env)
app.addFlag("format", format)
app.addFlag("level", level)

doAssert $literal(Env, "dev") == "dev"
doAssert $choice(LevelArg, "info") == "info"
```

## Directives

| Directive | Protocol token | Effect |
|-----------|----------------|--------|
| `cdNoFileComp` | `nofile` | no file completion |
| `cdNoSpace` | `nospace` | do not append a space; best-effort |
| `cdFilterDirs` | `dirs` | only directories |
| `cdFilterFiles` | `files` | only files |
| `cdFilterFileExt` | `ext=nim,nims` | only these extensions; requires `fileExts` |
| `cdKeepOrder` | `keeporder` | do not sort candidates |
| `cdError` | `error` | callback failed; show no candidates |

`validateDirectives` turns conflicts into `cdError` with a diagnostic:

- `cdNoFileComp` with a file or directory filter;
- `cdFilterDirs` together with `cdFilterFiles`;
- `cdFilterFileExt` without extensions.

`fileExts` without `cdFilterFileExt` is ignored. The last line of the protocol is
always `:` plus comma-separated tokens, so an empty result is a single `:`.

## Shell scripts and installation

```sh
# bash (bash-completion, or source it from ~/.bashrc)
deploy completion bash > ~/.local/share/bash-completion/completions/deploy

# zsh (needs compinit and a writable fpath directory)
deploy completion zsh > "${fpath[1]}/_deploy"

# fish
deploy completion fish > ~/.config/fish/completions/deploy.fish

# PowerShell 7+ (add to $PROFILE to keep it)
deploy completion pwsh | Out-String | Invoke-Expression

# Nushell 0.116+ (autoload directory)
deploy completion nu | save -f ($nu.user-autoload-dirs | first | path join deploy.nu)
```

Sources work too: `source <(deploy completion bash)`,
`source <(deploy completion zsh)` after `compinit`, and
`deploy completion fish | source`.

### Shell limits

| Shell | Limits |
|-------|--------|
| bash | 3.2+; `COMPREPLY` has no per-item descriptions; `nospace` is best-effort via `compopt`; `keeporder` needs bash 4.4+ |
| zsh | descriptions and `nospace` work; requires `compinit` |
| fish | descriptions work; `nospace` is not supported; `-k` keeps order |
| PowerShell | 7+ only (5.1 unsupported); `nospace` and `keeporder` have no per-invocation switch and order is returned as-is |
| Nushell | 0.116+; one `extern` per command path; no `--flag=` tokens; the script implements file completion itself |

### `completionScript`

`completionScript(root, shell)` returns a script without printing it. `shell` is
`shBash`, `shZsh`, `shFish`, `shPwsh`, or `shNushell`, or the strings `"bash"`,
`"zsh"`, `"fish"`, `"pwsh"` / `"powershell"`, `"nushell"` / `"nu"`.

An unknown shell, or a root with an empty name, raises `CliSettingError`. It
comes from `nimbra` or from `nimbra/commands/complete`; a direct
`import nimbra/commands/command` does not provide it.

## Manual dispatch

The built-in `completion` and `__complete` are enough with `execute` /
`executeOrQuit`. Manual dispatch is only needed by a custom entry point that does
its own argument handling. Keep everything else on `executeOrQuit`, so
`__complete` still reaches the installed invoker.

```nim
import nimbra
import std/os

let app = newCommand("app")
let params = commandLineParams()
if params.len > 0 and params[0] == "completion":
  let args = if params.len > 1: params[1 .. ^1] else: newSeq[string]()
  quit runCompletionCommand(app, args)
app.executeOrQuit()
```

## Example

```sh
nim c --path:src examples/complete/src/complete.nim

./examples/complete/src/complete deploy api --env prod --format json
./examples/complete/src/complete __complete deploy ""
./examples/complete/src/complete __complete deploy --env ""
./examples/complete/src/complete __complete status "w"
./examples/complete/src/complete __complete deploy --workdir ""
```

```text
$ ./examples/complete/src/complete __complete deploy ""
api
web
worker
:nofile

$ ./examples/complete/src/complete __complete deploy --env ""
dev	local development
staging	pre-production
prod	production
:nofile

$ ./examples/complete/src/complete __complete deploy --workdir ""
:dirs

$ ./examples/complete/src/complete __complete status "w"
web	web frontend
worker	background worker
:nofile
```

## See also

- [Help and version](help-and-version.md) — `--help` wins over completion.
- [Parsing rules](parsing.md) — how the selected command is found.
- [Example source](../../examples/complete/src/complete.nim).
- [Completion types reference](../../src/commands/completion_types.nim).
