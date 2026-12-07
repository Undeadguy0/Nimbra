# Hooks and async

Hooks wrap the run handler with setup and teardown. Nimbra has local hooks on
the selected command and persistent hooks inherited from ancestors. Both come in
sync and async forms.

Source: [`examples/hooks_async`](../../examples/hooks_async/README.md).

## Hook order

For `app mid leaf` the hooks run in this order:

1. `setPersistentPreRun` of the ancestors, root first: `app`, then `mid`. The
   selected command's own persistent hook does **not** run, and every ancestor's
   hook runs, not just the nearest one (Cobra differs on both points).
2. `setPreRun` of `leaf`.
3. `setRun` of `leaf`.
4. `setPostRun` of `leaf`.
5. `setPersistentPostRun` of the ancestors, nearest first: `mid`, then `app`.

Steps 4-5 also run when `setRun` raises. Every post-hook runs even if an earlier
one raised; the error of `setRun` is the one reported, and without it, the first
post-hook error. When a pre-hook raises, neither `setRun` nor the post-hooks run.

Only the hooks on the selected path run; unrelated branches stay silent.

## Example

```nim
import std/asyncdispatch
import nimbra

let
  app = newCommand("app", help = "Lifecycle showcase")
  deploy = newCommand("deploy", help = "Run the async deploy step")

app.setPersistentPreRun proc(args: seq[string]) =
  echo "1. persistent pre  (root)"

app.setPersistentPostRun proc(args: seq[string]) =
  echo "4. persistent post (root)"

deploy.setPreRun proc(args: seq[string]) =
  echo "2. local pre       (deploy)"

deploy.setRun proc(args: seq[string]): Future[void] {.async.} =
  echo "3. run             (async deploy)"

app.add deploy

when isMainModule:
  discard waitFor app.executeAsync()
```

```text
$ ./app deploy
1. persistent pre  (root)
2. local pre       (deploy)
3. run             (async deploy)
4. persistent post (root)
```

## Async run handlers

`setRun` accepts:

- `proc(args: seq[string]): Future[void]`
- `proc(args: seq[string]): Future[int]`

One command has one run handler: setting a new one clears the previous sync or
async handler.

- `executeAsync` / `tryExecuteAsync` parse, print help and version, check the
  command and the arguments, run the synchronous hooks, and await the async
  handler. A synchronous handler works here too.
- `execute` / `executeCode` never call `waitFor`. An async handler raises
  `CliSettingError` with the message
  `async run handler requires executeAsync`.
- Hooks may be synchronous or async. Async hooks are `setPreRunAsync`,
  `setPostRunAsync`, `setPersistentPreRunAsync`, and
  `setPersistentPostRunAsync` (`proc(args: seq[string]): Future[void]`).
- `executeAsync` awaits an async hook and calls the sync hook when the async one
  is not set. The order and the error priority match the sync hooks: a pre error
  skips run and post; every post hook runs; the run error wins over a post error.
- `execute` / `executeCode` raise `CliSettingError`
  (`async hook requires executeAsync`) when the path would run an async hook.
  That includes a local async hook on the selected command and a persistent async
  hook on an ancestor.
- `setRun` does not clear hooks.
- Help and version do not need the async dispatcher.
- `tryExecuteAsync` catches only `CliError`, same as `tryExecuteCode`, including
  a `CliError` raised from a hook.

Minimal async dispatch:

```nim
import nimbra
import std/asyncdispatch

let app = newCommand("app")
app.setRun proc(args: seq[string]): Future[void] {.async.} =
  discard

discard waitFor app.executeAsync()
```

The caller owns the event loop: the library never calls `waitFor` implicitly.
That keeps the sync and async APIs predictable and lets a test or a host
application decide when to drive the futures.

## See also

- [Error handling](error-handling.md) — error priority and exit codes.
- [Commands and flags](commands.md) — `setRun` overloads.
- [Example source](../../examples/hooks_async/src/hooks_async.nim).
