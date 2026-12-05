## Прямой импорт command не даёт completionScript.
## A direct command import does not provide completionScript.

import std/unittest
import nimbra/commands/command

suite "command without completion":
  test "completionScript is not in the command module":
    check not compiles(block:
      discard newCommand("app").completionScript("bash"))
