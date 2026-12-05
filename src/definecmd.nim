## Сахар cligen: из сигнатуры процедуры собирает ту же команду, что пишут руками.
##
## Разворот вставляет `var` в область вызова. `execute` вызывают там же,
## иначе адрес переменной не доживёт до запуска.
##
## Дефолт параметра `Option[T]` уже имеет тип `Option` и уходит в `addFlag`
## как есть. У скаляра и `seq` он оборачивается в `some`.
## Возврат `Result[T, E]` садится в result-перегрузку `setRun`: `Err`
## пробрасывается, успешное `T` отбрасывается. Код выхода — только обычный
## `int`, не `Result[int, E]`.
## Возврат `Future[...]` — ошибка компиляции: async задают через `setRun`.
## Любой другой возврат вызывается из обычного обработчика.
##
## Cligen-style sugar: a procedure signature becomes the same command written by hand.
##
## Expansion inserts `var`s at the call site. Call `execute` there too,
## or the variable's address will not survive until launch.
##
## A default on an `Option[T]` parameter is already an `Option` and is passed
## to `addFlag` as is. A scalar or `seq` default is wrapped in `some`.
## A `Result[T, E]` return uses the Result overload of `setRun`: `Err` is
## raised, a successful `T` is discarded. Only a plain `int` is an exit code,
## not `Result[int, E]`.
## A `Future[...]` return is a compile error: set async handlers with `setRun`.
## Any other return is called from an ordinary handler.

import std/macros
import std/options

template short*(value: char) {.pragma.}
  ## Короткое имя флага у параметра `defineCommand`.
  ## Short flag name on a `defineCommand` parameter.

template sep*(value: char) {.pragma.}
  ## Разделитель значений у параметра `seq[T]`: `--only a,b`.
  ## Value separator on a `seq[T]` parameter: `--only a,b`.

template help*(text: string) {.pragma.}
  ## Текст help у параметра или у самой процедуры `defineCommand`.
  ## Help text on a parameter or on the `defineCommand` procedure itself.

template aliases*(names: untyped) {.pragma.}
  ## Псевдонимы команды у процедуры `defineCommand`. Строка или список строк.
  ## Command aliases on a `defineCommand` procedure. A string or a list of strings.

template persistent*() {.pragma.}
  ## Persistent-флаг у параметра `defineCommand`.
  ## Persistent flag on a `defineCommand` parameter.

template hidden*() {.pragma.}
  ## Скрыть команду или флаг из help и completion. Разбор не меняется.
  ## Hide a command or a flag from help and completion. Parsing is unchanged.

template deprecated*(text: string) {.pragma.}
  ## Пометить команду или флаг устаревшими. Пустая строка — ошибка компиляции.
  ## Mark a command or a flag deprecated. An empty string is a compile error.

template epilog*(text: string) {.pragma.}
  ## Текст `epilog` у процедуры `defineCommand`.
  ## `epilog` text on a `defineCommand` procedure.

template argsHint*(text: string) {.pragma.}
  ## `argsHint` у процедуры `defineCommand`.
  ## `argsHint` on a `defineCommand` procedure.

type ParamInfo = object
  name: string
  typ: NimNode
  defaultNode: NimNode
  shortNode: NimNode
  sepNode: NimNode
  help: string
  positional: bool
  isBool: bool
  persistent: bool
  hidden: bool
  deprecated: string

proc isBoolType(t: NimNode): bool =
  t.eqIdent("bool")

proc isPositionalArgs(name: string, t: NimNode): bool =
  ## Позиционные — только параметр `args: seq[string]`.
  ## У типизированной процедуры тип часто остаётся `BracketExpr`,
  ## но иногда `repr` уже показывает `seq[string]`.
  ## Positionals are only the parameter `args: seq[string]`.
  ## On a typed procedure the type often stays a `BracketExpr`,
  ## but sometimes `repr` already shows `seq[string]`.
  if name != "args":
    return false
  if t.kind == nnkBracketExpr and t.len >= 2 and t[0].eqIdent("seq") and
      t[^1].eqIdent("string"):
    return true
  let text = t.repr
  text == "seq[string]" or (text.len >= 11 and text[^11 .. ^1] == "seq[string]")

proc bare(n: NimNode): NimNode =
  if n.kind == nnkPostfix:
    n[1]
  else:
    n

proc nodeText(n: NimNode): string =
  let b = bare(n)
  if b.kind in {nnkIdent, nnkSym, nnkAccQuoted}:
    $b
  else:
    b.strVal

proc applyPragma(p: NimNode, info: var ParamInfo) =
  if p.kind in {nnkIdent, nnkSym, nnkAccQuoted}:
    if p.eqIdent("persistent"):
      info.persistent = true
      return
    if p.eqIdent("hidden"):
      info.hidden = true
      return
    if p.eqIdent("deprecated"):
      error("deprecated requires a non-empty message", p)
  let (key, val) =
    if p.kind == nnkExprColonExpr and p.len == 2:
      (p[0], p[1])
    elif p.kind == nnkCall and p.len == 2:
      (p[0], p[1])
    else:
      return
  if key.eqIdent("persistent"):
    error("persistent takes no value", p)
  elif key.eqIdent("hidden"):
    error("hidden takes no value", p)
  elif key.eqIdent("deprecated"):
    if val.kind notin {nnkStrLit, nnkTripleStrLit, nnkRStrLit} or val.strVal.len == 0:
      error("deprecated requires a non-empty message", p)
    info.deprecated = val.strVal
  elif key.eqIdent("short"):
    info.shortNode = val
  elif key.eqIdent("sep"):
    info.sepNode = val
  elif key.eqIdent("help") and val.kind in {nnkStrLit, nnkTripleStrLit, nnkRStrLit}:
    info.help = val.strVal

proc readPragmas(prag: NimNode, info: var ParamInfo) =
  if prag.kind != nnkPragma:
    return
  for p in prag:
    applyPragma(p, info)

proc takeName(n: NimNode, info: var ParamInfo) =
  if n.kind == nnkPragmaExpr:
    takeName(n[0], info)
    readPragmas(n[1], info)
  elif n.kind in {nnkIdent, nnkSym, nnkAccQuoted}:
    info.name = $n
  else:
    error("unsupported parameter name", n)

proc collectParams(params: NimNode): seq[ParamInfo] =
  for i in 1 ..< params.len:
    let id = params[i]
    expectKind(id, nnkIdentDefs)
    let typ = id[^2]
    let defNode = id[^1]
    for n in 0 ..< id.len - 2:
      var info = ParamInfo(typ: typ, defaultNode: defNode, shortNode: newEmptyNode(), sepNode: newEmptyNode())
      takeName(id[n], info)
      info.positional = isPositionalArgs(info.name, typ)
      info.isBool = isBoolType(typ)
      result.add info

type RoutineMeta = object
  help: string
  aliases: seq[string]
  epilog: string
  argsHint: string
  hidden: bool
  deprecated: string

proc pragmaPair(p: NimNode): tuple[key, val: NimNode] =
  if p.kind == nnkExprColonExpr and p.len == 2:
    (p[0], p[1])
  elif p.kind == nnkCall and p.len == 2:
    (p[0], p[1])
  else:
    (nil, nil)

proc stringLiteral(n: NimNode): bool =
  n != nil and n.kind in {nnkStrLit, nnkTripleStrLit, nnkRStrLit}

proc readAliasList(val: NimNode): seq[string] =
  if stringLiteral(val):
    return @[val.strVal]
  if val != nil and val.kind == nnkBracket:
    for el in val:
      if not stringLiteral(el):
        error("aliases expects strings", el)
      result.add el.strVal
  else:
    error("aliases expects a string or a list of strings", val)

proc checkAliases(fnName: string, aliases: seq[string], at: NimNode) =
  var seen = @[fnName]
  for a in aliases:
    if a.len == 0:
      error("empty command alias", at)
    if a in seen:
      error("duplicate command name: " & a, at)
    seen.add a

proc routineMeta(pragmas: NimNode, fnName: string): RoutineMeta =
  if pragmas.kind != nnkPragma:
    return
  for p in pragmas:
    if p.kind in {nnkIdent, nnkSym, nnkAccQuoted} and p.eqIdent("hidden"):
      result.hidden = true
      continue
    if p.kind in {nnkIdent, nnkSym, nnkAccQuoted} and p.eqIdent("deprecated"):
      error("deprecated requires a non-empty message", p)
    let (key, val) = pragmaPair(p)
    if key == nil:
      continue
    if key.eqIdent("hidden"):
      error("hidden takes no value", p)
    elif key.eqIdent("deprecated"):
      if not stringLiteral(val) or val.strVal.len == 0:
        error("deprecated requires a non-empty message", p)
      result.deprecated = val.strVal
    elif key.eqIdent("help") and stringLiteral(val):
      result.help = val.strVal
    elif key.eqIdent("epilog") and stringLiteral(val):
      result.epilog = val.strVal
    elif key.eqIdent("argsHint") and stringLiteral(val):
      result.argsHint = val.strVal
    elif key.eqIdent("aliases"):
      result.aliases = readAliasList(val)
      checkAliases(fnName, result.aliases, p)

proc named(name: string, value: NimNode): NimNode =
  newTree(nnkExprEqExpr, ident(name), value)

proc aliasPrefix(items: seq[string]): NimNode =
  var bracket = newNimNode(nnkBracket)
  for item in items:
    bracket.add newLit(item)
  newTree(nnkPrefix, ident("@"), bracket)

proc typeHead(t: NimNode): string =
  if t.kind == nnkBracketExpr and t.len >= 1:
    nodeText(t[0])
  elif t.kind in {nnkIdent, nnkSym, nnkAccQuoted}:
    nodeText(t)
  else:
    ""

proc isOptionType(t: NimNode): bool =
  typeHead(t) == "Option"

proc isFutureType(t: NimNode): bool =
  ## `Future[void]`, `Future[int]`, `Future[Result[...]]`.
  ## `{.async.}` rewrites the return as `owned(Future[void])`. That generic
  ## is a call of `[]`, and `owned` may be an unresolved symbol choice.
  var n = t
  while n.kind == nnkCall and n.len >= 2 and n[0].eqIdent("owned"):
    n = n[1]
  if n.kind == nnkCall and n.len >= 2 and n[0].eqIdent("[]"):
    return n[1].eqIdent("Future")
  typeHead(n) == "Future"

proc isResultType(t: NimNode): bool =
  ## Любой `Result[T, E]`. Успешное `T` отбрасывает `setRun`, в том числе int.
  ## Any `Result[T, E]`. `setRun` discards a successful `T`, including int.
  t.kind == nnkBracketExpr and typeHead(t) == "Result" and t.len >= 3

macro defineCommand*(fn: typed, dest: untyped): untyped =
  ## Декларативно превращает процедуру-обработчик в `Command`.
  ## Первый аргумент — обработчик, второй — имя переменной будущей `Command`.
  ## Declaratively turns a handler procedure into a `Command`.
  ## The first argument is the handler, the second is the name of the `Command` variable.
  let impl = fn.getImpl()
  if impl.kind notin {nnkProcDef, nnkFuncDef, nnkLambda}:
    error("defineCommand expects a procedure", fn)
  if impl.kind != nnkLambda and impl[2].kind != nnkEmpty:
    error("defineCommand supports concrete procedures only", fn)

  let paramsNode = impl[3]
  let ret = paramsNode[0]
  if isFutureType(ret):
    error("defineCommand does not accept async procedures; use setRun with a Future handler", fn)
  let fnName =
    if impl.kind == nnkLambda:
      "command"
    else:
      nodeText(impl[0])
  let meta =
    if impl.kind == nnkLambda:
      RoutineMeta()
    else:
      routineMeta(impl[4], fnName)
  let params = collectParams(paramsNode)
  let someSym = bindSym("some")
  let newCommandId = ident("newCommand")
  let addFlagId = ident("addFlag")
  let setRunId = ident("setRun")
  result = newStmtList()

  var slots: seq[tuple[sym: NimNode, positional: bool]]
  for p in params:
    if p.positional:
      slots.add (genSym(nskParam, "args"), true)
      continue
    let sym = genSym(nskVar, p.name)
    slots.add (sym, false)
    let typNode = p.typ.copyNimTree()
    if p.defaultNode.kind == nnkEmpty:
      result.add quote do:
        var `sym`: `typNode`
    else:
      let init = p.defaultNode.copyNimTree()
      result.add quote do:
        var `sym`: `typNode` = `init`

  let
    nameLit = newLit(fnName)
    helpLit = newLit(meta.help)
    aliasNode = aliasPrefix(meta.aliases)
    hiddenLit = newLit(meta.hidden)
    deprecatedLit = newLit(meta.deprecated)
  result.add quote do:
    var `dest` = `newCommandId`(
      `nameLit`, `helpLit`, `aliasNode`, `hiddenLit`, `deprecatedLit`
    )
  if meta.epilog.len > 0:
    let ep = newLit(meta.epilog)
    result.add quote do:
      `dest`.epilog = `ep`
  if meta.argsHint.len > 0:
    let hint = newLit(meta.argsHint)
    result.add quote do:
      `dest`.argsHint = `hint`

  for i, p in params:
    if p.positional:
      continue
    let sym = slots[i].sym
    var call = newCall(addFlagId, dest.copyNimTree(), newLit(p.name), sym)
    if p.defaultNode.kind != nnkEmpty:
      let defExpr =
        if isOptionType(p.typ):
          p.defaultNode.copyNimTree()
        else:
          newCall(someSym, p.defaultNode.copyNimTree())
      call.add named("default", defExpr)
    elif not p.isBool and not isOptionType(p.typ):
      call.add named("required", newLit(true))
    if p.shortNode.kind != nnkEmpty:
      call.add named("short", newCall(someSym, p.shortNode.copyNimTree()))
    if p.sepNode.kind != nnkEmpty:
      call.add named("sep", newCall(someSym, p.sepNode.copyNimTree()))
    if p.help.len > 0:
      call.add named("help", newLit(p.help))
    if p.persistent:
      call.add named("persistent", newLit(true))
    call.add named("hidden", newLit(p.hidden))
    call.add named("deprecated", newLit(p.deprecated))
    result.add call

  var invocation = newCall(fn)
  let argsSym = genSym(nskParam, "args")
  for i, p in params:
    if p.positional:
      invocation.add argsSym
    else:
      invocation.add slots[i].sym
  let retNode = ret.copyNimTree()
  if isResultType(ret):
    result.add quote do:
      `dest`.`setRunId`(
        proc(`argsSym`: seq[string]): `retNode` =
          `invocation`
      )
  elif ret.kind == nnkEmpty:
    result.add quote do:
      `dest`.`setRunId`(
        proc(`argsSym`: seq[string]) =
          `invocation`
      )
  elif ret.eqIdent("int"):
    result.add quote do:
      `dest`.`setRunId`(
        proc(`argsSym`: seq[string]): int =
          `invocation`
      )
  else:
    result.add quote do:
      `dest`.`setRunId`(
        proc(`argsSym`: seq[string]) =
          discard `invocation`
      )
