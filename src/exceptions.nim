import std/options
import commands/suggest

## Иерархия ошибок CLI.
##
## Движок кидает только `ref` наследников `CliError`. Печать и `quit`
## делает `gracefulHandle`, и звать его имеет право только `executeOrQuit`.
##
## CLI error hierarchy.
##
## The engine raises only `ref` descendants of `CliError`. Printing and `quit`
## live in `gracefulHandle`, and only `executeOrQuit` may call it.

type
  CliError* = object of CatchableError
    code*: int
      ## Код выхода процесса. 0 — «не задан»: см. `exitCode`.
      ## Process exit code. 0 means "not set": see `exitCode`.
  ParsingFlagError* = object of CliError
    ## Значение в argv было, но `fromString` его не принял.
    ## A value was present in argv, but `fromString` rejected it.
    flag*: string
    raw*: string
    isShort*: bool
      ## `flag` — однобуквенное короткое имя из argv (`-z`), а не длинное.
      ## Так бывает у неизвестного короткого флага: длинного имени нет.
      ## `flag` is a one-letter short name from argv (`-z`), not a long one.
      ## That happens for an unknown short flag: there is no long name.
    suggestions*: seq[string]
      ## Подсказки для `unknown flag`. Пусто у короткого флага и у ошибки значения.
      ## Hints for `unknown flag`. Empty for a short flag and for a bad value.

  MissingFlagError* = object of CliError
    ## Обязательного флага в argv не было. Поля `raw` нет:
    ## пустая строка здесь значила бы «значение было пустым».
    ## A required flag was absent from argv. There is no `raw` field:
    ## an empty string would mean the value was present and empty.
    flag*: string

  CliSettingError* = object of CliError
    ## Ошибка сборки дерева, до запуска. `flag` пустой, если это не флаг.
    ## Tree setup failed, before launch. `flag` is empty when this is not a flag.
    flag*: string

  UnknownCommandError* = object of CliError
    ## У выбранной команды есть подкоманды, но нет своего run, а первый
    ## позиционный не совпал ни с одной из них.
    ## The selected command has subcommands and no run of its own, and the
    ## first positional matched none of them.
    word*: string
      ## Слово из argv. `name` занят полем `Exception`.
      ## The word from argv. `name` is taken by an `Exception` field.
    command*: string
      ## Имя команды, у которой искали. / Name of the command searched.
    available*: seq[string]
      ## Имена подкоманд в порядке регистрации, без алиасов.
      ## Subcommand names in registration order, without aliases.
    suggestions*: seq[string]
      ## Канонические имена, которые могли иметься в виду. Не больше трёх.
      ## Canonical names that might have been meant. At most three.

  ArgCountError* = object of CliError
    ## Число позиционных не попало в `ArgLimit` выбранной команды.
    ## The positional count missed the selected command's `ArgLimit`.
    got*: uint
    min*: uint
    max*: Option[uint]

proc newCliError*(msg: string, code = 0): ref CliError =
  ## Ошибка приложения со своим кодом выхода (`code` > 0).
  ## An application error with its own exit code (`code` > 0).
  result = newException(CliError, msg)
  result.code = code

proc newParsingFlagError*(
    msg: string, raw = "", flag = "", isShort = false,
    suggestions: seq[string] = @[]
): ref ParsingFlagError =
  ## `flag` обычно дописывает `onValue`: `fromString` имя флага не знает.
  ## `suggestions` заполняет неизвестный длинный флаг.
  ## `onValue` usually fills `flag`: `fromString` does not know the flag name.
  ## `suggestions` is filled for an unknown long flag.
  result = newException(ParsingFlagError, msg)
  result.raw = raw
  result.flag = flag
  result.isShort = isShort
  result.suggestions = suggestions

proc newMissingFlagError*(msg: string, flag: string): ref MissingFlagError =
  result = newException(MissingFlagError, msg)
  result.flag = flag

proc newCliSettingError*(msg: string, flag = ""): ref CliSettingError =
  result = newException(CliSettingError, msg)
  result.flag = flag

proc joinComma(items: seq[string]): string =
  for i, item in items:
    if i > 0:
      result.add ", "
    result.add item

proc unknownCommandMessage*(
    name, command: string, available, suggestions: seq[string]
): string =
  result = "unknown command '" & name & "'"
  if command.len > 0:
    result.add " for '" & command & "'"
  if available.len > 0:
    result.add "; available: " & joinComma(available)
  if suggestions.len > 0:
    result.add "; did you mean: " & joinComma(suggestions) & "?"

proc newUnknownCommandError*(
    name, command: string, available: seq[string], candidates: seq[string] = @[]
): ref UnknownCommandError =
  ## `candidates` — пул для подсказок (имена, без алиасов в `available`).
  ## Пустой пул ищет среди `available`.
  ## `candidates` is the hint pool (names; `available` stays free of aliases).
  ## An empty pool searches `available`.
  let pool = if candidates.len > 0: candidates else: available
  let suggestions = suggest(name, pool)
  result = newException(
    UnknownCommandError, unknownCommandMessage(name, command, available, suggestions)
  )
  result.word = name
  result.command = command
  result.available = available
  result.suggestions = suggestions

proc newArgCountError*(
    msg: string, got: uint, min: uint, max: Option[uint]
): ref ArgCountError =
  result = newException(ArgCountError, msg)
  result.got = got
  result.min = min
  result.max = max

proc raiseCli*(msg: string, flag = "") {.noreturn.} =
  ## Регистрация команд и флагов. Не печатает и не завершает процесс.
  ## Command and flag registration. Does not print and does not exit the process.
  raise newCliSettingError(msg, flag)

proc toCliError*(e: ref CliError): ref CliError =
  ## Result-хук уже вернул ошибку движка. Тот же объект уходит в `raise`.
  ## A Result hook already returned an engine error. The same object is raised.
  e

proc toCliError*(msg: string): ref CliError =
  ## Result-хук вернул текст. Структура флага при этом не появляется.
  ## A Result hook returned text. No flag fields are attached.
  newException(CliError, msg)

proc `$`*(err: ref CliError): string =
  ## Читает потомка через каст к `ref`. Копия `err[]` для текста тоже
  ## увидела бы поля, но один способ каста меньше путает с записью обратно.
  ## Reads the descendant through a cast to `ref`. Copying `err[]` would
  ## also see the fields, but one cast is less confusing when writing them back.
  if err of ParsingFlagError:
    let e = (ref ParsingFlagError)(err)
    let dashes = if e.isShort: "-" else: "--"
    result = "Error parsing flag " & dashes & e.flag & " from '" & e.raw & "': " & e.msg
    if e.msg == "unknown flag" and e.suggestions.len > 0:
      result.add "; did you mean: " & joinComma(e.suggestions) & "?"
  elif err of MissingFlagError:
    let e = (ref MissingFlagError)(err)
    result = "Missing required flag --" & e.flag & ": " & e.msg
  elif err of CliSettingError:
    let e = (ref CliSettingError)(err)
    if e.flag.len > 0:
      result = "Error while setting up flag --" & e.flag & ": " & e.msg
    else:
      result = "Error while CLI setup: " & e.msg
  elif err of ArgCountError:
    let e = (ref ArgCountError)(err)
    result = e.msg
  else:
    result = err.msg

proc exitCode*(err: ref CliError): int =
  ## Явный `code`, иначе по виду ошибки: ошибки использования
  ## (флаг, команда, число аргументов) — 2, остальные — 1.
  ## The explicit `code`, otherwise by kind: usage errors (flag, command,
  ## argument count) are 2, everything else is 1.
  if err.code != 0:
    err.code
  elif err of ParsingFlagError or err of MissingFlagError or
      err of UnknownCommandError or err of ArgCountError:
    2
  else:
    1

proc printError*(err: ref CliError, prefix = "", file: File = stderr): int =
  ## Пишет `prefix & $err` в `file` и возвращает код выхода. Процесс не завершает.
  ## Writes `prefix & $err` to `file` and returns the exit code. Does not exit.
  file.writeLine prefix & $err
  exitCode(err)

proc gracefulHandle*(err: ref CliError, prefix = "", file: File = stderr) {.noreturn.} =
  ## Граница процесса. Кроме `executeOrQuit` этот выход никому не нужен.
  ## Текст пишет `printError` в `file` (по умолчанию stderr), затем `quit`.
  ## Process boundary. Nothing but `executeOrQuit` needs this exit.
  ## `printError` writes the text to `file` (stderr by default), then `quit`.
  quit printError(err, prefix, file)
