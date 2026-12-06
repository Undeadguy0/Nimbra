# Hooks and async lifecycle

This example shows how Nimbra runs persistent hooks, a local command hook, and an async run handler in one deterministic `deploy` command. It is small on purpose so the lifecycle order is visible in a single run.

## Build and run

From the repository root:

```sh
nim c --path:src examples/hooks_async/src/hooks_async.nim
./examples/hooks_async/src/hooks_async deploy
```

## Sample output

```text
1. persistent pre  (root)
2. local pre       (deploy)
3. run             (async deploy)
4. persistent post (root)
```

## What to look at

- `app.setPersistentPreRun` / `app.setPersistentPostRun`: persistent hooks live on the root ancestor, so they wrap every selected child command.
- `deploy.setPreRun`: a local hook belongs to the selected command and runs inside the persistent frame, making inheritance/order explicit.
- Hook order: ancestor persistent pre -> local pre -> run -> persistent post (persistent post runs nearest-ancestor-first when there are several ancestors).
- `deploy.setRun` returns `Future[void] {.async.}`: async handlers run through `executeAsync`; the sync execute API rejects async handlers/hooks with `CliSettingError` because the caller owns the event loop.
- `waitFor app.executeAsync()` in `when isMainModule`: the caller decides when to wait/drive the async run.

## Docs

- Main README section: "Hook order" and "Async handlers" (`README.md`, lines 223-256).
- Future guide page: `docs/guide/hooks-and-async.md` (reference; docs page may be added later).
