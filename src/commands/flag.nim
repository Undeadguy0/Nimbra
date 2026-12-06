## Набор флагов одной команды.
##
## Источник правды — `seq`. Таблицы хранят индекс в этой seq, не копию
## флага и не `ref`. Флаги только дописываются: удаление из середины
## сдвинуло бы индексы.
##
## Flag set of one command.
##
## The source of truth is a `seq`. The tables store an index into that seq,
## not a copy of the flag and not a `ref`. Flags are only appended: removing
## from the middle would shift the indexes.

import std/tables
import std/options
from ../exceptions import raiseCli
import completion_types

export completion_types

type
  Flag* = object
    ## Один флаг. `onValue` / `onAbsent` — замыкания на переменную пользователя.
    ## One flag. `onValue` / `onAbsent` are closures over the user's variable.
    name*: string
    aliases*: seq[string]
    short*: Option[char]
    help*: string
    persistent*: bool
    ownerId*: int
      ## 0 — флаг этой команды. Иначе id предка, которому флаг принадлежал.
      ## 0 means the command owns the flag. Otherwise the ancestor's id.
    takesValue*: bool
    hint*: string
      ## Плейсхолдер значения в help (`int`, `Fast|Slow`). Пусто у bool.
      ## Value placeholder in help (`int`, `Fast|Slow`). Empty for bool.
    required*: bool
    defaultText*: string
      ## Дефолт для help; пусто, если дефолта нет или его нельзя показать.
      ## Default for help; empty when there is none or it cannot be shown.
    hidden*: bool
      ## Не попадает в help и completion. Разбор по имени не меняется.
      ## Left out of help and completion. Parsing by name is unchanged.
    deprecated*: string
      ## Непустая строка — флаг устарел. Предупреждение: `Flag --name is deprecated: <text>`.
      ## Из help и completion убирается. Пустая строка — обычный флаг.
      ## A non-empty string marks the flag deprecated. The warning is
      ## `Flag --name is deprecated: <text>`. Omitted from help and completion.
      ## An empty string is an ordinary flag.
    onValue*: proc(raw: string; first: bool) {.closure.}
      ## `first` — первое упоминание флага в этом `parse`. Скаляр его
      ## игнорирует. Список на первом упоминании заменяет значение.
      ## `first` is the first mention of the flag in this `parse`. A scalar
      ## ignores it. A list replaces its value on the first mention.
    onAbsent*: proc() {.closure.}
    valueCompletions*: seq[Completion]
      ## Явные значения флага. Пусто — fallback на `valueCompletionFunction`.
      ## Explicit values of the flag. Empty means fall back to `valueCompletionFunction`.
    valueCompletionFunction*: CompletionFunc
      ## Динамическое дополнение значения. Задаётся сеттером `Command`.
      ## Dynamic value completion. Set by a `Command` setter.
    valueDirectives*: CompletionDirectives
      ## Директивы статических значений. / Directives of the static values.
    valueFileExts*: seq[string]
      ## Расширения для `cdFilterFileExt`, уже без ведущей точки.
      ## Extensions for `cdFilterFileExt`, already without the leading dot.

  FlagSet* = object
    flags: seq[Flag]
    byLong: Table[string, int]
    byShort: Table[char, int]

proc indexKeys(f: Flag): seq[string] =
  ## Имя и алиасы, которые займут `byLong`. Пустое и повтор внутри флага — ошибка.
  ## Name and aliases that will occupy `byLong`. Empty or an internal duplicate is an error.
  if f.name.len == 0:
    raiseCli("flag without name")
  result = @[f.name]
  for a in f.aliases:
    if a.len == 0:
      raiseCli("empty flag alias", f.name)
    if a in result:
      raiseCli("duplicate flag: --" & a, a)
    result.add a

proc rejectOccupied(s: FlagSet, f: Flag, keys: seq[string]) =
  for n in keys:
    if n in s.byLong:
      raiseCli("duplicate flag: --" & n, n)
  if f.short.isSome:
    let ch = f.short.get
    if ch in s.byShort:
      raiseCli("duplicate flag: -" & $ch, $ch)

proc checkAdd*(s: FlagSet, f: Flag) =
  ## Те же отказы, что у `add`, но набор не меняет.
  ## Регистрация сначала обходит поддерево и только потом копирует флаги.
  ## The same rejections as `add`, without changing the set.
  ## Registration walks the subtree first and copies flags only after that.
  let keys = indexKeys(f)
  rejectOccupied(s, f, keys)

proc add*(s: var FlagSet, f: Flag) =
  ## Кладёт флаг в конец. Повтор имени, алиаса или короткого имени — ошибка регистрации.
  ## Appends a flag. A repeated name, alias, or short name is a registration error.
  let keys = indexKeys(f)
  rejectOccupied(s, f, keys)
  let idx = s.flags.len
  s.flags.add f
  for n in keys:
    s.byLong[n] = idx
  if f.short.isSome:
    s.byShort[f.short.get] = idx

proc findLong*(s: FlagSet, name: string): Option[int] =
  ## Индекс флага по длинному имени или алиасу.
  ## Flag index by long name or alias.
  if name in s.byLong:
    some(s.byLong[name])
  else:
    none(int)

proc findShort*(s: FlagSet, ch: char): Option[int] =
  if ch in s.byShort:
    some(s.byShort[ch])
  else:
    none(int)

proc len*(s: FlagSet): int =
  s.flags.len

proc takesValue*(s: FlagSet, i: int): bool =
  s.flags[i].takesValue

proc required*(s: FlagSet, i: int): bool =
  s.flags[i].required

proc longName*(s: FlagSet, i: int): string =
  ## Каноническое имя, без ведущих дефисов.
  ## Canonical name, without leading dashes.
  s.flags[i].name

proc invokeValue*(s: FlagSet, i: int, raw: string, first: bool) =
  ## Замыкание копируется как ref и живёт дольше временной копии `Flag`.
  ## The closure is copied as a ref and outlives the temporary `Flag` copy.
  let fn = s.flags[i].onValue
  fn(raw, first)

proc invokeAbsent*(s: FlagSet, i: int) =
  let fn = s.flags[i].onAbsent
  fn()

proc `[]`*(s: FlagSet, i: int): Flag =
  ## Флаг по индексу регистрации.
  ## Flag by registration index.
  s.flags[i]

proc setValueCompletion*(
    s: var FlagSet,
    i: int,
    values: seq[Completion],
    directives: CompletionDirectives,
    fileExts: seq[string],
) =
  ## Статические значения значения флага и их директивы. Функция очищается:
  ## явная регистрация перекрывает динамическую.
  ## Static value completions and their directives. The function is cleared:
  ## explicit registration overrides a dynamic one.
  s.flags[i].valueCompletions = values
  s.flags[i].valueCompletionFunction = nil
  s.flags[i].valueDirectives = directives
  s.flags[i].valueFileExts = fileExts

proc setValueCompletion*(s: var FlagSet, i: int, fn: CompletionFunc) =
  ## Динамическое дополнение значения. Список очищается.
  ## Dynamic value completion. The static list is cleared.
  s.flags[i].valueCompletions = @[]
  s.flags[i].valueCompletionFunction = fn
  s.flags[i].valueDirectives = {}
  s.flags[i].valueFileExts = @[]

proc setValueCompletion*(
    s: var FlagSet,
    i: int,
    fn: CompletionFunc,
    directives: CompletionDirectives,
) =
  ## Динамическое дополнение с фиксированными директивами обёртки.
  ## Dynamic completion with directives fixed by a wrapper.
  s.flags[i].valueCompletions = @[]
  s.flags[i].valueCompletionFunction = fn
  s.flags[i].valueDirectives = directives
  s.flags[i].valueFileExts = @[]

proc clearValueCompletion*(s: var FlagSet, i: int) =
  ## Полная очистка всех полей дополнения значения.
  ## Clears every value completion field.
  s.flags[i].valueCompletions = @[]
  s.flags[i].valueCompletionFunction = nil
  s.flags[i].valueDirectives = {}
  s.flags[i].valueFileExts = @[]

proc all*(s: FlagSet): seq[Flag] =
  ## Флаги в порядке регистрации (для help).
  ## Flags in registration order (for help).
  s.flags

proc persistentFlags*(s: FlagSet): seq[Flag] =
  ## Копии для потомков. Замыкание общее, индекс у потомка будет свой.
  ## Copies for descendants. The closure is shared; the child's index is its own.
  for f in s.flags:
    if f.persistent:
      result.add f
