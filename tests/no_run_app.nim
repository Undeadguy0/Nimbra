## Фикстура для help команд без run. Не тест.
## Fixture for help of commands without a run. Not a test.

import nimbra

let
  root = newCommand("app", help = "app help")
  leaf = newCommand("leaf", help = "leaf help")
  group = newCommand("group", help = "group help")
  run = newCommand("run", help = "run help")
root.add leaf
root.add group
group.add newCommand("real", help = "real help")
run.setRun proc(args: seq[string]) =
  echo "ran"
root.add run
root.executeOrQuit(prefix = "app: error: ")
