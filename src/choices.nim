## Литералы и выбор из enum с рендерингом имён.
##
## `Literal` — строка из фиксированного списка, `Choice` — значение enum,
## которое в CLI выглядит как `renderName($value, style)`. Оба типа проверяют
## свой список/имена при первом использовании: у `distinct`-типов нет хука
## инициализации, поэтому проверка стоит в `fromString`, `argHint` и
## `staticCompletions`.
##
## Literals and enum choices with name rendering.
##
## `Literal` is a string from a fixed list; `Choice` is an enum value that looks
## like `renderName($value, style)` on the CLI. Both validate their list/names on
## first use: `distinct` types have no initialization hook, so the check lives in
## `fromString`, `argHint`, and `staticCompletions`.

import std/macros
import std/options
import std/strutils
import ./commands/completion_types

type
  NameStyle* = enum
    ## Как имя enum превращается в строку CLI.
    ## How an enum name turns into a CLI string.
    nsAsIs
    nsLower
    nsCamelCase
    nsPascalCase
    nsSnakeCase
    nsKebabCase
    nsScreamingSnakeCase

  Literal*[V: static seq[string]] = distinct string
    ## Строка, допустимые значения которой заданы статическим списком `V`.
    ## A string whose allowed values are the static list `V`.

  Choice*[E: enum, style: static NameStyle] = distinct E
    ## Значение enum `E`, отображаемое в CLI через `style`.
    ## An `E` enum value rendered on the CLI through `style`.

const NameSeparators = {'_', '-', ' ', '.'}

func flushWord(words: var seq[string], cur: var string) =
  ## Отдаёт накопленное слово и очищает буфер.
  ## Emits the accumulated word and clears the buffer.
  if cur.len > 0:
    words.add cur
    cur.setLen(0)

func isAcronymWord(s: string): bool =
  ## Сегмент без строчных букв, в котором есть хотя бы одна заглавная.
  ## A segment without lowercase letters that contains at least one uppercase.
  if s.len < 2:
    return false
  result = false
  for ch in s:
    if ch in {'a' .. 'z'}:
      return false
    if ch in {'A' .. 'Z'}:
      result = true

func capitalizeWord(s: string): string =
  ## Первая буква заглавная, остальные строчные.
  ## The first letter is uppercase and the rest are lowercase.
  if s.len == 0:
    return ""
  result = s.toLowerAscii()
  result[0] = toUpperAscii(result[0])

func splitWords*(s: string): seq[string] =
  ## Режет имя на слова: разделители `_`, `-`, пробел, точка; граница после
  ## строчной/цифры перед заглавной или после аббревиатуры из двух и более букв
  ## перед заглавной, за которой идёт строчная. Цифры остаются с предыдущим словом,
  ## пустые сегменты отбрасываются.
  ## Splits a name into words: `_`, `-`, space, and dot are separators; a boundary
  ## is inserted after a lowercase/digit before an uppercase, or after an acronym
  ## of two or more letters before an uppercase followed by lowercase. Digits stay
  ## with the previous word and empty segments are dropped.
  var cur = ""
  for i, ch in s:
    if ch in NameSeparators:
      flushWord(result, cur)
    elif ch in {'A' .. 'Z'}:
      var boundary = false
      if cur.len > 0:
        let last = cur[^1]
        if last in {'a' .. 'z', '0' .. '9'}:
          boundary = true
        elif cur.len >= 2 and isAcronymWord(cur) and
            i + 1 < s.len and s[i + 1] in {'a' .. 'z'}:
          boundary = true
      if boundary:
        flushWord(result, cur)
      cur.add ch
    else:
      cur.add ch
  flushWord(result, cur)

func renderName*(s: string, style: NameStyle): string =
  ## Приводит имя к стилю CLI. `nsAsIs` возвращает вход без изменений,
  ## `nsLower` только опускает регистр и сохраняет разделители.
  ## Renders a name in a CLI style. `nsAsIs` returns the input unchanged;
  ## `nsLower` only lowercases it and keeps the separators.
  if style == nsAsIs:
    return s
  if style == nsLower:
    return s.toLowerAscii()

  let words = splitWords(s)
  case style
  of nsAsIs, nsLower:
    s
  of nsCamelCase:
    var parts: seq[string]
    for i, word in words:
      if i == 0:
        parts.add word.toLowerAscii()
      else:
        parts.add capitalizeWord(word)
    parts.join("")
  of nsPascalCase:
    var parts: seq[string]
    for word in words:
      parts.add capitalizeWord(word)
    parts.join("")
  of nsSnakeCase:
    var parts: seq[string]
    for word in words:
      parts.add word.toLowerAscii()
    parts.join("_")
  of nsKebabCase:
    var parts: seq[string]
    for word in words:
      parts.add word.toLowerAscii()
    parts.join("-")
  of nsScreamingSnakeCase:
    var parts: seq[string]
    for word in words:
      parts.add word.toUpperAscii()
    parts.join("_")

func literalError*(values: seq[string]): string =
  ## Первая проблема в статическом списке литералов или пустая строка.
  ## The first problem in a literal value list, or an empty string.
  if values.len == 0:
    return "literal list is empty"
  var seen: seq[string]
  for i, item in values:
    if item.len == 0:
      return "literal value at index " & $i & " is empty"
    if '|' in item:
      return "literal value contains '|': " & item
    if item in seen:
      return "duplicate literal value: " & item
    seen.add item

func choiceError[E: enum](_: typedesc[E], style: NameStyle): string =
  ## Отрендеренные имена enum не должны совпадать.
  ## Rendered enum names must not collide.
  var seen: seq[string]
  for v in low(E) .. high(E):
    let name = renderName($v, style)
    if name in seen:
      return "choice name collision after rendering: " & name
    seen.add name

func intoLiteral*[E: enum](_: typedesc[E], style = nsAsIs): seq[string] =
  ## Значения enum, отрендеренные в стиль. Результат пригоден для `const` и
  ## `Literal`.
  ## Enum values rendered in the style. The result is usable in `const` and
  ## `Literal`.
  for v in low(E) .. high(E):
    result.add renderName($v, style)

macro literalType*(name: untyped, values: untyped): untyped =
  ## `literalType Name, @["a", "b"]` разворачивается в скрытый `const` и
  ## `type Name = Literal[const]`. Список проверяется в `static`-блоке.
  ## Expands to a hidden `const` and `type Name = Literal[const]`. The list is
  ## checked in a `static` block.
  let hidden = genSym(nskConst, "literalValues")
  let check = bindSym"literalError"
  result = quote do:
    const `hidden` = `values`
    static:
      let err = `check`(`hidden`)
      doAssert err.len == 0, err
    type `name` = Literal[`hidden`]

proc `$`*[T: Literal](x: T): string =
  ## Значение литерала как есть.
  ## The literal value as is.
  string(x)

proc literalValues*[V: static seq[string]](
    _: typedesc[Literal[V]]
): seq[string] =
  ## Static list of a literal type.
  ## Статический список литерального типа.
  V

func literalProblem*[V: static seq[string]](_: typedesc[Literal[V]]): string =
  ## Проблема статического списка литерала или пустая строка.
  ## The literal list problem, or an empty string.
  literalError(V)

func literalProblem*[T](_: typedesc[Option[T]]): string =
  ## Проблема вложенного литерала в `Option`.
  ## Nested literal problem inside `Option`.
  mixin literalProblem
  when compiles(literalProblem(T)):
    literalProblem(T)
  else:
    ""

func literalProblem*[T](_: typedesc[seq[T]]): string =
  ## Проблема вложенного литерала в `seq`.
  ## Nested literal problem inside `seq`.
  mixin literalProblem
  when compiles(literalProblem(T)):
    literalProblem(T)
  else:
    ""

func literalProblem*[T](_: typedesc[T]): string =
  ## У типа нет проблем литерала. / The type has no literal problem.
  ""

proc fromString*[T: Literal](_: typedesc[T], s: string): T =
  ## Допустимое значение возвращается, недопустимое кидает `ValueError`
  ## (парсер превращает его в `ParsingFlagError`). Список проверяется здесь же.
  ## A valid value is returned; an invalid one raises `ValueError` (the parser
  ## turns it into `ParsingFlagError`). The list is validated here too.
  ##
  ## `T`, not `Literal[V]`, keeps Nim 2.2 from crashing while resolving the
  ## `mixin fromString` call in `addFlag` for unrelated flag types.
  ## `T`, а не `Literal[V]`, не даёт Nim 2.2 упасть при разрешении
  ## `mixin fromString` в `addFlag` для посторонних типов флагов.
  static:
    let err = literalError(literalValues(T))
    doAssert err.len == 0, err
  if s notin literalValues(T):
    raise newException(ValueError, "invalid literal value: " & s)
  T(s)

proc argHint*[V: static seq[string]](_: typedesc[Literal[V]]): string =
  ## Подсказка help: значения через `|`.
  ## Help hint: values joined by `|`.
  static:
    let err = literalError(V)
    doAssert err.len == 0, err
  result = V.join("|")

proc staticCompletions*[V: static seq[string]](
    _: typedesc[Literal[V]]
): seq[Completion] =
  ## Статические значения литерала.
  ## The static literal values.
  static:
    let err = literalError(V)
    doAssert err.len == 0, err
  result = newSeqOfCap[Completion](V.len)
  for item in V:
    result.add completion(item)

proc staticCompletionDirectives*[V: static seq[string]](
    _: typedesc[Literal[V]]
): CompletionDirectives =
  ## Литерал не дополняется файлами.
  ## A literal does not complete files.
  {cdNoFileComp}

template literal*[V: static seq[string]](
    T: typedesc[Literal[V]], s: static string
): Literal[V] =
  ## Проверяет вхождение `s` в список на этапе компиляции.
  ## Checks that `s` belongs to the list at compile time.
  static:
    let err = literalError(V)
    doAssert err.len == 0, err
    doAssert s in V, "literal value not in list: " & s
  Literal[V](s)

proc `$`*[E: enum, style: static NameStyle](x: Choice[E, style]): string =
  ## Отрендеренное имя выбранного значения.
  ## The rendered name of the selected value.
  renderName($(E(x)), style)

proc toEnum*[E: enum, style: static NameStyle](x: Choice[E, style]): E =
  ## Исходное значение enum.
  ## The original enum value.
  E(x)

proc fromString*[E: enum, style: static NameStyle](
    T: typedesc[Choice[E, style]], s: string
): Choice[E, style] =
  ## Ищет enum по отрендеренному имени. Недопустимое имя кидает `ValueError`;
  ## коллизия имён — ошибка компиляции при первом использовании типа.
  ## Finds an enum by its rendered name. An invalid name raises `ValueError`;
  ## a name collision is a compile error on first use of the type.
  static:
    let err = choiceError(E, style)
    doAssert err.len == 0, err
  for v in low(E) .. high(E):
    if renderName($v, style) == s:
      return Choice[E, style](v)
  raise newException(ValueError, "invalid choice value: " & s)

proc argHint*[E: enum, style: static NameStyle](
    _: typedesc[Choice[E, style]]
): string =
  ## Подсказка help: отрендеренные имена через `|`.
  ## Help hint: rendered names joined by `|`.
  static:
    let err = choiceError(E, style)
    doAssert err.len == 0, err
  var parts: seq[string]
  for v in low(E) .. high(E):
    parts.add renderName($v, style)
  parts.join("|")

proc staticCompletions*[E: enum, style: static NameStyle](
    _: typedesc[Choice[E, style]]
): seq[Completion] =
  ## Статические значения выбора.
  ## The static choice values.
  static:
    let err = choiceError(E, style)
    doAssert err.len == 0, err
  result = newSeqOfCap[Completion](ord(high(E)) - ord(low(E)) + 1)
  for v in low(E) .. high(E):
    result.add completion(renderName($v, style))

proc staticCompletionDirectives*[E: enum, style: static NameStyle](
    _: typedesc[Choice[E, style]]
): CompletionDirectives =
  ## Выбор не дополняется файлами.
  ## A choice does not complete files.
  {cdNoFileComp}

template choice*[E: enum, style: static NameStyle](
    T: typedesc[Choice[E, style]], s: static string
): Choice[E, style] =
  ## Проверяет вхождение `s` в отрендеренные имена на этапе компиляции.
  ## Checks that `s` is one of the rendered names at compile time.
  static:
    let err = choiceError(E, style)
    doAssert err.len == 0, err
    var found = false
    for v in low(E) .. high(E):
      if renderName($v, style) == s:
        found = true
    doAssert found, "choice value not in enum: " & s
  fromString(Choice[E, style], s)
