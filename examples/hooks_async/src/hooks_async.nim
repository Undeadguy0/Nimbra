## Lifecycle showcase: persistent hooks, hook order, and async run.
##
## A persistent hook is registered on an ancestor and runs for commands selected
## below it. A local hook is registered on the selected command itself.
##
## Build and run (from repository root):
##   nim c --path:src examples/hooks_async/src/hooks_async.nim
##   ./examples/hooks_async/src/hooks_async deploy
##
## Expected output:
##   1. persistent pre  (root)
##   2. local pre       (deploy)
##   3. run             (async deploy)
##   4. persistent post (root)

import std/asyncdispatch
import nimbra

when isMainModule:
  let
    app = newCommand("app", help = "Lifecycle showcase")
    deploy = newCommand("deploy", help = "Run the async deploy step")

  # Persistent hooks form the outer frame around a selected descendant.
  # They are inherited by child commands, which is why they are attached to
  # `app` here instead of `deploy`.
  #
  # Hook order for `app deploy`:
  #   1. persistent pre-run of ancestors, root first
  #   2. local pre-run of the selected command
  #   3. run
  #   4. local post-run of the selected command
  #   5. persistent post-run of ancestors, nearest first
  # Only the hooks on the selected path run; unrelated branches stay silent.
  #
  # The selected command's own persistent hook would not run; ancestor hooks do.
  # With multiple ancestors, persistent pre runs root->leaf and persistent post
  # runs leaf->root (nearest ancestor first).
  # Post hooks also run when `run` raises (the run error is reported). A pre
  # error skips run and post hooks.
  # Help/version are handled before async dispatch, so they do not need waitFor.
  app.setPersistentPreRun proc(args: seq[string]) =
    echo "1. persistent pre  (root)"

  app.setPersistentPostRun proc(args: seq[string]) =
    echo "4. persistent post (root)"

  # Local hook on the child command: it runs only for `deploy`, inside the
  # persistent frame. This makes inheritance/order visible in one invocation:
  # inherited persistent pre -> local pre -> run -> persistent post.
  deploy.setPreRun proc(args: seq[string]) =
    echo "2. local pre       (deploy)"

  deploy.setRun proc(args: seq[string]): Future[void] {.async.} =
    # Async run handlers are supported only through executeAsync/tryExecuteAsync.
    # The sync API (execute/executeCode) rejects them with CliSettingError
    # ("async run handler requires executeAsync") instead of calling waitFor
    # implicitly, because the caller owns the event loop and decides when to wait.
    #
    # That keeps control explicit:
    #   waitFor app.executeAsync(@["deploy"])  # ok
    #   app.execute(@["deploy"])               # raises CliSettingError
    #
    # executeAsync can also run a normal sync handler; the async requirement is
    # only in the other direction (sync execute cannot run async handlers/hooks).
    echo "3. run             (async deploy)"

  # Register the child after hooks/handler are set up, then dispatch from root.
  # The root sees the full argv and picks `deploy` as the selected command.
  app.add deploy

  # executeAsync parses, runs sync/async hooks in order, then awaits the async
  # run handler. waitFor bridges it into synchronous main.
  # Passing no args uses commandLineParams(), so `./hooks_async deploy` works.
  discard waitFor app.executeAsync()
