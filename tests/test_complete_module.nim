## completion — отдельный модуль, не include.
## completion is its own module, not an include.

import std/strutils
import std/unittest
import nimbra/commands/command
import nimbra/commands/complete
import nimbra/commands/flag

suite "completion module":
  test "a direct import builds a script":
    let root = newCommand("app")
    root.add newCommand("serve", aliases = @["s"])
    check "_app_completion" in root.completionScript(shBash)
    check "serve" in root.completionScript(shNushell)
    check root.completionScript("bash") == root.completionScript(shBash)
    check root.subcommands.len == 1
    check root.subcommands[0].aliases == @["s"]
    check root.flagSet.len == 0
