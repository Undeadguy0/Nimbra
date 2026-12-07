# Examples

Small, self-contained programs that show Nimbra patterns. Build and run from the repository root. On Windows, use `examples\<name>\src\<name>.exe` instead of `./examples/<name>/src/<name>`.

## Platform notes

- The snippets use POSIX shell syntax (`./`, `$?`, `mkdir -p`).
- On Windows PowerShell, run the produced `.exe` and check `$LASTEXITCODE` instead of `$?`.
- Where an example needs a filesystem setup, the example README gives the PowerShell variant.

| Example | Demonstrates | Build / run | Docs |
| --- | --- | --- | --- |
| `hello` | Minimal command, bool flag, optional positional arg, default in handler | `nim c --path:src examples/hello/src/hello.nim`<br>`./examples/hello/src/hello Ann` | `docs/guide/hello.md` |
| `notes` | Persistent root flag, aliases, `seq` flag + separator, `changed()`, custom `CliError` | `nim c --path:src examples/notes/src/notes.nim`<br>`./examples/notes/src/notes --data examples/notes/notes.json ls` | `docs/guide/notes.md` |
| `complete` | Shell completion: static/dynamic args, `Literal` flag, flag completions, directives | `nim c --path:src examples/complete/src/complete.nim`<br>`./examples/complete/src/complete __complete deploy ""` | `docs/guide/completion.md` |
| `errors` | `raise` vs `Result` vs exit code, `tryExecute*`, single `executeOrQuit()` boundary | `nim c --path:src examples/errors/src/errors.nim`<br>`./examples/errors/src/errors try` | `docs/guide/error-handling.md` |
| `hooks_async` | Persistent/local hooks, hook order, async `setRun` with `executeAsync` | `nim c --path:src examples/hooks_async/src/hooks_async.nim`<br>`./examples/hooks_async/src/hooks_async deploy` | `docs/guide/hooks-and-async.md` |
| `paths` | Typed path flags (`DirPath`/`FilePath`/`SymPath`/`FreePath`), parse-time validation | `nim c --path:src examples/paths/src/paths.nim`<br>`./examples/paths/src/paths --dir work --file work/input.txt --out work/result.txt` | `docs/guide/path-flags.md` |
| `config` | JSON-config defaults pattern (pre-scan argv, config before registration) | `nim c --path:src examples/config/src/config.nim`<br>`./examples/config/src/config serve --config examples/config/app.json` | `docs/guide/config-pattern.md` |
| `simple_calc` | `defineCommand`, required enum flag, positional `args`, `argLimit`, custom error | `nim c --path:src examples/simple_calc/src/simple_calc.nim`<br>`./examples/simple_calc/src/simple_calc -o Add 1 2.5` | `docs/guide/define-command.md` |
