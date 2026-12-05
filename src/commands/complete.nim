## Генерация статических completion-скриптов. Файл подключается из command.nim.
## Static completion scripts. This file is included from command.nim.

type
  Shell* = enum
    shBash, shZsh, shFish, shPwsh, shNushell
  CompWord = object
    text: string
    help: string

proc oneLine(s: string): string =
  for ch in s:
    if ch in {'\n', '\r'}:
      result.add ' '
    else:
      result.add ch

proc quoteBash(s: string): string =
  "'" & s.replace("'", "'\\''") & "'"

proc quotePs(s: string): string =
  "'" & s.replace("'", "''") & "'"

proc quoteNu(s: string): string =
  "\"" & s.replace("\\", "\\\\").replace("\"", "\\\"") & "\""

proc fnIdent(name: string): string =
  result = "_"
  for ch in name:
    if ch in {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}:
      result.add ch
    else:
      result.add '_'
  result.add "_completion"

proc hasLong(flags: seq[Flag], name: string): bool =
  for f in flags:
    if f.name == name or name in f.aliases:
      return true

proc hasShort(flags: seq[Flag], ch: char): bool =
  for f in flags:
    if f.short.isSome and f.short.get == ch:
      return true

proc addWord(words: var seq[CompWord], seen: var seq[string], text, help: string) =
  if text.len == 0 or text in seen:
    return
  seen.add text
  words.add CompWord(text: text, help: oneLine(help))

proc gather(root: Command): seq[CompWord] =
  var
    words: seq[CompWord]
    seen: seq[string]
  proc walk(c: Command) =
    if c != root:
      if c.hidden or c.deprecated.len > 0:
        return
      addWord(words, seen, c.name, c.help)
      for a in c.aliases:
        addWord(words, seen, a, c.help)
    let flags = c.flags.all
    for f in flags:
      if f.hidden or f.deprecated.len > 0:
        continue
      let token = "--" & f.name
      addWord(words, seen, token, f.help)
      if f.takesValue:
        addWord(words, seen, token & "=", f.help)
      for a in f.aliases:
        let alias = "--" & a
        addWord(words, seen, alias, f.help)
        if f.takesValue:
          addWord(words, seen, alias & "=", f.help)
      if f.short.isSome:
        addWord(words, seen, "-" & $f.short.get, f.help)
    if not hasLong(flags, "help"):
      addWord(words, seen, "--help", "show this help")
    if not hasShort(flags, 'h'):
      addWord(words, seen, "-h", "show this help")
    if c == root and root.version.len > 0:
      if not hasLong(flags, "version"):
        addWord(words, seen, "--version", "print version")
      if not hasShort(flags, 'V'):
        addWord(words, seen, "-V", "print version")
    for child in c.subcommands:
      walk(child)
  walk(root)
  words

proc bashScript(root: Command, words: seq[CompWord]): string =
  let fn = fnIdent(root.name)
  result = fn & "() {\n  local cur\n  cur=\"${COMP_WORDS[COMP_CWORD]}\"\n  local -a words\n  words=("
  for w in words:
    result.add quoteBash(w.text) & " "
  result.add ")\n  COMPREPLY=( $(compgen -W \"${words[*]}\" -- \"$cur\") )\n}\n"
  result.add "complete -F " & fn & " -- " & quoteBash(root.name) & "\n"

proc zshScript(root: Command, words: seq[CompWord]): string =
  let fn = fnIdent(root.name)
  result = "#compdef " & root.name & "\n"
  result.add fn & "() {\n  local -a words\n  words=("
  for w in words:
    result.add quoteBash(w.text) & " "
  result.add ")\n  compadd -- \"${words[@]}\"\n}\n"
  result.add "compdef " & fn & " " & quoteBash(root.name) & "\n"

proc fishScript(root: Command, words: seq[CompWord]): string =
  let cmd = quoteBash(root.name)
  for w in words:
    var line = "complete -c " & cmd & " -a " & quoteBash(w.text)
    if w.help.len > 0:
      line.add " -d " & quoteBash(w.help)
    result.add line & "\n"

proc pwshScript(root: Command, words: seq[CompWord]): string =
  result = "Register-ArgumentCompleter -Native -CommandName " & quotePs(root.name) &
    " -ScriptBlock {\n    param($wordToComplete, $commandAst, $cursorPosition)\n    $words = @("
  for i, w in words:
    if i > 0:
      result.add ", "
    result.add quotePs(w.text)
  result.add ")\n    foreach ($w in $words) {\n        if ($w.StartsWith($wordToComplete)) {\n            [System.Management.Automation.CompletionResult]::new($w, $w, 'ParameterValue', $w)\n        }\n    }\n}\n"

proc nuType(hint: string): string =
  ## Базовый тип extern. Списки и составные hint остаются `string`.
  ## Basic extern type. Lists and composite hints stay `string`.
  case hint
  of "int", "uint": "int"
  of "float": "float"
  of "bool": "bool"
  else: "string"

proc nuFlag(f: Flag): string =
  result = "--" & f.name
  if f.short.isSome:
    result.add "(-" & $f.short.get & ")"
  if f.takesValue:
    result.add ": " & nuType(f.hint)

proc nuAuto(longName: string, shortCh: char, longFree, shortFree: bool): string =
  if longFree and shortFree:
    "--" & longName & "(-" & $shortCh & ")"
  elif longFree:
    "--" & longName
  elif shortFree:
    "-" & $shortCh
  else:
    ""

proc nushellScript(root: Command): string =
  ## Отдельный extern на каждый путь. Флаги только этой команды.
  ## One extern per command path. Only that command's flags.
  var script = ""
  proc emit(c: Command, names: seq[string]) =
    script.add "export extern " & quoteNu(names.join(" ")) & " [\n"
    for f in c.flags.all:
      if f.hidden or f.deprecated.len > 0:
        continue
      script.add "  " & nuFlag(f) & "\n"
      for a in f.aliases:
        var line = "--" & a
        if f.takesValue:
          line.add ": " & nuType(f.hint)
        script.add "  " & line & "\n"
    let flags = c.flags.all
    let helpLine = nuAuto("help", 'h', not hasLong(flags, "help"), not hasShort(flags, 'h'))
    if helpLine.len > 0:
      script.add "  " & helpLine & "\n"
    if c == root and root.version.len > 0:
      let versionLine = nuAuto("version", 'V', not hasLong(flags, "version"), not hasShort(flags, 'V'))
      if versionLine.len > 0:
        script.add "  " & versionLine & "\n"
    script.add "]\n"
  proc walk(c: Command, prefix: seq[string]) =
    if c != root and (c.hidden or c.deprecated.len > 0):
      return
    let names = prefix & c.name
    emit(c, names)
    for a in c.aliases:
      emit(c, prefix & a)
    for child in c.subcommands:
      walk(child, names)
  walk(root, @[])
  script

proc guardRoot(root: Command) =
  if root.name.len == 0:
    raiseCli("completion requires a root name")

proc completionScript*(root: Command, shell: Shell): string =
  ## Статический скрипт дополнения: команды, алиасы и флаги.
  ## Значения, которые нельзя вывести из дерева, не включаются.
  ## A static completion script: commands, aliases, and flags.
  ## Values that cannot be derived from the tree are left out.
  guardRoot(root)
  let words = gather(root)
  case shell
  of shBash: bashScript(root, words)
  of shZsh: zshScript(root, words)
  of shFish: fishScript(root, words)
  of shPwsh: pwshScript(root, words)
  of shNushell: nushellScript(root)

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
