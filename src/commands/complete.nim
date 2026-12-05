## Генерация completion-скриптов. Отдельный модуль: `command` его не импортирует.
## bash, zsh, fish и pwsh идут по пути команды. Nushell — отдельный extern.
## `import nimbra/commands/command` этот модуль не подключает.
## Completion scripts. A standalone module: `command` does not import it.
## bash, zsh, fish, and pwsh follow the command path. Nushell emits one extern.
## `import nimbra/commands/command` does not include this module.

import std/options
import std/strutils
import ../exceptions
import ./command
import ./flag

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

type
  CompNode = object
    path: seq[string]
    words: seq[CompWord]
    valueFlags: seq[string]
  CompStep = object
    dest: seq[string]
    texts: seq[string]
  CompModel = object
    nodes: seq[CompNode]
    steps: seq[CompStep]

proc compPathKey(path: seq[string]): string =
  if path.len == 0: ""
  else: "/" & path.join("/")

proc shownInCompletion(c: Command): bool =
  not c.hidden and c.deprecated.len == 0

proc compTexts(words: seq[CompWord]): seq[string] =
  for w in words:
    result.add w.text

proc fillCompNode(c, root: Command, path: seq[string]): CompNode =
  ## Слова этой команды: её флаги, авто help/version и имена детей.
  ## Words at this command: its flags, automatic help/version, and child names.
  result.path = path
  var seen: seq[string]
  let flags = c.flagSet.all
  for f in flags:
    if f.hidden or f.deprecated.len > 0:
      continue
    let token = "--" & f.name
    addWord(result.words, seen, token, f.help)
    if f.takesValue:
      addWord(result.words, seen, token & "=", f.help)
      result.valueFlags.add token
    for a in f.aliases:
      let alias = "--" & a
      addWord(result.words, seen, alias, f.help)
      if f.takesValue:
        addWord(result.words, seen, alias & "=", f.help)
        result.valueFlags.add alias
    if f.short.isSome:
      let shortTok = "-" & $f.short.get
      addWord(result.words, seen, shortTok, f.help)
      if f.takesValue:
        result.valueFlags.add shortTok
  if not hasLong(flags, "help"):
    addWord(result.words, seen, "--help", "show this help")
  if not hasShort(flags, 'h'):
    addWord(result.words, seen, "-h", "show this help")
  if c == root and root.version.len > 0:
    if not hasLong(flags, "version"):
      addWord(result.words, seen, "--version", "print version")
    if not hasShort(flags, 'V'):
      addWord(result.words, seen, "-V", "print version")
  for child in c.subcommands:
    if not shownInCompletion(child):
      continue
    addWord(result.words, seen, child.name, child.help)
    for a in child.aliases:
      addWord(result.words, seen, a, child.help)

proc compModel(root: Command): CompModel =
  var model: CompModel
  proc walk(c: Command, path: seq[string]) =
    if c != root and not shownInCompletion(c):
      return
    model.nodes.add fillCompNode(c, root, path)
    for child in c.subcommands:
      if not shownInCompletion(child):
        continue
      var texts = @[child.name]
      for a in child.aliases:
        texts.add a
      model.steps.add CompStep(dest: path & child.name, texts: texts)
      walk(child, path & child.name)
  walk(root, @[])
  model

proc shList(items: seq[string]): string =
  result = "("
  for i, w in items:
    if i > 0:
      result.add " "
    result.add quoteBash(w)
  result.add ")"

proc psList(items: seq[string]): string =
  result = "@("
  for i, w in items:
    if i > 0:
      result.add ", "
    result.add quotePs(w)
  result.add ")"

proc fishWords(items: seq[string]): string =
  for i, w in items:
    if i > 0:
      result.add " "
    result.add quoteBash(w)

proc fishIdent(name: string): string =
  result = "__"
  for ch in name:
    if ch in {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}:
      result.add ch
    else:
      result.add '_'
  result.add "_complete"

proc bashValueCase(nodes: seq[CompNode]): string =
  result = "    case \"$path\" in\n"
  for n in nodes:
    result.add "      " & quoteBash(compPathKey(n.path)) & ") vf=" &
      shList(n.valueFlags) & " ;;\n"
  result.add "    esac\n"

proc bashWordCase(nodes: seq[CompNode]): string =
  result = "    case \"$path\" in\n"
  for n in nodes:
    result.add "      " & quoteBash(compPathKey(n.path)) & ") words=" &
      shList(compTexts(n.words)) & " ;;\n"
  result.add "    esac\n"

proc bashStepCase(steps: seq[CompStep]): string =
  result = "    case \"$path/$w\" in\n"
  for step in steps:
    let dest = compPathKey(step.dest)
    let parent = compPathKey(step.dest[0 ..< ^1])
    var patterns: seq[string]
    for text in step.texts:
      patterns.add quoteBash(parent & "/" & text)
    result.add "      " & patterns.join("|") & ") path=" & quoteBash(dest) & " ;;\n"
  result.add "    esac\n"

proc bashScript(root: Command, model: CompModel): string =
  let fn = fnIdent(root.name)
  result = fn & "() {\n"
  result.add "  local cur=\"${COMP_WORDS[COMP_CWORD]}\"\n"
  result.add "  local path=\"\" w skip=0 ended=0\n"
  result.add "  local -a vf\n"
  result.add "  local i\n"
  result.add "  for ((i = 1; i < COMP_CWORD; i++)); do\n"
  result.add "    w=\"${COMP_WORDS[i]}\"\n"
  result.add "    if (( skip )); then skip=0; continue; fi\n"
  result.add "    if [[ \"$w\" == \"--\" ]]; then ended=1; break; fi\n"
  result.add bashValueCase(model.nodes)
  result.add "    if [[ \"$w\" != *=* && \" ${vf[*]} \" == *\" $w \"* ]]; then\n"
  result.add "      skip=1\n"
  result.add "      continue\n"
  result.add "    fi\n"
  result.add "    [[ \"$w\" == -* ]] && continue\n"
  result.add bashStepCase(model.steps)
  result.add "  done\n"
  result.add "  local -a words\n"
  result.add "  if (( ended == 0 )); then\n"
  result.add bashWordCase(model.nodes)
  result.add "  fi\n"
  result.add "  COMPREPLY=( $(compgen -W \"${words[*]}\" -- \"$cur\") )\n"
  result.add "}\n"
  result.add "complete -F " & fn & " -- " & quoteBash(root.name) & "\n"

proc zshValueCase(nodes: seq[CompNode]): string =
  result = "    case \"$path\" in\n"
  for n in nodes:
    result.add "      " & quoteBash(compPathKey(n.path)) & ") vf=" &
      shList(n.valueFlags) & " ;;\n"
  result.add "    esac\n"

proc zshWordCase(nodes: seq[CompNode]): string =
  result = "    case \"$path\" in\n"
  for n in nodes:
    result.add "      " & quoteBash(compPathKey(n.path)) & ") cands=" &
      shList(compTexts(n.words)) & " ;;\n"
  result.add "    esac\n"

proc zshScript(root: Command, model: CompModel): string =
  let fn = fnIdent(root.name)
  result = "#compdef " & root.name & "\n"
  result.add fn & "() {\n"
  result.add "  local -a cands\n"
  result.add "  local path=\"\" w skip=0 ended=0\n"
  result.add "  local -a vf\n"
  result.add "  local -a typed\n"
  result.add "  if (( CURRENT > 1 )); then\n"
  result.add "    typed=(\"${words[@]:1:$((CURRENT - 2))}\")\n"
  result.add "  fi\n"
  result.add "  for w in \"${typed[@]}\"; do\n"
  result.add "    if (( skip )); then skip=0; continue; fi\n"
  result.add "    if [[ \"$w\" == \"--\" ]]; then ended=1; break; fi\n"
  result.add zshValueCase(model.nodes)
  result.add "    if [[ \"$w\" != *=* && \" ${vf[*]} \" == *\" $w \"* ]]; then\n"
  result.add "      skip=1\n"
  result.add "      continue\n"
  result.add "    fi\n"
  result.add "    [[ \"$w\" == -* ]] && continue\n"
  result.add bashStepCase(model.steps)
  result.add "  done\n"
  result.add "  if (( ended == 0 )); then\n"
  result.add zshWordCase(model.nodes)
  result.add "  fi\n"
  result.add "  if (( ${#cands[@]} )); then\n"
  result.add "    compadd -- \"${cands[@]}\"\n"
  result.add "  fi\n"
  result.add "}\n"
  result.add "compdef " & fn & " " & quoteBash(root.name) & "\n"

proc fishValueSwitch(nodes: seq[CompNode]): string =
  result = "    switch \"$path\"\n"
  for n in nodes:
    let words = fishWords(n.valueFlags)
    result.add "      case " & quoteBash(compPathKey(n.path)) & "\n"
    if words.len > 0:
      result.add "        set vf " & words & "\n"
  result.add "    end\n"

proc fishWordSwitch(nodes: seq[CompNode]): string =
  result = "    switch \"$path\"\n"
  for n in nodes:
    let words = fishWords(compTexts(n.words))
    if words.len == 0:
      continue
    result.add "      case " & quoteBash(compPathKey(n.path)) & "\n"
    result.add "        printf '%s\\n' " & words & "\n"
  result.add "    end\n"

proc fishStepSwitch(steps: seq[CompStep]): string =
  result = "    switch \"$path/$w\"\n"
  for step in steps:
    let dest = compPathKey(step.dest)
    let parent = compPathKey(step.dest[0 ..< ^1])
    result.add "      case"
    for text in step.texts:
      result.add " " & quoteBash(parent & "/" & text)
    result.add "\n        set path " & quoteBash(dest) & "\n"
  result.add "    end\n"

proc fishScript(root: Command, model: CompModel): string =
  let fn = fishIdent(root.name)
  result = "function " & fn & "\n"
  result.add "  set -l toks (commandline -opc)\n"
  result.add "  if test (count $toks) -gt 0\n"
  result.add "    set -e toks[1]\n"
  result.add "  end\n"
  result.add "  set -l path \"\"\n"
  result.add "  set -l skip 0\n"
  result.add "  set -l ended 0\n"
  result.add "  for w in $toks\n"
  result.add "    if test $skip -eq 1\n"
  result.add "      set skip 0\n"
  result.add "      continue\n"
  result.add "    end\n"
  result.add "    if test \"$w\" = \"--\"\n"
  result.add "      set ended 1\n"
  result.add "      break\n"
  result.add "    end\n"
  result.add "    set -l vf\n"
  result.add fishValueSwitch(model.nodes)
  result.add "    if contains -- $w $vf\n"
  result.add "      if not string match -q '*=*' -- $w\n"
  result.add "        set skip 1\n"
  result.add "        continue\n"
  result.add "      end\n"
  result.add "    end\n"
  result.add "    if string match -q -- '-*' $w\n"
  result.add "      continue\n"
  result.add "    end\n"
  result.add fishStepSwitch(model.steps)
  result.add "  end\n"
  result.add "  if test $ended -eq 0\n"
  result.add fishWordSwitch(model.nodes)
  result.add "  end\n"
  result.add "end\n"
  result.add "complete -c " & quoteBash(root.name) & " -f -a '(" & fn & ")'\n"

proc pwshValueSwitch(nodes: seq[CompNode]): string =
  result = "        switch -CaseSensitive ($path) {\n"
  for n in nodes:
    if n.valueFlags.len == 0:
      continue
    result.add "            " & quotePs(compPathKey(n.path)) &
      " { $vf = " & psList(n.valueFlags) & " }\n"
  result.add "        }\n"

proc pwshWordSwitch(nodes: seq[CompNode]): string =
  result = "        switch -CaseSensitive ($path) {\n"
  for n in nodes:
    result.add "            " & quotePs(compPathKey(n.path)) &
      " { $cands = " & psList(compTexts(n.words)) & " }\n"
  result.add "        }\n"

proc pwshStepSwitch(steps: seq[CompStep]): string =
  result = "        switch -CaseSensitive ($path + '/' + $w) {\n"
  for step in steps:
    let dest = compPathKey(step.dest)
    let parent = compPathKey(step.dest[0 ..< ^1])
    for text in step.texts:
      result.add "            " & quotePs(parent & "/" & text) &
        " { $path = " & quotePs(dest) & " }\n"
  result.add "        }\n"

proc pwshScript(root: Command, model: CompModel): string =
  result = "Register-ArgumentCompleter -Native -CommandName " & quotePs(root.name) &
    " -ScriptBlock {\n"
  result.add "    param($wordToComplete, $commandAst, $cursorPosition)\n"
  result.add "    $els = @($commandAst.CommandElements)\n"
  result.add "    $tokens = @()\n"
  result.add "    for ($i = 1; $i -lt $els.Count; $i++) {\n"
  result.add "        $t = $els[$i].Extent.Text\n"
  result.add "        if ($t -eq $wordToComplete -and $i -eq $els.Count - 1) { continue }\n"
  result.add "        $tokens += $t\n"
  result.add "    }\n"
  result.add "    $path = ''\n"
  result.add "    $skip = $false\n"
  result.add "    $ended = $false\n"
  result.add "    foreach ($w in $tokens) {\n"
  result.add "        if ($skip) { $skip = $false; continue }\n"
  result.add "        if ($w -eq '--') { $ended = $true; break }\n"
  result.add "        $vf = @()\n"
  result.add pwshValueSwitch(model.nodes)
  result.add "        if ($w -notlike '*=*' -and $vf -contains $w) {\n"
  result.add "            $skip = $true\n"
  result.add "            continue\n"
  result.add "        }\n"
  result.add "        if ($w -like '-*') { continue }\n"
  result.add pwshStepSwitch(model.steps)
  result.add "    }\n"
  result.add "    $cands = @()\n"
  result.add "    if (-not $ended) {\n"
  result.add pwshWordSwitch(model.nodes)
  result.add "    }\n"
  result.add "    foreach ($c in $cands) {\n"
  result.add "        if ($c.StartsWith($wordToComplete)) {\n"
  result.add "            [System.Management.Automation.CompletionResult]::new($c, $c, 'ParameterValue', $c)\n"
  result.add "        }\n"
  result.add "    }\n"
  result.add "}\n"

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
    for f in c.flagSet.all:
      if f.hidden or f.deprecated.len > 0:
        continue
      script.add "  " & nuFlag(f) & "\n"
      for a in f.aliases:
        var line = "--" & a
        if f.takesValue:
          line.add ": " & nuType(f.hint)
        script.add "  " & line & "\n"
    let flags = c.flagSet.all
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
  ## Скрипт дополнения текущей команды: её флаги, алиасы и подкоманды.
  ## После `--` флаги не предлагаются. Значения извне дерева не включаются.
  ## A completion script for the current command: its flags, aliases, and subcommands.
  ## After `--`, no flags are offered. Values outside the tree are left out.
  guardRoot(root)
  let model = compModel(root)
  case shell
  of shBash: bashScript(root, model)
  of shZsh: zshScript(root, model)
  of shFish: fishScript(root, model)
  of shPwsh: pwshScript(root, model)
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
