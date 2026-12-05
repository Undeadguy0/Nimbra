## Фикстура: executeOrQuit с silenceErrors. Не тест.
## Fixture: executeOrQuit with silenceErrors. Not a test.

import nimbra

let root = newCommand("app")
root.add newCommand("child")
root.silenceErrors = true
root.executeOrQuit()
