## Дерево команд, регистрация флагов, разбор argv и запуск хуков.
##
## Парсер не вызывает хуки. Он только зовёт `onValue` / `onAbsent`.
## Обязательность, дефолт и смысл bool сидят в замыкании, которое
## собирает `addFlag`. Указателя на родителя нет: путь root..leaf
## живёт в `Parsed`.
##
## Command tree, flag registration, argv parsing, and hook launch.
##
## The parser does not call hooks. It only calls `onValue` / `onAbsent`.
## Required, default, and the meaning of bool live in the closure that
## `addFlag` builds. There is no parent pointer: the root..leaf path
## lives in `Parsed`.
##
## Время жизни переменной
## ----------------------
##
## `addFlag` запоминает адрес `output`, а не копию. Переменная обязана
## жить, пока команда может разбираться: до последнего `parse` / `execute`
## этого дерева. Глобальная переменная или локальная в той же процедуре,
## где вызывается `execute`, — безопасно. Локальная переменная процедуры,
## которая только собирает дерево и возвращает `Command`, — висячий
## указатель: после возврата запись идёт в чужую память.
##
## Variable lifetime
## -----------------
##
## `addFlag` stores the address of `output`, not a copy. The variable must
## stay alive for as long as the command can be parsed: until the last
## `parse` / `execute` of this tree. A global, or a local of the same
## procedure that calls `execute`, is safe. A local of a procedure that only
## builds the tree and returns the `Command` is a dangling pointer: after
## that procedure returns, writes land in someone else's memory.

import std/options
import std/os
from std/parseutils import parseFloat
import std/strutils
import std/sequtils
import results
import ../exceptions
import ../stdconv
import arg_limits
import flag


type
  Handler* = proc(args: seq[string]) {.closure.}
  CodeHandler* = proc(args: seq[string]): int {.closure.}
    ## Обработчик run, возвращающий код выхода. / A run handler that returns an exit code.
  Command* = ref object
    ## Узел дерева. Дети — seq, порядок нужен для help и поиска.
    ## A tree node. Children are a seq; order is needed for help and lookup.
    name*: string
    help*: string
      ## Описание команды: первая строка идёт в список подкоманд родителя,
      ## целиком — в начало её собственного help.
      ## Command description: the first line goes into the parent's command
      ## list, the whole text opens its own help.
    version*: string
      ## Версия. Задана у корня — работают `-V` / `--version`.
      ## Version. Set on the root, `-V` / `--version` work.
    epilog*: string
      ## Текст в конце help как есть (окружение, коды выхода).
      ## Text at the end of help, verbatim (environment, exit codes).
    argsHint*: string
      ## Позиционные в строке Usage как есть: `<preset>`.
      ## Positionals in the Usage line, verbatim: `<preset>`.
    aliases: seq[string]
    argLimit*: ArgLimit
    runImpl: Option[Handler]
    runCodeImpl: Option[CodeHandler]
    preRunImpl: Option[Handler]
    postRunImpl: Option[Handler]
    persPreRunImpl: Option[Handler]
    persPostRunImpl: Option[Handler]
    subcommands: seq[Command]
    flags: FlagSet

  Parsed* = object
    ## Результат разбора без хуков. `path[0]` — корень, последний — выбранная команда.
    ## Parse result without hooks. `path[0]` is the root, the last item is the selected command.
    path*: seq[Command]
    args*: seq[string]
    help*: bool
      ## Встретился `-h` / `--help`. Остальные флаги не разбирались.
      ## `-h` / `--help` was present. The other flags were not parsed.
    version*: bool
      ## Встретился `-V` / `--version` у корня с версией (и нет help).
      ## `-V` / `--version` on a root with a version (and no help).

proc newCommand*(name: string, help = "", aliases: seq[string] = @[]): Command =
  ## Корень тоже создаётся здесь. Пустое имя допустимо только у корня:
  ## `add` пустое имя ребёнка отвергает.
  ## The root is created here too. An empty name is allowed only on the root:
  ## `add` rejects an empty child name.
  result = Command(name: name, help: help, aliases: aliases)
  var seen: seq[string] = @[]
  if name.len > 0:
    seen.add name
  for a in aliases:
    if a.len == 0 or a in seen:
      let msg =
        if a.len == 0:
          "empty command alias"
        else:
          "duplicate command name: " & a
      raiseCli(msg)
    seen.add a

template declareHook(setName, field: untyped) =
  proc setName*(c: Command, body: Handler) =
    c.field = some(body)
    when astToStr(field) == "runImpl":
      c.runCodeImpl = none(CodeHandler)

  proc setName*[E](c: Command, body: proc(args: seq[string]): Result[void, E]) =
    ## Ошибка Result становится `raise` до записи в узел.
    ## `mixin` оставляет `toCliError` открытым для типа пользователя.
    ## A Result error becomes `raise` before it is stored on the node.
    ## `mixin` keeps `toCliError` open for the user's error type.
    c.field = some(
      proc(args: seq[string]) =
        let r = body(args)
        if r.isErr:
          mixin toCliError
          raise r.error.toCliError()
    )
    when astToStr(field) == "runImpl":
      c.runCodeImpl = none(CodeHandler)

declareHook(setRun, runImpl)

proc setRun*(c: Command, body: CodeHandler) =
  ## Обработчик возвращает код выхода. Заменяет обработчик без кода.
  ## Код доставляют `executeCode` / `tryExecuteCode` / `executeOrQuit`;
  ## `execute` его отбрасывает.
  ## The handler returns the exit code. Replaces a handler without a code.
  ## `executeCode` / `tryExecuteCode` / `executeOrQuit` deliver the code;
  ## `execute` discards it.
  c.runCodeImpl = some(body)
  c.runImpl = none(Handler)
declareHook(setPreRun, preRunImpl)
declareHook(setPostRun, postRunImpl)
declareHook(setPersistentPreRun, persPreRunImpl)
declareHook(setPersistentPostRun, persPostRunImpl)

proc namesOf(c: Command): seq[string] =
  result = @[c.name]
  for a in c.aliases:
    result.add a

proc overlaps(a, b: Command): bool =
  for left in namesOf(a):
    if left.len == 0:
      continue
    for right in namesOf(b):
      if left == right:
        return true
  false

proc ensureFits(node: Command, f: Flag) =
  node.flags.checkAdd(f)
  for child in node.subcommands:
    ensureFits(child, f)

proc spreadPersistent(node: Command, f: Flag) =
  node.flags.add f
  for child in node.subcommands:
    spreadPersistent(child, f)

proc add*(parent, child: Command) =
  ## Вешает ребёнка. Persistent-флаги родителя копируются ему и уже
  ## существующим потомкам через тот же `FlagSet.add`.
  ## Сначала проверка всего поддерева: ошибка не оставляет флаг наполовину.
  ## Attaches a child. The parent's persistent flags are copied onto it and
  ## onto descendants that already exist, through the same `FlagSet.add`.
  ## The whole subtree is checked first: an error does not leave a flag half-applied.
  if child.name.len == 0:
    raiseCli("command without name")
  for sib in parent.subcommands:
    if overlaps(sib, child):
      raiseCli("duplicate command: " & child.name)
  for f in parent.flags.persistentFlags:
    ensureFits(child, f)
  for f in parent.flags.persistentFlags:
    spreadPersistent(child, f)
  parent.subcommands.add child

proc findChild(parent: Command, tok: string): Option[Command] =
  for child in parent.subcommands:
    if child.name == tok:
      return some(child)
    for a in child.aliases:
      if a == tok:
        return some(child)
  none(Command)

proc attach(c: Command, f: Flag) =
  ## Свой набор и, для persistent, всё поддерево. Запись начинается
  ## после проверки, чтобы отказ на внуке не оставлял флаг у предка.
  ## This command's set and, for a persistent flag, the whole subtree.
  ## Writing starts after the check, so a clash on a grandchild does not
  ## leave the flag on an ancestor.
  c.flags.checkAdd(f)
  if f.persistent:
    for child in c.subcommands:
      ensureFits(child, f)
  c.flags.add f
  if f.persistent:
    for child in c.subcommands:
      spreadPersistent(child, f)

proc guardPolicy(name: string, required: bool, hasDefault: bool, isBool: bool) =
  if required and hasDefault:
    raiseCli("flag cannot be both required and have a default", name)
  if required and isBool:
    raiseCli("bool flag cannot be required", name)

proc showDefault[T](d: Option[T]): string =
  ## Дефолт для help. Типы без `$` и пустые строки не показываются.
  ## Default for help. Types without `$` and empty strings are not shown.
  if d.isNone:
    return ""
  when compiles($d.get):
    result = $d.get
  else:
    result = ""

proc listHint(inner: string, sep: Option[char]): string =
  if sep.isSome:
    inner & $sep.get & "..."
  else:
    inner & "..."

template stamp(name, raw: string, body: untyped) =
  ## Дописывает имя и raw в уже поднятый `ParsingFlagError` и кидает его дальше.
  ## Шаблон, а не proc: запись в переменную остаётся в замыкании флага.
  ## Fills the name and raw on an already raised `ParsingFlagError` and raises it again.
  ## A template, not a proc: the write to the variable stays inside the flag closure.
  try:
    body
  except ParsingFlagError as e:
    e.flag = name
    e.raw = raw
    raise e
  except ValueError as e:
    # Пользовательский `fromString` может кинуть ValueError: это тоже
    # плохое значение флага, а не сбой программы.
    # A user `fromString` may raise ValueError: that is a bad flag value too,
    # not a program failure.
    raise newParsingFlagError(e.msg, raw, name)

proc addFlag*[T: CliValue](
    c: Command,
    name: string,
    output: var T,
    default: Option[T] = none(T),
    required = false,
    aliases: seq[string] = @[],
    short: Option[char] = none(char),
    help: string = "",
    persistent = false,
) =
  ## Скаляр. Последнее упоминание заменяет значение.
  ## Без `required` и без явного дефолта отсутствие переменную не трогает.
  ## Scalar. The last mention replaces the value.
  ## Without `required` and without an explicit default, absence leaves the variable alone.
  mixin argHint
  when T is bool:
    guardPolicy(name, required, default.isSome, true)
    const takes = false
  else:
    guardPolicy(name, required, default.isSome, false)
    const takes = true
  let
    canonical = name
    fallback = default
    must = required
    # Замыкание не может захватить var-параметр, поэтому храним адрес.
    # См. «Время жизни переменной» в описании модуля.
    # A closure cannot capture a var parameter, so the address is stored.
    # See "Variable lifetime" in the module doc.
    slot = addr output
  let onValue = proc(raw: string, first: bool) =
    # Пустая строка — законное значение строкового флага, не «нет значения».
    # An empty string is a real value of a string flag, not "no value".
    discard first
    when T is string:
      const emptyIsValue = true
    else:
      const emptyIsValue = false
    if raw.len == 0 and fallback.isSome and not emptyIsValue:
      slot[] = fallback.get
    elif raw.len == 0 and not emptyIsValue:
      when T is bool:
        slot[] = false
      else:
        stamp(canonical, raw):
          mixin fromString
          slot[] = fromString(T, raw)
    else:
      stamp(canonical, raw):
        mixin fromString
        slot[] = fromString(T, raw)
  let onAbsent = proc() =
    when T is bool:
      if fallback.isSome:
        slot[] = fallback.get
      else:
        slot[] = false
    else:
      if fallback.isSome:
        slot[] = fallback.get
      elif must:
        raise newMissingFlagError("flag not present", canonical)
  c.attach(
    Flag(
      name: name,
      aliases: aliases,
      short: short,
      help: help,
      persistent: persistent,
      takesValue: takes,
      hint: (when T is bool: "" else: argHint(T)),
      required: must,
      defaultText: showDefault(fallback),
      onValue: onValue,
      onAbsent: onAbsent,
    )
  )

proc addFlag*[T: CliValue](
    c: Command,
    name: string,
    output: var seq[T],
    default: Option[seq[T]] = none(seq[T]),
    required = false,
    aliases: seq[string] = @[],
    short: Option[char] = none(char),
    help: string = "",
    persistent = false,
    sep: Option[char] = none(char),
) =
  ## Первое упоминание в одном `parse` заменяет текущее значение и отбрасывает
  ## default. Следующие дописывают. Между вызовами накопления нет. Без `sep`
  ## каждое упоминание — один элемент, пустой raw — элемент `""`. С `sep`
  ## значение режется (`--only a,b`), пустые сегменты пропускаются, пустое
  ## значение очищает список на первом упоминании. Ошибка разбора переменную
  ## не меняет. В `ParsingFlagError.raw` попадает сегмент, а не весь токен.
  ## The first mention in one `parse` replaces the current value and drops the
  ## default. Later mentions append. Nothing accumulates across calls. Without
  ## `sep` each mention is one element, and an empty raw is the element `""`.
  ## With `sep` the value is split (`--only a,b`), empty segments are skipped,
  ## and an empty value clears the list on the first mention. A parse error
  ## leaves the variable unchanged. `ParsingFlagError.raw` carries the segment,
  ## not the whole token.
  mixin argHint
  guardPolicy(name, required, default.isSome, false)
  let
    canonical = name
    fallback = default
    must = required
    slot = addr output
  let splitter = sep
  let onValue = proc(raw: string, first: bool) =
    var parsed: seq[T]
    if splitter.isNone:
      stamp(canonical, raw):
        mixin fromString
        parsed.add fromString(T, raw)
    else:
      for segment in raw.split(splitter.get):
        if segment.len == 0:
          continue
        # Имя `raw` нужно шаблону `stamp`: он пишет `e.raw = raw`.
        # The template `stamp` needs the name `raw`: it writes `e.raw = raw`.
        let raw = segment
        stamp(canonical, raw):
          mixin fromString
          parsed.add fromString(T, raw)
    if first:
      slot[] = parsed
    else:
      slot[].add parsed
  let onAbsent = proc() =
    if fallback.isSome:
      slot[] = fallback.get
    elif must:
      raise newMissingFlagError("flag not present", canonical)
  c.attach(
    Flag(
      name: name,
      aliases: aliases,
      short: short,
      help: help,
      persistent: persistent,
      takesValue: true,
      hint: listHint(argHint(T), splitter),
      required: must,
      onValue: onValue,
      onAbsent: onAbsent,
    )
  )

proc addFlag*[T: CliValue](
    c: Command,
    name: string,
    output: var Option[T],
    default: Option[T] = none(T),
    required = false,
    aliases: seq[string] = @[],
    short: Option[char] = none(char),
    help: string = "",
    persistent = false,
) =
  ## `default` — внутренний `T`. В переменную пишется `some`, не вложенный option.
  ## Отсутствие без дефолта и без `required` ставит `none`, даже если там уже было значение.
  ## `default` is the inner `T`. The variable receives `some`, not a nested option.
  ## Absence without a default and without `required` stores `none`, even if a value was already there.
  mixin argHint
  guardPolicy(name, required, default.isSome, false)
  let
    canonical = name
    fallback = default
    must = required
    slot = addr output
  let onValue = proc(raw: string, first: bool) =
    discard first
    when T is string:
      const emptyIsValue = true
    else:
      const emptyIsValue = false
    if raw.len == 0 and fallback.isSome and not emptyIsValue:
      slot[] = some(fallback.get)
    else:
      stamp(canonical, raw):
        mixin fromString
        slot[] = some(fromString(T, raw))
  let onAbsent = proc() =
    if must:
      raise newMissingFlagError("flag not present", canonical)
    elif fallback.isSome:
      slot[] = some(fallback.get)
    else:
      slot[] = none(T)
  c.attach(
    Flag(
      name: name,
      aliases: aliases,
      short: short,
      help: help,
      persistent: persistent,
      takesValue: true,
      hint: argHint(T),
      required: must,
      defaultText: showDefault(fallback),
      onValue: onValue,
      onAbsent: onAbsent,
    )
  )

proc isLongFlag(tok: string): bool =
  tok.len > 2 and tok.startsWith("--")

proc isShortFlag(tok: string): bool =
  tok.len >= 2 and tok[0] == '-' and tok[1] != '-'

proc looksNegativeNumber(tok: string): bool =
  ## `-` и дальше число на весь токен: `-4`, `-3.5`, `-.5`, `-1e3`.
  ## `-` followed by a number filling the whole token: `-4`, `-3.5`, `-.5`, `-1e3`.
  if tok.len < 2 or tok[0] != '-' or tok[1] notin {'0' .. '9', '.'}:
    return false
  var f = 0.0
  try:
    parseFloat(tok, f) == tok.len
  except ValueError:
    false

proc isNegativeNumber(cmd: Command, tok: string): bool =
  ## Короткий флаг-цифра, если он зарегистрирован, важнее числа.
  ## A registered digit short flag wins over the number.
  looksNegativeNumber(tok) and cmd.flags.findShort(tok[1]).isNone

proc isFlagToken(cmd: Command, tok: string): bool =
  (isLongFlag(tok) or isShortFlag(tok)) and not isNegativeNumber(cmd, tok)

proc missingValue(flagName, raw: string) {.noreturn.} =
  raise newParsingFlagError("missing value", raw = raw, flag = flagName)

proc unknownFlag(flagName, raw: string, isShort = false) {.noreturn.} =
  raise newParsingFlagError("unknown flag", raw = raw, flag = flagName, isShort = isShort)

proc takeNext(tokens: seq[string], i: var int, flagName, raw: string): string =
  if i + 1 >= tokens.len or tokens[i + 1] == "--":
    missingValue(flagName, raw)
  result = tokens[i + 1]
  inc i

proc splitLong(tok: string): tuple[key, raw: string, hasEq: bool] =
  let body = tok[2 .. ^1]
  let eq = body.find('=')
  if eq >= 0:
    (body[0 ..< eq], body[eq + 1 .. ^1], true)
  else:
    (body, "", false)

proc skipFlag(cmd: Command, tokens: seq[string], i: var int): bool =
  ## Поиск команды: перешагнуть флаг и его значение, ничего не вызывая.
  ## `false` — флаг этой команде неизвестен: поиск команды на этом стоп,
  ## ошибку сообщит разбор флагов.
  ## Command lookup: step over a flag and its value without calling anything.
  ## `false` means this command does not know the flag: the lookup stops here
  ## and flag parsing reports the error.
  let tok = tokens[i]
  var takesNext = false
  if isLongFlag(tok):
    let (key, _, hasEq) = splitLong(tok)
    let idx = cmd.flags.findLong(key)
    if idx.isNone:
      return false
    takesNext = cmd.flags.takesValue(idx.get) and not hasEq
  else:
    let cluster = tok[1 .. ^1]
    var k = 0
    while k < cluster.len:
      let idx = cmd.flags.findShort(cluster[k])
      if idx.isNone:
        return false
      if cmd.flags.takesValue(idx.get):
        takesNext = k + 1 == cluster.len
        break
      if k + 1 < cluster.len and cluster[k + 1] == '=':
        break
      inc k
  inc i
  if takesNext and i < tokens.len and tokens[i] != "--":
    inc i
  true

proc autoHelpLong(cmd: Command): bool =
  cmd.flags.findLong("help").isNone

proc autoHelpShort(cmd: Command): bool =
  cmd.flags.findShort('h').isNone

proc autoVersionLong(root, cmd: Command): bool =
  ## Version есть только у корня с непустой версией и без своего флага.
  ## Version exists only on a root with a version and without its own flag.
  cmd == root and root.version.len > 0 and cmd.flags.findLong("version").isNone

proc autoVersionShort(root, cmd: Command): bool =
  cmd == root and root.version.len > 0 and cmd.flags.findShort('V').isNone

proc autoBool(flagName, raw: string, hasEq: bool): bool =
  ## То же правило, что у bool-флага: без `=` — true, пустое `=` — false,
  ## иначе `fromString(bool)`. `isShort` не ставим: `flag` — длинное имя,
  ## а короткая форма с `isShort` печаталась бы как `-help`.
  ## Same rule as a bool flag: no `=` means true, an empty `=` means false,
  ## otherwise `fromString(bool)`. `isShort` stays false: `flag` is the long
  ## name, and a short form with `isShort` would print as `-help`.
  if not hasEq:
    return true
  if raw.len == 0:
    return false
  try:
    fromString(bool, raw)
  except ParsingFlagError as e:
    e.flag = flagName
    e.raw = raw
    e.isShort = false
    raise e

proc acceptValue(cmd: Command, idx: int, raw: string, seen: var seq[bool]) =
  let first = not seen[idx]
  seen[idx] = true
  cmd.flags.invokeValue(idx, raw, first)

proc parseLong(
    root, cmd: Command, tok: string, tokens: seq[string], i: var int,
    seen: var seq[bool]
) =
  var (key, raw, hasEq) = splitLong(tok)
  if key.len == 0:
    unknownFlag("", tok)
  if key == "help" and autoHelpLong(cmd):
    discard autoBool("help", raw, hasEq)
    inc i
    return
  if key == "version" and autoVersionLong(root, cmd):
    discard autoBool("version", raw, hasEq)
    inc i
    return
  let idxOpt = cmd.flags.findLong(key)
  if idxOpt.isNone:
    unknownFlag(key, tok)
  let idx = idxOpt.get
  let canonical = cmd.flags.longName(idx)
  if cmd.flags.takesValue(idx):
    if not hasEq:
      raw = takeNext(tokens, i, canonical, tok)
  else:
    if not hasEq:
      raw = "true"
  acceptValue(cmd, idx, raw, seen)
  inc i

proc parseShort(
    root, cmd: Command, tok: string, tokens: seq[string], i: var int,
    seen: var seq[bool]
) =
  ## `-abc` — кластер. Флаг со значением забирает остаток кластера
  ## (`-p80`, `-p=80`) или следующий токен. Bool принимает `-v=false`.
  ## Авто `-h`/`-V` здесь no-op: истинное значение уже ушло из pre-scan.
  ## `-abc` is a cluster. A value flag takes the rest of the cluster
  ## (`-p80`, `-p=80`) or the next token. A bool accepts `-v=false`.
  ## Auto `-h`/`-V` are a no-op here: a true value already returned from
  ## the pre-scan.
  let cluster = tok[1 .. ^1]
  var k = 0
  while k < cluster.len:
    let ch = cluster[k]
    let hasEq = k + 1 < cluster.len and cluster[k + 1] == '='
    if ch == 'h' and autoHelpShort(cmd):
      if hasEq:
        discard autoBool("help", cluster[k + 2 .. ^1], true)
        break
      inc k
      continue
    if ch == 'V' and autoVersionShort(root, cmd):
      if hasEq:
        discard autoBool("version", cluster[k + 2 .. ^1], true)
        break
      inc k
      continue
    let idxOpt = cmd.flags.findShort(ch)
    if idxOpt.isNone:
      unknownFlag($ch, tok, isShort = true)
    let idx = idxOpt.get
    let canonical = cmd.flags.longName(idx)
    if cmd.flags.takesValue(idx):
      var raw: string
      if hasEq:
        raw = cluster[k + 2 .. ^1]
      elif k + 1 < cluster.len:
        raw = cluster[k + 1 .. ^1]
      else:
        raw = takeNext(tokens, i, canonical, tok)
      acceptValue(cmd, idx, raw, seen)
      break
    acceptValue(cmd, idx, if hasEq: cluster[k + 2 .. ^1] else: "true", seen)
    if hasEq:
      break
    inc k
  inc i

proc falseAutoFlag(root, cmd: Command, tok: string): bool =
  ## Токен целиком — автофлаг со значением false. Поиск команды его
  ## пропускает и идёт дальше, поэтому `app --version=false serve` доходит
  ## до `serve`. true и мусор не пропускаются: `app --help serve` остаётся
  ## help корня, а `--help=maybe` сообщит pre-scan.
  ## The whole token is an auto flag whose value is false. Command lookup
  ## steps over it, so `app --version=false serve` reaches `serve`. true and
  ## garbage are not stepped over: `app --help serve` stays the root help,
  ## and `--help=maybe` is reported by the pre-scan.
  if isLongFlag(tok):
    let (key, raw, hasEq) = splitLong(tok)
    if key == "help" and autoHelpLong(cmd):
      try:
        return not autoBool("help", raw, hasEq)
      except ParsingFlagError:
        return false
    if key == "version" and autoVersionLong(root, cmd):
      try:
        return not autoBool("version", raw, hasEq)
      except ParsingFlagError:
        return false
    return false
  if not (isShortFlag(tok) and isFlagToken(cmd, tok)):
    return false
  let cluster = tok[1 .. ^1]
  var
    saw = false
    on = false
    k = 0
  while k < cluster.len:
    let ch = cluster[k]
    let hasEq = k + 1 < cluster.len and cluster[k + 1] == '='
    if ch == 'h' and autoHelpShort(cmd):
      saw = true
      if hasEq:
        try:
          on = autoBool("help", cluster[k + 2 .. ^1], true) or on
        except ParsingFlagError:
          return false
        break
      on = true
      inc k
    elif ch == 'V' and autoVersionShort(root, cmd):
      saw = true
      if hasEq:
        try:
          on = autoBool("version", cluster[k + 2 .. ^1], true) or on
        except ParsingFlagError:
          return false
        break
      on = true
      inc k
    else:
      return false
  saw and not on

proc scanAuto(root, cmd: Command, rest: seq[string]): tuple[help, version: bool] =
  ## Последнее упоминание побеждает. Невалидный bool кидается сразу.
  ## Значение пользовательского флага не читается как автофлаг.
  ## The last mention wins. An invalid bool is raised at once.
  ## A user flag's value is not read as an auto flag.
  var
    helpVal = false
    versionVal = false
    j = 0
  while j < rest.len:
    let tok = rest[j]
    if tok == "--":
      break
    if isLongFlag(tok):
      let (key, raw, hasEq) = splitLong(tok)
      var skipNext = false
      if key == "help" and autoHelpLong(cmd):
        helpVal = autoBool("help", raw, hasEq)
      elif key == "version" and autoVersionLong(root, cmd):
        versionVal = autoBool("version", raw, hasEq)
      else:
        let idx = cmd.flags.findLong(key)
        if idx.isSome and cmd.flags.takesValue(idx.get) and not hasEq:
          skipNext = true
      inc j
      if skipNext and j < rest.len and rest[j] != "--":
        inc j
    elif isFlagToken(cmd, tok) and isShortFlag(tok):
      let cluster = tok[1 .. ^1]
      var
        k = 0
        skipNext = false
      while k < cluster.len:
        let ch = cluster[k]
        let hasEq = k + 1 < cluster.len and cluster[k + 1] == '='
        if ch == 'h' and autoHelpShort(cmd):
          if hasEq:
            helpVal = autoBool("help", cluster[k + 2 .. ^1], true)
            break
          helpVal = true
          inc k
        elif ch == 'V' and autoVersionShort(root, cmd):
          if hasEq:
            versionVal = autoBool("version", cluster[k + 2 .. ^1], true)
            break
          versionVal = true
          inc k
        else:
          let idxOpt = cmd.flags.findShort(ch)
          if idxOpt.isNone:
            break
          let idx = idxOpt.get
          if cmd.flags.takesValue(idx):
            if not hasEq and k + 1 == cluster.len:
              skipNext = true
            break
          if hasEq:
            break
          inc k
      inc j
      if skipNext and j < rest.len and rest[j] != "--":
        inc j
    else:
      inc j
  (helpVal, versionVal)

proc isRunnable*(cmd: Command): bool =
  ## Есть void- или int-обработчик. Оба делают команду рунабельной.
  ## A void or int handler is present. Either one makes the command runnable.
  cmd.runImpl.isSome or cmd.runCodeImpl.isSome

proc finishAbsent(cmd: Command, seen: seq[bool]) =
  for idx in 0 ..< cmd.flags.len:
    if not seen[idx]:
      # Нерунабельная команда всё равно печатает help. Обязательный флаг
      # не проверяем; дефолты необязательных по-прежнему пишутся.
      # An unrunnable command prints help anyway. A required flag is not
      # checked; defaults of optional flags are still applied.
      if cmd.flags.required(idx) and not cmd.isRunnable:
        continue
      cmd.flags.invokeAbsent(idx)

proc parse*(root: Command, tokens: seq[string]): Parsed =
  ## Два прохода.
  ##
  ## 1. Поиск команды. Флаги, известные текущей команде, перешагиваются
  ##    вместе со значением, так что persistent-флаг корня можно написать
  ##    до подкоманды. Поиск стоп на `--`, на первом позиционном, который не
  ##    подкоманда, и на флаге, неизвестном текущей команде.
  ## 2. Флаги выбранной команды в любом месте остатка, между позиционными
  ##    тоже. `--` заканчивает флаги. Отрицательное число (`-4`, `-1.5`) —
  ##    позиционный, если у команды нет такого короткого флага-цифры.
  ##
  ## Отметки «флаг встретился» живут только в этом вызове.
  ##
  ## Two passes.
  ##
  ## 1. Command lookup. Flags known to the current command are stepped over
  ##    with their value, so a root persistent flag may come before the
  ##    subcommand. The lookup stops at `--`, at the first positional that is
  ##    not a subcommand, and at a flag the current command does not know.
  ## 2. Flags of the selected command anywhere in the rest, between
  ##    positionals too. `--` ends flags. A negative number (`-4`, `-1.5`) is
  ##    a positional unless the command has that digit as a short flag.
  ##
  ## "Flag was seen" marks live only for this call.
  var
    path = @[root]
    current = root
    rest: seq[string]
    i = 0
  while i < tokens.len:
    let tok = tokens[i]
    if tok == "--":
      break
    if isFlagToken(current, tok):
      # Ложный автофлаг не выбирает команду и не остаётся в rest: его
      # значение уже известно и равно false. Истинный и битый остаются,
      # поиск на них стоп, pre-scan разбирает их у текущей команды.
      # A false auto flag does not select the command and is not kept in
      # rest: its value is already known to be false. A true or invalid one
      # stays, lookup stops, and the pre-scan reads it on the current command.
      if falseAutoFlag(root, current, tok):
        inc i
        continue
      let start = i
      if not skipFlag(current, tokens, i):
        break
      rest.add tokens[start ..< i]
      continue
    let child = findChild(current, tok)
    if child.isNone:
      break
    current = child.get
    path.add current
    inc i
  if i < tokens.len:
    rest.add tokens[i .. ^1]

  # Help и version: до разбора значений, чтобы не мешали ни обязательные
  # флаги, ни ошибки в других флагах. Значение флага перешагивается.
  # Последнее упоминание побеждает. Help важнее version.
  # Help and version: before values are parsed, so neither required flags
  # nor errors in other flags get in the way. A flag value is stepped over.
  # The last mention wins. Help wins over version.
  let (askHelp, askVersion) = scanAuto(root, current, rest)
  if askHelp:
    return Parsed(path: path, args: @[], help: true)
  if askVersion:
    return Parsed(path: path, args: @[], version: true)

  var seen = newSeq[bool](current.flags.len)
  var args: seq[string]
  i = 0
  while i < rest.len:
    let tok = rest[i]
    if tok == "--":
      args.add rest[i + 1 .. ^1]
      break
    elif isFlagToken(current, tok):
      if isLongFlag(tok):
        parseLong(root, current, tok, rest, i, seen)
      else:
        parseShort(root, current, tok, rest, i, seen)
    else:
      args.add tok
      inc i
  finishAbsent(current, seen)
  Parsed(path: path, args: args)

proc table(rows: seq[tuple[left, right: string]]): string =
  ## Две колонки: два пробела отступа, левая колонка по максимуму, два пробела.
  ## Two columns: two spaces of indent, the left column padded to the widest, two spaces.
  var width = 0
  for r in rows:
    width = max(width, r.left.len)
  for i, r in rows:
    if i > 0:
      result.add "\n"
    var line = "  " & r.left.alignLeft(width)
    if r.right.len > 0:
      line.add "  " & r.right
    result.add line.strip(leading = false)

proc trimEnd(s: string): string =
  s.strip(leading = false, chars = {'\n', ' '})

proc flagRows(path: seq[Command]): seq[tuple[left, right: string]] =
  let cmd = path[^1]
  for f in cmd.flags.all:
    var left = (if f.short.isSome: "-" & $f.short.get & ", " else: "    ")
    left.add "--" & f.name
    for a in f.aliases:
      left.add ", --" & a
    if f.takesValue and f.hint.len > 0:
      left.add " <" & f.hint & ">"
    var notes: seq[string]
    if f.help.len > 0:
      notes.add f.help
    if f.required:
      notes.add "(required)"
    elif f.defaultText.len > 0:
      notes.add "(default: " & f.defaultText & ")"
    result.add (left, notes.join(" "))
  proc auto(longName: string, shortCh: char, free: tuple[l, s: bool], text: string):
      tuple[left, right: string] =
    if free.l and free.s:
      ("-" & $shortCh & ", --" & longName, text)
    elif free.l:
      ("    --" & longName, text)
    else:
      ("-" & $shortCh, text)
  let
    helpFree = (l: cmd.flags.findLong("help").isNone, s: cmd.flags.findShort('h').isNone)
    verFree = (l: cmd.flags.findLong("version").isNone, s: cmd.flags.findShort('V').isNone)
  if helpFree.l or helpFree.s:
    result.add auto("help", 'h', helpFree, "show this help")
  if path.len == 1 and cmd.version.len > 0 and (verFree.l or verFree.s):
    result.add auto("version", 'V', verFree, "print version")

proc helpText*(path: seq[Command]): string =
  ## Текст help выбранной команды (последняя в `path`). Только простой
  ## текст, порядок — как при регистрации; вывод детерминирован.
  ## Help text of the selected command (the last in `path`). Plain text,
  ## registration order; the output is deterministic.
  let cmd = path[^1]
  var blocks: seq[string]
  if cmd.help.len > 0:
    blocks.add trimEnd(cmd.help)
  var names: seq[string]
  for c in path:
    if c.name.len > 0:
      names.add c.name
  var usage = "  " & names.join(" ")
  if cmd.subcommands.len > 0:
    usage.add " <command>"
  usage.add " [flags]"
  if cmd.argsHint.len > 0:
    usage.add " " & cmd.argsHint
  blocks.add "Usage:\n" & usage
  if cmd.subcommands.len > 0:
    var rows: seq[tuple[left, right: string]]
    for child in cmd.subcommands:
      let label = (@[child.name] & child.aliases).join(", ")
      let firstLine = child.help.splitLines()[0]
      rows.add (label, firstLine)
    blocks.add "Commands:\n" & table(rows)
  blocks.add "Flags:\n" & table(flagRows(path))
  if cmd.epilog.len > 0:
    blocks.add trimEnd(cmd.epilog)
  blocks.join("\n\n") & "\n"

proc helpText*(parsed: Parsed): string =
  helpText(parsed.path)

proc helpText*(root: Command, names: seq[string] = @[]): string =
  ## Help по имени пути без разбора флагов: `helpText(root, @["set"])`.
  ## Help by a name path, without parsing flags: `helpText(root, @["set"])`.
  var path = @[root]
  for n in names:
    let child = findChild(path[^1], n)
    if child.isNone:
      raise newUnknownCommandError(n, path[^1].name, path[^1].subcommands.mapIt(it.name))
    path.add child.get
  helpText(path)

proc versionText*(root: Command): string =
  ## `имя версия\n`; пусто, если версия не задана.
  ## `name version\n`; empty when no version is set.
  if root.version.len == 0:
    return ""
  (if root.name.len > 0: root.name & " " else: "") & root.version & "\n"

proc wantsHelp*(parsed: Parsed): bool =
  ## Нет своего run: лист печатает help всегда, родитель — только без
  ## позиционных. `--help=false` это не отменяет.
  ## No run of its own: a leaf always prints help, a parent only when there
  ## are no positionals. `--help=false` does not cancel that.
  let cmd = parsed.path[^1]
  not cmd.isRunnable and (cmd.subcommands.len == 0 or parsed.args.len == 0)

proc describeLimit(limit: ArgLimit): string =
  if limit.max.isSome and limit.max.get == limit.min:
    "exactly " & $limit.min
  elif limit.max.isNone:
    "at least " & $limit.min
  elif limit.min == 0:
    "at most " & $limit.max.get
  else:
    "between " & $limit.min & " and " & $limit.max.get

proc checkArgs(cmd: Command, args: seq[string]) =
  if cmd.argLimit.holds(args.len):
    return
  let n = uint(args.len)
  raise newArgCountError(
    "expected " & describeLimit(cmd.argLimit) & " positional arguments, got " & $n,
    n,
    cmd.argLimit.min,
    cmd.argLimit.max,
  )

proc checkCommand(cmd: Command, args: seq[string]) =
  ## Родитель без своего run позиционные не принимает: первый из них —
  ## опечатка в имени подкоманды.
  ## A parent without its own run takes no positionals: the first one is a
  ## mistyped subcommand name.
  if args.len == 0 or cmd.subcommands.len == 0 or cmd.isRunnable:
    return
  var names: seq[string]
  for child in cmd.subcommands:
    names.add child.name
  raise newUnknownCommandError(args[0], cmd.name, names)

proc callHook(slot: Option[Handler], args: seq[string]) =
  if slot.isSome:
    slot.get()(args)

proc runHooks(parsed: Parsed): int =
  ## Ошибка pre-хука обрывает всё. Post-хуки идут всегда после run; все
  ## выполняются, наружу выходит ошибка run, а если её нет — первая
  ## ошибка post-хука.
  ## A pre-hook error aborts everything. Post hooks always run after run;
  ## all of them run, and the run error is raised, or, without one, the
  ## first post-hook error.
  let
    path = parsed.path
    args = parsed.args
    cmd = path[^1]
  for anc in path[0 ..< ^1]:
    callHook(anc.persPreRunImpl, args)
  callHook(cmd.preRunImpl, args)
  var failure: ref Exception = nil
  try:
    if cmd.runCodeImpl.isSome:
      result = cmd.runCodeImpl.get()(args)
    else:
      callHook(cmd.runImpl, args)
  except CatchableError as e:
    failure = e
  var posts: seq[Option[Handler]] = @[cmd.postRunImpl]
  for i in countdown(path.len - 2, 0):
    posts.add path[i].persPostRunImpl
  for hook in posts:
    try:
      callHook(hook, args)
    except CatchableError as e:
      if failure.isNil:
        failure = e
  if not failure.isNil:
    raise failure

proc executeCode*(root: Command, tokens: seq[string] = commandLineParams()): int =
  ## Как `execute`, но возвращает код выхода int-обработчика (0, если
  ## обработчик без кода или его нет).
  ## Like `execute`, but returns the exit code of an int handler (0 when the
  ## handler has no code or there is none).
  let parsed = parse(root, tokens)
  if parsed.version:
    stdout.write versionText(root)
    return 0
  if parsed.help or parsed.wantsHelp:
    stdout.write helpText(parsed)
    return 0
  checkCommand(parsed.path[^1], parsed.args)
  checkArgs(parsed.path[^1], parsed.args)
  runHooks(parsed)

proc execute*(root: Command, tokens: seq[string] = commandLineParams()) =
  ## Разбор, неизвестная команда, лимит, хуки. Ошибку CLI не печатает и
  ## процесс не завершает.
  ## Parse, unknown command, limit, hooks. Does not print a CLI error and
  ## does not exit the process.
  discard executeCode(root, tokens)

proc tryExecuteCode*(
    root: Command, tokens: seq[string] = commandLineParams()
): Result[int, ref CliError] =
  ## `tryExecute` с кодом выхода обработчика.
  ## `tryExecute` with the handler's exit code.
  try:
    ok(executeCode(root, tokens))
  except CliError as e:
    err(e)

proc tryExecute*(
    root: Command, tokens: seq[string] = commandLineParams()
): Result[void, ref CliError] =
  ## Ловит только `CliError`. Прочие исключения остаются сбоем программы.
  ## Catches only `CliError`. Other exceptions stay program failures.
  try:
    execute(root, tokens)
    ok()
  except CliError as e:
    err(e)

proc executeOrQuit*(
    root: Command, tokens: seq[string] = commandLineParams(), prefix = ""
) =
  ## Единственная точка `quit`. В тестах не вызывать.
  ## Ошибка CLI: `prefix` и текст в stderr, выход с `exitCode(err)`
  ## (ошибки использования — 2, остальные — 1, либо `err.code`).
  ## Успех: если int-обработчик вернул не 0, выход с этим кодом.
  ## The only `quit`. Do not call it from tests.
  ## A CLI error: `prefix` and the text on stderr, exit with `exitCode(err)`
  ## (usage errors 2, others 1, or `err.code`).
  ## Success: if an int handler returned non-zero, exit with that code.
  var code = 0
  try:
    code = executeCode(root, tokens)
  except CliError as e:
    e.gracefulHandle(prefix)
  if code != 0:
    quit code
