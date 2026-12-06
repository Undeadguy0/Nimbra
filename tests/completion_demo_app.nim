## Фикстурное приложение для интеграционных тестов completion.
## Fixture application for completion integration tests.
##
## Корень `demo` содержит команды с разными источниками значений, скрытую и
## устаревшую команды, ошибку в callback и обработчики `run`, которые пишут
## маркер. Второй бинарник собирается с `-d:withUserCompletion` и добавляет
## пользовательскую команду `completion`, перекрывающую встроенную.
##
## The `demo` root holds commands with different value sources, a hidden and a
## deprecated command, a failing callback, and `run` handlers that write a
## marker. The second binary is built with `-d:withUserCompletion` and adds a
## user `completion` command that overrides the built-in one.

import std/options
import std/os
import std/strutils
import ../src/nimbra

literalType DemoEnv, @["dev", "stage", "prod"]

# Nim 2.4.2 loses the generic `fromString` for `Literal` when another module
# instantiated `Literal` first. A local concrete overload keeps the fixture
# compilable inside the combined test binary without changing the library.
# Nim 2.4.2 loses the generic `fromString` for `Literal` when another module
# instantiated `Literal` first. A local concrete overload keeps the fixture
# compilable inside the combined test binary without changing the library.
proc fromString(_: typedesc[DemoEnv], raw: string): DemoEnv =
  if raw notin ["dev", "stage", "prod"]:
    raise newException(ValueError, "invalid literal value: " & raw)
  DemoEnv(raw)

var
  deployEnv: DemoEnv
  deployForce: bool
  serveConfig: FilePath
  serveDir: DirPath
  serveExt: string
  secretToken: string
  oldValue: string
  runValue: string

proc marker(name: string) =
  ## Дописывает имя команды в `DEMO_MARKER`, если переменная задана.
  ## Appends the command name to `DEMO_MARKER` when the variable is set.
  let path = getEnv("DEMO_MARKER")
  if path.len == 0:
    return
  var f: File
  if open(f, path, fmAppend):
    try:
      f.writeLine(name)
    finally:
      f.close()

proc branchCompletion(ctx: CompletionContext): CompletionResult =
  ## Ветки для `checkout`: пробел, двоеточие и заглавная буква.
  ## Branches for `checkout`: a space, a leading colon, and an uppercase letter.
  discard ctx
  completionResult(
    [
      completion("main", "main branch"),
      completion("feature/login", "feature branch"),
      completion("release branch", "branch with a space"),
      completion(":colon-branch", "branch starting with a colon"),
      completion("Dev", "capitalized branch"),
    ],
    {cdNoFileComp, cdNoSpace},
  )

proc extCompletion(ctx: CompletionContext): CompletionResult =
  ## `--ext` не перечисляет значения: только фильтр файлов по расширениям.
  ## An empty value list clears static values; the result is a file filter.
  ## `--ext` lists no values: only a file filter by extension.
  discard ctx
  completionResult(newSeq[Completion](), {cdFilterFileExt}, ["rs", "ts"])

proc boomCompletion(ctx: CompletionContext): CompletionResult =
  discard ctx
  raise newException(ValueError, "boom callback")

proc buildDemoRoot*(withUserCompletion = false): Command =
  ## Собирает дерево `demo`. Переменные модульные: их адреса должны жить
  ## столько же, сколько дерево.
  ## Builds the `demo` tree. The variables are module-level because their
  ## addresses must outlive the tree.
  result = newCommand(
    "demo",
    help = "completion fixture",
    aliases = @[],
  )
  result.version = "9.9.9"

  let preset = newCommand("preset", help = "select a preset")
  preset.setValidArgs(["fast", "safe", "custom"])
  preset.setRun proc(args: seq[string]) = marker("preset")
  result.add preset

  let deploy = newCommand(
    "deploy", help = "deploy a release", aliases = @["d"]
  )
  deploy.addFlag("env", deployEnv, short = some('e'), help = "deployment environment")
  deploy.addFlag("force", deployForce, short = some('f'), help = "skip checks")
  # Literal already provides dev/stage/prod; descriptions replace the static list.
  # Literal уже даёт dev/stage/prod; описания заменяют статический список.
  deploy.setFlagCompletion(
    "env",
    [
      completion("dev", "development"),
      completion("stage", "staging"),
      completion("prod", "production"),
    ],
  )
  deploy.setRun proc(args: seq[string]) = marker("deploy")
  result.add deploy

  let checkout = newCommand("checkout", help = "switch branches")
  checkout.setValidArgsFunction(branchCompletion)
  checkout.setRun proc(args: seq[string]) = marker("checkout")
  result.add checkout

  let serve = newCommand("serve", help = "start the server")
  serve.addFlag("config", serveConfig, required = true, help = "config file")
  serve.addFlag("dir", serveDir, help = "working directory")
  serve.addFlag("ext", serveExt, help = "source extension")
  # An empty static list means "no values"; the full function supplies the filter.
  # Пустой статический список означает «нет значений»; фильтр даёт функция.
  serve.setFlagCompletion("ext", newSeq[Completion]())
  serve.setFlagCompletion("ext", extCompletion)
  serve.setRun proc(args: seq[string]) = marker("serve")
  result.add serve

  let secret = newCommand("secret", help = "hidden command", hidden = true)
  secret.addFlag("token", secretToken, hidden = true, help = "hidden token")
  secret.setValidArgs(["classified"])
  secret.setRun proc(args: seq[string]) = marker("secret")
  result.add secret

  let old = newCommand(
    "old", help = "deprecated command", deprecated = "use preset"
  )
  old.addFlag("value", oldValue, deprecated = "use --env")
  old.setValidArgs(["legacy"])
  old.setRun proc(args: seq[string]) = marker("old")
  result.add old

  let boom = newCommand("boom", help = "failing completion")
  boom.setValidArgsFunction(boomCompletion)
  boom.setRun proc(args: seq[string]) = marker("boom")
  result.add boom

  let run = newCommand("run", help = "write a marker")
  run.addFlag("value", runValue, help = "a value")
  run.setRun proc(args: seq[string]) = marker("run")
  result.add run

  if withUserCompletion:
    let completion = newCommand("completion", help = "user completion")
    completion.setRun proc(args: seq[string]) =
      marker("user-completion")
      echo "user completion ran"
    result.add completion

when isMainModule:
  const userCompletion = defined(withUserCompletion)
  buildDemoRoot(withUserCompletion = userCompletion).executeOrQuit()
