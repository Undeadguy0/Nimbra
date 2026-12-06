## Типы и авто-значения дополнения. Модуль не знает про `Command`, `Flag` и `complete.nim`.
## Completion types and automatic completion values. Independent of `Command`, `Flag`, and `complete.nim`.

import std/options
import std/strutils

type
  Completion* = object
    value*: string
    description*: string

  CompletionDirective* = enum
    cdNoFileComp
    cdNoSpace
    cdFilterDirs
    cdFilterFiles
    cdFilterFileExt
    cdKeepOrder
    cdError

  CompletionDirectives* = set[CompletionDirective]

  CompletionResult* = object
    items*: seq[Completion]
    directives*: CompletionDirectives
    fileExts*: seq[string]
    diagnostic*: string

  CompletionContext* = object
    rootName*: string
    path*: seq[string]
    words*: seq[string]
    args*: seq[string]
    current*: string
    flag*: string
    flagToken*: string
    eqPrefix*: string
    afterDoubleDash*: bool

  CompletionFunc* = proc(ctx: CompletionContext): CompletionResult {.closure.}

proc completion*(value: string, description = ""): Completion =
  Completion(value: value, description: description)

proc normalizeFileExts*(exts: openArray[string]): seq[string] =
  for raw in exts:
    let ext =
      if raw.len > 0 and raw[0] == '.':
        raw[1 .. ^1]
      else:
        raw
    if ext.len == 0:
      continue
    var bad = false
    for ch in ext:
      if ch in {'/', '\\', ' ', '\t'}:
        bad = true
        break
    if not bad and ext notin result:
      result.add ext

proc validateDirectives*(result: var CompletionResult) =
  var issues: seq[string]
  if cdNoFileComp in result.directives and
      (result.directives * {cdFilterDirs, cdFilterFiles, cdFilterFileExt}).len > 0:
    issues.add "cdNoFileComp conflicts with file/dir filter directives"
  if cdFilterDirs in result.directives and cdFilterFiles in result.directives:
    issues.add "cdFilterDirs and cdFilterFiles are mutually exclusive"
  if cdFilterFileExt in result.directives and result.fileExts.len == 0:
    issues.add "cdFilterFileExt requires non-empty fileExts"
  if issues.len > 0:
    result.directives.incl cdError
    let msg = issues.join("; ")
    if result.diagnostic.len == 0:
      result.diagnostic = msg
    else:
      result.diagnostic.add "; " & msg

proc completionResult*(
  items: openArray[Completion],
  directives: CompletionDirectives = {},
  fileExts: openArray[string] = [],
): CompletionResult =
  result = CompletionResult(
    items: @items,
    directives: directives,
    fileExts: normalizeFileExts(fileExts),
  )
  validateDirectives(result)

proc completionResult*(
  items: openArray[string],
  directives: CompletionDirectives = {},
  fileExts: openArray[string] = [],
): CompletionResult =
  var comps = newSeqOfCap[Completion](items.len)
  for item in items:
    comps.add completion(item)
  completionResult(comps, directives, fileExts)

proc staticCompletions*[T: enum](_: typedesc[T]): seq[Completion] =
  result = newSeq[Completion]()
  for v in low(T) .. high(T):
    result.add completion($v)

proc staticCompletions*[T](_: typedesc[T]): seq[Completion] =
  newSeq[Completion]()

proc staticCompletions*[T](_: typedesc[Option[T]]): seq[Completion] =
  mixin staticCompletions
  when compiles(staticCompletions(T)): staticCompletions(T)
  else: newSeq[Completion]()

proc staticCompletions*[T](_: typedesc[seq[T]]): seq[Completion] =
  mixin staticCompletions
  when compiles(staticCompletions(T)): staticCompletions(T)
  else: newSeq[Completion]()

proc staticCompletionDirectives*[T: enum](_: typedesc[T]): CompletionDirectives =
  {cdNoFileComp}

proc staticCompletionDirectives*(_: typedesc[string]): CompletionDirectives =
  {cdNoFileComp}

proc staticCompletionDirectives*[T: SomeNumber](_: typedesc[T]): CompletionDirectives =
  {cdNoFileComp}

proc staticCompletionDirectives*(_: typedesc[char]): CompletionDirectives =
  {cdNoFileComp}

proc staticCompletionDirectives*(_: typedesc[bool]): CompletionDirectives =
  {cdNoFileComp}

proc staticCompletionDirectives*[T](_: typedesc[Option[T]]): CompletionDirectives =
  mixin staticCompletionDirectives
  when compiles(staticCompletionDirectives(T)): staticCompletionDirectives(T)
  else: CompletionDirectives({})

proc staticCompletionDirectives*[T](_: typedesc[seq[T]]): CompletionDirectives =
  mixin staticCompletionDirectives
  when compiles(staticCompletionDirectives(T)): staticCompletionDirectives(T)
  else: CompletionDirectives({})

proc staticCompletionExts*[T](_: typedesc[T]): seq[string] =
  @[]

proc staticCompletionExts*[T](_: typedesc[Option[T]]): seq[string] =
  mixin staticCompletionExts
  when compiles(staticCompletionExts(T)): staticCompletionExts(T)
  else: newSeq[string]()

proc staticCompletionExts*[T](_: typedesc[seq[T]]): seq[string] =
  mixin staticCompletionExts
  when compiles(staticCompletionExts(T)): staticCompletionExts(T)
  else: newSeq[string]()

template autoCompletions*(T: typedesc): seq[Completion] =
  mixin staticCompletions
  when compiles(staticCompletions(T)): staticCompletions(T)
  else: newSeq[Completion]()

template autoDirectives*(T: typedesc): CompletionDirectives =
  mixin staticCompletionDirectives
  when compiles(staticCompletionDirectives(T)): staticCompletionDirectives(T)
  else: CompletionDirectives({})

template autoFileExts*(T: typedesc): seq[string] =
  mixin staticCompletionExts
  when compiles(staticCompletionExts(T)): staticCompletionExts(T) else: newSeq[string]()

template hasStaticCompletion*(T: typedesc): bool =
  autoCompletions(T).len > 0 or autoDirectives(T) != CompletionDirectives({}) or
    autoFileExts(T).len > 0
