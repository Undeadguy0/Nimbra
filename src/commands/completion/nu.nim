## Генератор Nushell 0.116+ completion: один динамический completer
## (`__complete`) плюс `export extern`-сигнатуры для путей команд.
## Nushell 0.116+ completion generator: one dynamic completer (`__complete`)
## plus `export extern` signatures for command paths.

import std/strutils

type
  NuFlag* = object
    long*: string
    short*: char          # '\0', если короткого нет / '\0' when absent
    aliases*: seq[string]
    takesValue*: bool

  NuExtern* = object
    path*: seq[string]    # без корня; @[] для корня / without root; @[] for root
    flags*: seq[NuFlag]

proc sanitizeName(name: string): string =
  ## Всё, кроме `[A-Za-z0-9_]`, заменяется на `_`.
  ## Everything outside `[A-Za-z0-9_]` becomes `_`.
  for ch in name:
    if ch in {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}:
      result.add ch
    else:
      result.add '_'

proc quoteNu(s: string): string =
  ## Экранирование для Nu-строки в двойных кавычках.
  ## Escaping for a Nu double-quoted string.
  result.add '"'
  for ch in s:
    case ch
    of '\\': result.add "\\\\"
    of '"': result.add "\\\""
    of '\n': result.add "\\n"
    of '\r': result.add "\\r"
    of '\t': result.add "\\t"
    of '\0': discard
    else: result.add ch
  result.add '"'

const nuCompleter = r"""def @COMPLETER@ [place: record] {
  let first = ($place.command | first)
  let rest = ($place.command | skip 1)
  let prog = @ROOT@
  let words = if $first == $prog {
    $rest
  } else if ($first | str starts-with ($prog + " ")) {
    let sub = ($first | str substring (($prog | str length) + 1)..)
    if ($sub | is-empty) { $rest } else { ($sub | split words) ++ $rest }
  } else {
    $rest
  }
  let out = (^$prog __complete ...$words | lines)
  if ($out | is-empty) { return [] }
  let directives = ($out | last)
  let items = ($out | drop 1)
  if not ($directives | str starts-with ":") {
    $items | each {|l| { value: $l } }
  } else {
    let raw = ($directives | str substring 1..)
    let parts = (if ($raw | is-empty) { [] } else { $raw | split row "," })
    let has_error = ($parts | any {|p| $p == "error" })
    let has_nofile = ($parts | any {|p| $p == "nofile" })
    let has_dirs = ($parts | any {|p| $p == "dirs" })
    let has_files = ($parts | any {|p| $p == "files" })
    mut exts = []
    mut in_ext = false
    for p in $parts {
      if ($p | str starts-with "ext=") {
        $in_ext = true
        let e = ($p | str substring 4..)
        if ($e | is-not-empty) { $exts = ($exts | append $e) }
      } else if ($p in ["nofile", "nospace", "dirs", "files", "keeporder", "error"]) {
        $in_ext = false
      } else if $in_ext and ($p | is-not-empty) {
        $exts = ($exts | append $p)
      }
    }
    if $has_error { return [] }
    let values = ($items | each {|l|
      let p = ($l | split row "\t")
      if ($p | length) > 1 {
        { value: $p.0, description: $p.1 }
      } else {
        { value: $p.0 }
      }
    })
    let cur = ($words | last | default "")
    let file_values = {|want_dirs: bool, extensions: list<string>|
      if ($cur | str starts-with "-") or ($cur | str contains "=") {
        []
      } else {
        let trailing = ($cur | str ends-with "/")
        let parent = (if $trailing {
          if ($cur | str length) > 1 { $cur | str substring 0..(-2) } else { $cur }
        } else if ($cur | str contains "/") {
          $cur | path dirname
        } else {
          ""
        })
        let base = (if $trailing { "" } else { $cur | path basename })
        let entries = (try {
          if ($parent | is-empty) { ls } else { ls $parent }
        } catch { [] })
        $entries | where {|e|
          let name = ($e.name | path basename)
          let matches = ($base | is-empty) or ($name | str starts-with $base)
          let is_dir = ($e.type == "dir")
          let ext_ok = (($extensions | length) == 0) or ($extensions | any {|ext| $name | str ends-with ("." + $ext) })
          $matches and (if $want_dirs { $is_dir } else { $is_dir or $ext_ok })
        } | each {|e|
          let name = ($e.name | path basename)
          let value = (if ($parent | is-empty) { $name } else { $parent | path join $name })
          if ($e.type == "dir") { { value: ($value + "/") } } else { { value: $value } }
        }
      }
    }
    if $has_dirs {
      $values | append (do $file_values true [])
    } else if $has_files {
      $values | append (do $file_values false [])
    } else if (($exts | length) > 0) {
      $values | append (do $file_values false $exts)
    } else if (not $has_nofile) and (($values | length) == 0) {
      $values | append (do $file_values false [])
    } else {
      $values
    }
  }
}
"""

proc flagSignature(f: NuFlag, completer: string): string =
  result = "--" & f.long
  if f.short != '\0':
    result.add "(-" & $f.short & ")"
  if f.takesValue:
    result.add ": string@\"" & completer & "\""

proc aliasSignature(alias: string, takesValue: bool, completer: string): string =
  result = "--" & alias
  if takesValue:
    result.add ": string@\"" & completer & "\""

proc externName(rootName: string, path: seq[string]): string =
  result = rootName
  for part in path:
    if result.len > 0:
      result.add " "
    result.add part

proc nuScript*(rootName: string, externs: seq[NuExtern]): string =
  ## Сгенерировать Nushell-скрипт: completer `nu-complete-<sanitized>` и
  ## `export extern` для каждого пути. Корень и пути экранируются как Nu-строки.
  ## Generate a Nushell script: the `nu-complete-<sanitized>` completer and one
  ## `export extern` per path. Root and paths are escaped as Nu strings.
  let completer = "nu-complete-" & sanitizeName(rootName)
  result = nuCompleter.replace("@COMPLETER@", completer).replace("@ROOT@", quoteNu(rootName))
  for i, e in externs:
    if i > 0:
      result.add "\n"
    result.add "export extern " & quoteNu(externName(rootName, e.path)) & " [\n"
    result.add "  ...args: string@\"" & completer & "\"\n"
    for f in e.flags:
      if f.long.len == 0:
        continue
      result.add "  " & flagSignature(f, completer) & "\n"
      for a in f.aliases:
        if a.len == 0 or a == f.long:
          continue
        result.add "  " & aliasSignature(a, f.takesValue, completer) & "\n"
    result.add "]\n"
