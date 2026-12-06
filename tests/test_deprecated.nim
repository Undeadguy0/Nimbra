## Устаревшие команды и флаги: предупреждение в root.err, скрытие из help.
## Deprecated commands and flags: a warning on root.err, hidden from help.

import std/os
import std/strutils
import std/unittest
import results
import nimbra

suite "deprecated commands and flags":
  test "a deprecated command runs and warns on every launch":
    let path = getTempDir() / "nimbra-dep-cmd.txt"
    var ran = 0
    let root = newCommand("app")
    let old = newCommand("retired", deprecated = "use fresh")
    old.setRun proc(args: seq[string]) =
      inc ran
    root.add old
    let f = open(path, fmWrite)
    root.err = f
    check root.tryExecute(@["retired"]).isOk
    check root.tryExecute(@["retired"]).isOk
    check ran == 2
    f.flushFile()
    f.close()
    check readFile(path) ==
      "Command \"retired\" is deprecated: use fresh\n" &
      "Command \"retired\" is deprecated: use fresh\n"
    removeFile(path)

  test "a deprecated flag parses once per parse and stays changed":
    let path = getTempDir() / "nimbra-dep-flag.txt"
    var legacy = false
    let root = newCommand("app")
    root.addFlag("legacy", legacy, aliases = @["old"], deprecated = "use --new")
    root.setRun proc(args: seq[string]) = discard
    let f = open(path, fmWrite)
    root.err = f
    let parsed = root.parse(@["--legacy", "--old"])
    check parsed.changed("legacy")
    check parsed.changed("old")
    check legacy
    discard root.parse(@["--old"])
    f.flushFile()
    f.close()
    check readFile(path) ==
      "Flag --legacy is deprecated: use --new\n" &
      "Flag --legacy is deprecated: use --new\n"
    removeFile(path)

  test "an unused deprecated flag does not warn":
    let path = getTempDir() / "nimbra-dep-quiet.txt"
    var legacy = false
    let root = newCommand("app")
    root.addFlag("legacy", legacy, deprecated = "use --new")
    root.setRun proc(args: seq[string]) = discard
    let f = open(path, fmWrite)
    root.err = f
    check root.tryExecute(@[]).isOk
    f.flushFile()
    f.close()
    check readFile(path) == ""
    removeFile(path)

  test "deprecated command and flag are omitted from help":
    var legacy = false
    let root = newCommand("app")
    root.addFlag("legacy", legacy, persistent = true, deprecated = "use --new")
    root.addFlag("keep", legacy, help = "kept")
    let old = newCommand("retired", help = "gone", deprecated = "use fresh")
    let serve = newCommand("serve", help = "stay")
    root.add old
    root.add serve
    let text = root.helpText()
    check "retired" notin text
    check "--legacy" notin text
    check "serve" in text
    check "--keep" in text
    let only = newCommand("app")
    only.add newCommand("retired", deprecated = "use fresh")
    check "Commands:" notin only.helpText()
    let child = newCommand("child")
    root.add child
    check "--legacy" notin root.helpText(@["child"])

  test "deprecated names are omitted from completion":
    var legacy = false
    let root = newCommand("app")
    root.addFlag("legacy", legacy, deprecated = "use --new")
    root.addFlag("keep", legacy)
    root.add newCommand("retired", deprecated = "use fresh")
    root.add newCommand("serve")
    # Динамические скрипты не несут дерева; Nushell-`extern` показывает,
    # что скрытые имена не попали в сигнатуры.
    # Dynamic scripts carry no tree; the Nushell `extern` shows that
    # deprecated names did not reach the signatures.
    let nu = root.completionScript(shNushell)
    check "serve" in nu
    check "--keep" in nu
    check "retired" notin nu
    check "--legacy" notin nu
    for shell in [shBash, shZsh, shFish, shPwsh]:
      check root.completionScript(shell).len > 0
