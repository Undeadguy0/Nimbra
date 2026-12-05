## Async run: executeAsync ждёт, sync API не вызывает waitFor.
## Async run: executeAsync waits, the sync API does not call waitFor.

import std/asyncdispatch
import std/strutils
import std/unittest
import results
import nimbra

suite "async run":
  test "executeAsync runs Future[void]":
    var ran = false
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]): Future[void] {.async.} =
      ran = true
    check waitFor(cmd.executeAsync(@[])) == 0
    check ran

  test "executeAsync returns Future[int]":
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]): Future[int] {.async.} =
      7
    check waitFor(cmd.executeAsync(@[])) == 7

  test "executeCode rejects an async run":
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]): Future[void] {.async.} =
      discard
    expect CliSettingError:
      discard cmd.executeCode(@[])
    try:
      discard cmd.executeCode(@[])
    except CliSettingError as e:
      check e.msg == "async run handler requires executeAsync"

  test "executeAsync runs a sync handler":
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]): int =
      3
    check waitFor(cmd.executeAsync(@[])) == 3
    var ran = false
    cmd.setRun proc(args: seq[string]) =
      ran = true
    check waitFor(cmd.executeAsync(@[])) == 0
    check ran

  test "async run keeps sync hook order":
    var log: seq[string]
    let
      root = newCommand("app")
      leaf = newCommand("leaf")
    root.setPersistentPreRun proc(args: seq[string]) =
      log.add "pre-root"
    leaf.setPreRun proc(args: seq[string]) =
      log.add "pre"
    leaf.setRun proc(args: seq[string]): Future[void] {.async.} =
      log.add "run"
    leaf.setPostRun proc(args: seq[string]) =
      log.add "post"
    root.setPersistentPostRun proc(args: seq[string]) =
      log.add "post-root"
    root.add leaf
    check waitFor(root.executeAsync(@["leaf"])) == 0
    check log == @["pre-root", "pre", "run", "post", "post-root"]

  test "post hooks run when the async handler raises":
    var posts = 0
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]): Future[void] {.async.} =
      raise newException(ValueError, "boom")
    cmd.setPostRun proc(args: seq[string]) =
      inc posts
    expect ValueError:
      discard waitFor cmd.executeAsync(@[])
    check posts == 1

  test "tryExecuteAsync catches only CliError":
    let cmd = newCommand("app")
    cmd.setRun proc(args: seq[string]): Future[int] {.async.} =
      raise newCliError("nope")
    let caught = waitFor cmd.tryExecuteAsync(@[])
    check caught.isErr
    check caught.error.msg.startsWith("nope")
    cmd.setRun proc(args: seq[string]): Future[void] {.async.} =
      raise newException(ValueError, "boom")
    expect ValueError:
      discard waitFor cmd.tryExecuteAsync(@[])

  test "help and version on an async command stay synchronous":
    let cmd = newCommand("app")
    cmd.version = "1.2.3"
    cmd.setRun proc(args: seq[string]): Future[void] {.async.} =
      raise newException(ValueError, "should not run")
    check cmd.isRunnable
    check cmd.tryExecute(@["--help"]).isOk
    check cmd.tryExecute(@["--version"]).isOk
    let helped = cmd.tryExecuteCode(@["-h"])
    check helped.isOk
    check helped.get == 0

  test "setRun replaces the previous handler":
    var n = 0
    let cmd = newCommand("app")
    check cmd.isRunnable == false
    cmd.setRun proc(args: seq[string]) =
      inc n
    cmd.setRun proc(args: seq[string]): Future[void] {.async.} =
      n += 10
    check cmd.isRunnable
    check waitFor(cmd.executeAsync(@[])) == 0
    check n == 10
    expect CliSettingError:
      discard cmd.executeCode(@[])
    cmd.setRun proc(args: seq[string]): int =
      4
    check cmd.executeCode(@[]) == 4
    check waitFor(cmd.executeAsync(@[])) == 4
    check n == 10
