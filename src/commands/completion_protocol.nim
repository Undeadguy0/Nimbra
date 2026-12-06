## Ядро `__complete`: разбор контекста, выбор источника и печать протокола.
## Модуль чистый: не вызывает `run`, хуки, `fromString` и не печатает сам,
## кроме `writeCompletion` / `runComplete`.
##
## Core of `__complete`: context parsing, value source selection, and protocol
## output. The module is pure: it does not call `run`, hooks, or `fromString`,
## and prints nothing except in `writeCompletion` / `runComplete`.

import std/options
import std/strutils
from std/parseutils import parseFloat
import ./command
import ./completion_types
import ./flag

const
  autoHelpDescription = "show this help"
  autoVersionDescription = "print version"

type
  FlagScan = object
    ## Результат «перешагнуть токен-флаг» без вызова замыканий.
    ## The result of stepping over a flag token without calling closures.
    known: bool
    takesNext: bool
    idx: int
    token: string

  WalkState = object
    cmd: Command
    path: seq[string]
    args: seq[string]
    afterDoubleDash: bool
    virtualCompletion: bool
    pendingFlag: bool
    pendingIdx: int
    pendingToken: string

proc firstLine(text: string): string =
  ## Первая строка help, без перевода строки.
  ## The first line of help, without the newline.
  var i = 0
  while i < text.len and text[i] notin {'\n', '\r'}:
    inc i
  result = text[0 ..< i]

proc hasLong(flags: seq[Flag], name: string): bool =
  for f in flags:
    if f.name == name or name in f.aliases:
      return true

proc hasShort(flags: seq[Flag], ch: char): bool =
  for f in flags:
    if f.short.isSome and f.short.get == ch:
      return true

proc splitLong(tok: string): tuple[key, raw: string, hasEq: bool] =
  let body = tok[2 .. ^1]
  let eq = body.find('=')
  if eq >= 0:
    (body[0 ..< eq], body[eq + 1 .. ^1], true)
  else:
    (body, "", false)

proc isLongFlag(tok: string): bool =
  tok.len > 2 and tok.startsWith("--")

proc isShortFlag(tok: string): bool =
  tok.len >= 2 and tok[0] == '-' and tok[1] != '-'

proc looksNegativeNumber(tok: string): bool =
  if tok.len < 2 or tok[0] != '-' or tok[1] notin {'0' .. '9', '.'}:
    return false
  var f = 0.0
  try:
    parseFloat(tok, f) == tok.len
  except ValueError:
    false

proc isNegativeNumber(cmd: Command, tok: string): bool =
  looksNegativeNumber(tok) and cmd.flagSet.findShort(tok[1]).isNone

proc isFlagToken(cmd: Command, tok: string): bool =
  (isLongFlag(tok) or isShortFlag(tok)) and not isNegativeNumber(cmd, tok)

proc scanFlagToken(cmd: Command, tok: string): FlagScan =
  ## Повторяет `skipFlag`: сообщает, известен ли флаг и забирает ли он
  ## следующее слово. Неизвестный флаг ничего не потребляет.
  ## Mirrors `skipFlag`: says whether the flag is known and whether it takes
  ## the next word. An unknown flag consumes nothing.
  result.idx = -1
  result.token = tok
  if isLongFlag(tok):
    let (key, _, hasEq) = splitLong(tok)
    let idx = cmd.flagSet.findLong(key)
    if idx.isNone:
      return
    result.known = true
    result.idx = idx.get
    result.takesNext = cmd.flagSet.takesValue(idx.get) and not hasEq
  elif isShortFlag(tok) and not isNegativeNumber(cmd, tok):
    let cluster = tok[1 .. ^1]
    var k = 0
    while k < cluster.len:
      let idx = cmd.flagSet.findShort(cluster[k])
      if idx.isNone:
        return
      if cmd.flagSet.takesValue(idx.get):
        result.known = true
        result.idx = idx.get
        result.takesNext = k + 1 == cluster.len
        return
      if k + 1 < cluster.len and cluster[k + 1] == '=':
        result.known = true
        result.idx = idx.get
        return
      inc k
    # Весь кластер — bool-флаги.
    # The whole cluster is bool flags.
    result.known = true

proc findChild(parent: Command, tok: string): Option[Command] =
  ## Поиск по имени и алиасу, включая hidden/deprecated.
  ## Lookup by name and alias, including hidden/deprecated.
  for child in parent.subcommands:
    if child.name == tok:
      return some(child)
    if tok in child.aliases:
      return some(child)
  none(Command)

proc hasUserCompletion(root: Command): bool =
  ## Пользовательская команда или алиас `completion` отключает виртуальную.
  ## A user command or alias `completion` disables the virtual one.
  for child in root.subcommands:
    if child.name == "completion" or "completion" in child.aliases:
      return true

proc walkPrefix(
    root: Command, previous: seq[string], hasUserCompletionValue: bool
): WalkState =
  ## Разбор предыдущих слов до текущего: путь, позиционные, `--`.
  ## Parses the words before the current one: path, positionals, `--`.
  result.cmd = root
  result.pendingIdx = -1
  var blocked = false
  var i = 0
  while i < previous.len:
    let tok = previous[i]
    if result.afterDoubleDash:
      result.args.add tok
      inc i
      continue
    if tok == "--":
      result.afterDoubleDash = true
      inc i
      continue
    if isFlagToken(result.cmd, tok):
      let scan = scanFlagToken(result.cmd, tok)
      if not scan.known:
        # Неизвестный флаг не потребляет следующее слово; поиск подкоманд
        # продолжается.
        # An unknown flag consumes nothing; subcommand lookup continues.
        inc i
        continue
      inc i
      if scan.takesNext:
        if i < previous.len and previous[i] != "--":
          inc i
        else:
          result.pendingFlag = true
          result.pendingIdx = scan.idx
          result.pendingToken = scan.token
      continue
    if not blocked:
      if not result.virtualCompletion and result.cmd == root and
          tok == "completion" and not hasUserCompletionValue:
        result.virtualCompletion = true
        result.path.add "completion"
        inc i
        continue
      # Внутри виртуальной `completion` токены — позиционные (имя оболочки и т.п.),
      # а не реальные подкоманды корня.
      # Inside the virtual `completion`, tokens are positional (shell name etc.),
      # not real root subcommands.
      if not result.virtualCompletion:
        let child = findChild(result.cmd, tok)
        if child.isSome:
          result.cmd = child.get
          result.path.add child.get.name
          inc i
          continue
      blocked = true
    result.args.add tok
    inc i

type
  EqSplit = object
    isEq: bool
    prefix: string
    flagToken: string
    flagName: string
    value: string
    short: bool

proc splitEq(tok: string, cmd: Command): EqSplit =
  ## `--flag=de` и `-p=de`. `-pde` значением не считается.
  ## `--flag=de` and `-p=de`. `-pde` is not treated as a value.
  if tok.startsWith("--"):
    let eq = tok.find('=')
    if eq > 2:
      result.isEq = true
      result.prefix = tok[0 .. eq]
      result.flagToken = tok[0 ..< eq]
      result.flagName = tok[2 ..< eq]
      result.value = tok[eq + 1 .. ^1]
      result.short = false
  elif isShortFlag(tok) and not isNegativeNumber(cmd, tok):
    let eq = tok.find('=')
    if eq == 2:
      result.isEq = true
      result.prefix = tok[0 .. eq]
      result.flagToken = tok[0 ..< eq]
      result.flagName = $tok[1]
      result.value = tok[eq + 1 .. ^1]
      result.short = true

proc baseContext(root: Command, words: seq[string], state: WalkState): CompletionContext =
  CompletionContext(
    rootName: root.name,
    path: state.path,
    words: words,
    args: state.args,
    current: words[^1],
    afterDoubleDash: state.afterDoubleDash,
  )

proc addCandidate(
    items: var seq[Completion], seen: var seq[string], value, description: string
) =
  ## Пустое значение и повтор по `value` не добавляются. Первое вхождение
  ## побеждает, поэтому описание тоже первое.
  ## Empty values and repeats by `value` are skipped. The first occurrence
  ## wins, so its description does too.
  if value.len == 0 or value in seen:
    return
  seen.add value
  items.add completion(value, description)

proc flagNameCandidates(root: Command, cmd: Command, virtual: bool): CompletionResult =
  ## Имена флагов без `--flag=`. Скрытые и устаревшие не предлагаются.
  ## Flag names without `--flag=`. Hidden and deprecated ones are omitted.
  result.directives = {cdNoFileComp}
  if virtual:
    result.items = @[
      completion("--help", autoHelpDescription),
      completion("-h", autoHelpDescription),
    ]
    return
  var seen: seq[string]

  let flags = cmd.flagSet.all
  for f in flags:
    if f.hidden or f.deprecated.len > 0:
      continue
    addCandidate(result.items, seen, "--" & f.name, f.help)
    for a in f.aliases:
      addCandidate(result.items, seen, "--" & a, f.help)
    if f.short.isSome:
      addCandidate(result.items, seen, "-" & $f.short.get, f.help)

  if not hasLong(flags, "help"):
    addCandidate(result.items, seen, "--help", autoHelpDescription)
  if not hasShort(flags, 'h'):
    addCandidate(result.items, seen, "-h", autoHelpDescription)
  if cmd == root and root.version.len > 0:
    if not hasLong(flags, "version"):
      addCandidate(result.items, seen, "--version", autoVersionDescription)
    if not hasShort(flags, 'V'):
      addCandidate(result.items, seen, "-V", autoVersionDescription)

proc addVisibleChildren(cmd: Command, items: var seq[Completion]) =
  var seen: seq[string]
  for child in cmd.subcommands:
    if child.hidden or child.deprecated.len > 0:
      continue
    addCandidate(items, seen, child.name, firstLine(child.help))
    for a in child.aliases:
      addCandidate(items, seen, a, firstLine(child.help))

proc mergeExtensions(target: var seq[string], extra: seq[string]) =
  for ext in extra:
    if ext notin target:
      target.add ext

proc positionalCandidates(
    root: Command,
    cmd: Command,
    virtual: bool,
    ctx: CompletionContext,
): CompletionResult =
  ## Дети, `validArgsFunction` или `validArgs`. Без фильтрации по префиксу.
  ## Children, `validArgsFunction`, or `validArgs`. No prefix filtering.
  if virtual:
    result.directives.incl cdNoFileComp
    if ctx.args.len == 0:
      result.items = @[
        completion("bash"),
        completion("zsh"),
        completion("fish"),
        completion("pwsh"),
        completion("nu"),
      ]
    return

  var offersChildren = false
  if ctx.args.len == 0 and not ctx.afterDoubleDash:
    addVisibleChildren(cmd, result.items)
    offersChildren = result.items.len > 0

  if cmd.validArgsFunction != nil:
    try:
      let sub = cmd.validArgsFunction(ctx)
      result.items.add sub.items
      result.directives = result.directives + sub.directives
      mergeExtensions(result.fileExts, sub.fileExts)
      if sub.diagnostic.len > 0:
        if result.diagnostic.len == 0:
          result.diagnostic = sub.diagnostic
        else:
          result.diagnostic.add "; " & sub.diagnostic
    except CatchableError as e:
      let msg = e.msg
      return CompletionResult(
        items: @[],
        directives: {cdError},
        diagnostic:
          if msg.len == 0: "completion callback failed"
          else: "completion callback failed: " & msg,
      )
  elif cmd.validArgs.len > 0 or cmd.validArgsDirectives != {} or
      cmd.validArgsFileExts.len > 0:
    result.items.add cmd.validArgs
    result.directives = result.directives + cmd.validArgsDirectives
    mergeExtensions(result.fileExts, cmd.validArgsFileExts)

  # Дети не оставляют файловый fallback, но явный файловый/каталожный фильтр
  # (например, команда принимает и подкоманды, и путь) должен победить.
  # Children suppress file fallback, but an explicit file/dir filter (e.g. a
  # command accepts both subcommands and a path) must win.
  if offersChildren and
      (result.directives * {cdFilterDirs, cdFilterFiles, cdFilterFileExt}).len == 0:
    result.directives.incl cdNoFileComp

proc valueCandidates(
    cmd: Command,
    flagIdx: int,
    ctx: var CompletionContext,
): CompletionResult =
  ## Значение флага: функция, список, bool `=`, директивы.
  ## Flag value: function, list, bool `=`, or directives.
  let f = cmd.flagSet[flagIdx]
  ctx.flag = f.name
  if f.valueCompletionFunction != nil:
    try:
      result = f.valueCompletionFunction(ctx)
    except CatchableError as e:
      let msg = e.msg
      return CompletionResult(
        items: @[],
        directives: {cdError},
        diagnostic:
          if msg.len == 0: "completion callback failed"
          else: "completion callback failed: " & msg,
      )
  elif f.valueCompletions.len > 0:
    result.items = f.valueCompletions
    result.directives = f.valueDirectives
    result.fileExts = f.valueFileExts
  elif not f.takesValue:
    # Bool: только форма `--flag=`. Полный токен, eqPrefix не повторяется.
    # Bool: only the `--flag=` form. Full token, eqPrefix is not repeated.
    if ctx.eqPrefix.len > 0:
      result.items = @[
        completion(ctx.flagToken & "=true"),
        completion(ctx.flagToken & "=false"),
      ]
      result.directives = {cdNoFileComp}
  elif f.valueDirectives != {} or f.valueFileExts.len > 0:
    result.directives = f.valueDirectives
    result.fileExts = f.valueFileExts

  if ctx.eqPrefix.len > 0 and f.takesValue:
    for item in result.items.mitems:
      item.value = ctx.eqPrefix & item.value

proc finalize(result: var CompletionResult) =
  ## Нормализует расширения и проверяет конфликты директив.
  ## Normalizes extensions and checks directive conflicts.
  if cdFilterFileExt in result.directives:
    result.fileExts = normalizeFileExts(result.fileExts)
  else:
    result.fileExts = @[]
  validateDirectives(result)

proc completeForContext*(root: Command, words: seq[string]): CompletionResult =
  ## Чистая функция: разбор, вызов callback, нормализация директив.
  ## Ничего не печатает, не вызывает run/хуки/fromString.
  ## Pure function: parsing, callback, directive normalization.
  ## It prints nothing and calls no run/hooks/fromString.
  let normalizedWords = if words.len == 0: @[""] else: words
  let current = normalizedWords[^1]
  let previous =
    if normalizedWords.len <= 1: newSeq[string]()
    else: normalizedWords[0 ..< normalizedWords.len - 1]

  let state = walkPrefix(root, previous, hasUserCompletion(root))
  let ctx = baseContext(root, normalizedWords, state)
  var mutableCtx = ctx

  # `--` как текущее слово — префикс имени флага, даже если предыдущее слово
  # принимает значение. Это правило проверяется раньше pending-флага.
  # `--` as the current word is a flag-name prefix, even when the previous
  # word takes a value. This rule is checked before the pending flag.
  if not state.afterDoubleDash and current == "--":
    return flagNameCandidates(root, state.cmd, state.virtualCompletion)

  if not state.afterDoubleDash and state.pendingFlag and state.pendingIdx >= 0:
    mutableCtx.current = current
    mutableCtx.flagToken = state.pendingToken
    mutableCtx.eqPrefix = ""
    result = valueCandidates(state.cmd, state.pendingIdx, mutableCtx)
    finalize(result)
    return

  if not state.afterDoubleDash:
    let eq = splitEq(current, state.cmd)
    if eq.isEq:
      var idx = none(int)
      if eq.short:
        idx = state.cmd.flagSet.findShort(eq.flagName[0])
      else:
        idx = state.cmd.flagSet.findLong(eq.flagName)
      mutableCtx.current = eq.value
      mutableCtx.flagToken = eq.flagToken
      mutableCtx.eqPrefix = eq.prefix
      if idx.isSome:
        result = valueCandidates(state.cmd, idx.get, mutableCtx)
        finalize(result)
        return
      result = CompletionResult()
      finalize(result)
      return

  if not state.afterDoubleDash and isFlagToken(state.cmd, current):
    return flagNameCandidates(root, state.cmd, state.virtualCompletion)

  result = positionalCandidates(root, state.cmd, state.virtualCompletion, ctx)
  finalize(result)

proc sanitizeDescription(text: string): string =
  ## Табы и переводы строк заменяются пробелами.
  ## Tabs and newlines become spaces.
  result = newStringOfCap(text.len)
  for ch in text:
    if ch in {'\t', '\n', '\r'}:
      result.add ' '
    else:
      result.add ch

proc hasBadValueChar(value: string): bool =
  for ch in value:
    if ch in {'\t', '\n', '\r'}:
      return true

proc directiveTokens(r: CompletionResult): seq[string] =
  ## Порядок токенов фиксирован. `error` перекрывает остальные.
  ## Token order is fixed. `error` overrides the rest.
  if cdError in r.directives:
    return @["error"]
  if cdNoFileComp in r.directives:
    result.add "nofile"
  if cdNoSpace in r.directives:
    result.add "nospace"
  if cdFilterDirs in r.directives:
    result.add "dirs"
  if cdFilterFiles in r.directives:
    result.add "files"
  if cdFilterFileExt in r.directives:
    result.add "ext=" & r.fileExts.join(",")
  if cdKeepOrder in r.directives:
    result.add "keeporder"

proc writeCompletion*(result: CompletionResult, outFile: File) =
  ## Печатает `value<TAB>description` и последнюю строку `:...`.
  ## Печатает только протокол; flushFile в конце.
  ## Prints `value<TAB>description` and the final `:...` line.
  ## Only the protocol is printed; flushFile at the end.
  var checked = result
  checked.fileExts = normalizeFileExts(checked.fileExts)
  validateDirectives(checked)

  if cdError notin checked.directives:
    var seen: seq[string]
    for item in checked.items:
      if item.value.len == 0 or hasBadValueChar(item.value):
        continue
      if item.value in seen:
        continue
      seen.add item.value
      let description = sanitizeDescription(item.description)
      if description.len == 0:
        outFile.writeLine(item.value)
      else:
        outFile.writeLine(item.value & "\t" & description)

  let tokens = directiveTokens(checked)
  if tokens.len == 0:
    outFile.writeLine(":")
  else:
    outFile.writeLine(":" & tokens.join(","))
  flushFile(outFile)

proc runComplete*(
    root: Command,
    words: seq[string],
    outFile: File = stdout,
    errFile: File = stderr,
): int =
  ## completeForContext + writeCompletion. diagnostic пишет в errFile.
  ## Код всегда 0, чтобы оболочка не показывала ошибку процесса.
  ## completeForContext + writeCompletion. The diagnostic goes to errFile.
  ## The code is always 0 so a shell does not report a process failure.
  let res = completeForContext(root, words)
  writeCompletion(res, outFile)
  if res.diagnostic.len > 0:
    errFile.writeLine(res.diagnostic)
  elif cdError in res.directives:
    errFile.writeLine("completion callback failed")
  flushFile(errFile)
  0
