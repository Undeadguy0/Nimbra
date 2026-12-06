## Генерация completion-скриптов и встроенная команда `completion`.
## Отдельный модуль: `command` его не импортирует, а зовёт мост.
## Completion script generation and the built-in `completion` command.
## A standalone module: `command` does not import it; it calls the bridge.
## `import nimbra/commands/command` does not include this module.

import std/options
import std/strutils
import ../exceptions
import ./command
import ./flag
import ./completion_protocol
import ./completion/bash
import ./completion/zsh
import ./completion/fish
import ./completion/pwsh
import ./completion/nu

type
  Shell* = enum
    shBash, shZsh, shFish, shPwsh, shNushell

proc guardRoot(root: Command) =
  if root.name.len == 0:
    raiseCli("completion requires a root name")

proc hasUserCompletion(root: Command): bool =
  ## Пользовательская команда или алиас `completion` перекрывает встроенную.
  ## A user command or alias `completion` overrides the built-in one.
  for child in root.subcommands:
    if child.name == "completion" or "completion" in child.aliases:
      return true

proc shownInCompletion(c, root: Command): bool =
  c == root or (not c.hidden and c.deprecated.len == 0)

proc nuFlags(c: Command): seq[NuFlag] =
  ## Видимые флаги команды, включая унаследованные persistent.
  ## Visible flags of the command, including inherited persistent ones.
  for f in c.flagSet.all:
    if f.hidden or f.deprecated.len > 0:
      continue
    result.add NuFlag(
      long: f.name,
      short: (if f.short.isSome: f.short.get else: '\0'),
      aliases: f.aliases,
      takesValue: f.takesValue,
    )

proc nuExterns(root: Command): seq[NuExtern] =
  ## Один extern на каждый видимый путь, включая алиасы команд.
  ## One extern per visible path, including command aliases.
  var externs: seq[NuExtern]
  proc walk(c: Command, path: seq[string]) =
    if not shownInCompletion(c, root):
      return
    let flags = nuFlags(c)
    externs.add NuExtern(path: path, flags: flags)
    let parent =
      if path.len == 0: newSeq[string]()
      else: path[0 ..< path.len - 1]
    for a in c.aliases:
      externs.add NuExtern(path: parent & a, flags: flags)
    for child in c.subcommands:
      walk(child, path & child.name)

  walk(root, @[])
  if not hasUserCompletion(root):
    # Встроенная `completion` не живёт в дереве, но её сигнатура нужна.
    # The built-in `completion` is not in the tree, but its signature is needed.
    externs.add NuExtern(path: @["completion"], flags: @[])
  externs

proc completionScript*(root: Command, shell: Shell): string =
  ## Скрипт дополнения текущей команды: её флаги, алиасы и подкоманды.
  ## После `--` флаги не предлагаются. Значения извне дерева не включаются.
  ## A completion script for the current command: its flags, aliases, and subcommands.
  ## After `--`, no flags are offered. Values outside the tree are left out.
  guardRoot(root)
  case shell
  of shBash: bashScript(root.name)
  of shZsh: zshScript(root.name)
  of shFish: fishScript(root.name)
  of shPwsh: pwshScript(root.name)
  of shNushell: nuScript(root.name, nuExterns(root))

proc shellByName(name: string): Shell =
  case name.toLowerAscii
  of "bash": shBash
  of "zsh": shZsh
  of "fish": shFish
  of "pwsh", "powershell": shPwsh
  of "nushell", "nu": shNushell
  else:
    raiseCli("unknown shell: " & name)

proc completionScript*(root: Command, shell: string): string =
  ## `"bash"`, `"zsh"`, `"fish"`, `"pwsh"` / `"powershell"`, `"nushell"` / `"nu"`.
  ## Неизвестное имя — `CliSettingError`.
  ## Unknown names are a `CliSettingError`.
  completionScript(root, shellByName(shell))

proc usageLine(root: Command): string =
  "usage: " & root.name & " completion <bash|zsh|fish|pwsh|nu>"

proc completionHelp(root: Command): string =
  "Generate a shell completion script for " & root.name & ".\n\n" &
    usageLine(root) & "\n\n" &
    "Shells: bash, zsh, fish, pwsh, nu\n"

proc runCompletionCommand*(
    root: Command,
    args: seq[string],
    outFile: File = stdout,
    errFile: File = stderr,
): int =
  ## Встроенная `completion`: печатает скрипт, help или usage.
  ## The built-in `completion`: prints a script, help, or usage.
  ## Не разбирает флаги, не зовёт хуки и `run`.
  ## It parses no flags and calls no hooks or `run`.
  if args.len == 1 and (args[0] == "--help" or args[0] == "-h"):
    outFile.write completionHelp(root)
    flushFile(outFile)
    return 0
  if args.len == 0:
    errFile.writeLine(usageLine(root))
    flushFile(errFile)
    return 2
  if args.len > 1:
    errFile.writeLine(usageLine(root))
    flushFile(errFile)
    return 2

  let name = args[0]
  let lower = name.toLowerAscii
  if lower notin ["bash", "zsh", "fish", "pwsh", "powershell", "nu", "nushell"]:
    errFile.writeLine(usageLine(root))
    errFile.writeLine("unknown shell: " & name)
    flushFile(errFile)
    return 2

  outFile.write completionScript(root, lower)
  flushFile(outFile)
  0

proc isHelpOrVersion(tok: string): bool =
  tok == "--help" or tok == "-h" or tok == "--version" or tok == "-V"

proc firstNonFlag*(root: Command, tokens: seq[string]): Option[int] =
  ## Индекс первого токена, который не является известным флагом со значением.
  ## `none` — встретился `--`, help/version или неизвестный флаг.
  ## The index of the first token that is not a known flag with its value.
  ## `none` means `--`, help/version, or an unknown flag was met.
  var i = 0
  while i < tokens.len:
    let tok = tokens[i]
    if tok == "--" or isHelpOrVersion(tok):
      return none(int)
    if tok.len > 2 and tok.startsWith("--"):
      let body = tok[2 .. ^1]
      let eq = body.find('=')
      let key = if eq >= 0: body[0 ..< eq] else: body
      let idx = root.flagSet.findLong(key)
      if idx.isNone:
        return none(int)
      inc i
      if eq < 0 and root.flagSet.takesValue(idx.get):
        if i >= tokens.len or tokens[i] == "--":
          return none(int)
        inc i
      continue
    if tok.len >= 2 and tok[0] == '-' and tok[1] != '-':
      inc i
      var k = 1
      var unknown = false
      while k < tok.len:
        let idx = root.flagSet.findShort(tok[k])
        if idx.isNone:
          unknown = true
          break
        if root.flagSet.takesValue(idx.get):
          if k + 1 >= tok.len:
            if i >= tokens.len or tokens[i] == "--":
              return none(int)
            inc i
          break
        if k + 1 < tok.len and tok[k + 1] == '=':
          # Присоединённое значение (`-v=false`): флаг известен, потреблять больше нечего.
          # Attached value (`-v=false`): the flag is known and consumes nothing else.
          break
        inc k
      if unknown:
        return none(int)
      continue
    return some(i)
  none(int)

proc handleReservedCommands*(
    root: Command,
    tokens: seq[string],
    outFile: File,
    errFile: File,
): Option[int] =
  ## `__complete` зарезервирован всегда; `completion` — пока не перекрыт.
  ## `__complete` is always reserved; `completion` until the user overrides it.
  if tokens.len == 0:
    return none(int)
  if tokens[0] == "__complete":
    let words = if tokens.len == 1: newSeq[string]() else: tokens[1 .. ^1]
    return some(runComplete(root, words, outFile, errFile))
  let idx = firstNonFlag(root, tokens)
  if idx.isNone:
    return none(int)
  let i = idx.get
  if tokens[i] != "completion" or hasUserCompletion(root):
    return none(int)
  let args = if i + 1 >= tokens.len: newSeq[string]() else: tokens[i + 1 .. ^1]
  some(runCompletionCommand(root, args, outFile, errFile))

setCompletionInvoker(proc(root: Command, tokens: seq[string]): Option[int] =
  handleReservedCommands(root, tokens, root.out, root.err))
