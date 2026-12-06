## Динамический fish-completion через `<program> __complete`.
## Скрипт не содержит дерева команд: он спрашивает программу в момент `<TAB>`.
## Dynamic fish completion through `<program> __complete`.
## The script holds no command tree: it asks the program at `<TAB>` time.

proc fishQuote(s: string): string =
  ## Строка в одинарных кавычках fish; `\` и `'` экранируются.
  ## A fish single-quoted string; `\` and `'` are escaped.
  result = "'"
  for ch in s:
    case ch
    of '\\': result.add "\\\\"
    of '\'': result.add "\\'"
    else: result.add ch
  result.add "'"

proc fishIdent(rootName: string): string =
  ## `__<sanitized>_complete`: всё, кроме `[A-Za-z0-9_]`, становится `_`.
  ## `__<sanitized>_complete`: everything except `[A-Za-z0-9_]` becomes `_`.
  result = "__"
  for ch in rootName:
    if ch in {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}:
      result.add ch
    else:
      result.add '_'
  result.add "_complete"

proc fishScript*(rootName: string): string =
  ## Самодостаточный fish-скрипт для динамического completion.
  ## Последняя строка ответа `__complete` — директивы, остальные —
  ## `value` или `value<TAB>description`.
  ## A self-contained fish script for dynamic completion.
  ## The last `__complete` line carries directives; the rest are
  ## `value` or `value<TAB>description`.
  let fn = fishIdent(rootName)
  result = "function " & fn & "\n"
  result.add "    set -l toks (commandline -opc)\n"
  result.add "    if not set -q toks[1]\n"
  result.add "        return\n"
  result.add "    end\n"
  result.add "    set -l prog $toks[1]\n"
  result.add "    set -l args $toks[2..-1]\n"
  result.add "    set -l cur (commandline -ct)\n"
  result.add "    set -l cur_arg $cur\n"
  result.add "    set -l _cur (string unescape -- \"$cur\" 2>/dev/null)\n"
  result.add "    if test $status -eq 0\n"
  result.add "        set cur_arg \"$_cur\"\n"
  result.add "    end\n"
  result.add "    set -l out (\"$prog\" __complete $args \"$cur_arg\" 2>/dev/null)\n"
  result.add "    if not set -q out[1]\n"
  result.add "        return\n"
  result.add "    end\n"
  result.add "    set -l directives $out[-1]\n"
  result.add "    set -e out[-1]\n"
  result.add "    set -l body (string sub -s 2 -- $directives)\n"
  result.add "    set -l parts (string split ',' -- $body)\n"
  result.add "    if contains -- error $parts\n"
  result.add "        return\n"
  result.add "    end\n"
  result.add "    set -l exts\n"
  result.add "    if string match -q -- '*ext=*' $body\n"
  result.add "        set exts (string replace -r -- '^.*ext=' '' $body | "
  result.add "string replace -r -- ',(nofile|nospace|dirs|files|keeporder|error)(,|$).*$' '' | "
  result.add "string split ',')\n"
  result.add "    end\n"
  result.add "    if set -q out[1]\n"
  result.add "        printf '%s\\n' $out\n"
  result.add "    end\n"
  result.add "    if contains -- nofile $parts\n"
  result.add "        return\n"
  result.add "    end\n"
  result.add "    if contains -- dirs $parts\n"
  result.add "        __fish_complete_directories \"$cur\"\n"
  result.add "        return\n"
  result.add "    end\n"
  result.add "    if contains -- files $parts\n"
  result.add "        __fish_complete_path \"$cur\"\n"
  result.add "        return\n"
  result.add "    end\n"
  result.add "    if set -q exts[1]\n"
  result.add "        for entry in (__fish_complete_path \"$cur\")\n"
  result.add "            set -l val (string split \\t -- $entry)[1]\n"
  result.add "            set -l keep 0\n"
  result.add "            for ext in $exts\n"
  result.add "                if string match -q -- \"*.$ext\" $val\n"
  result.add "                    set keep 1\n"
  result.add "                end\n"
  result.add "            end\n"
  result.add "            if test $keep -eq 1\n"
  result.add "                printf '%s\\n' $entry\n"
  result.add "            end\n"
  result.add "        end\n"
  result.add "        return\n"
  result.add "    end\n"
  result.add "    if not set -q out[1]\n"
  result.add "        __fish_complete_path \"$cur\"\n"
  result.add "    end\n"
  result.add "end\n"
  result.add "complete -c " & fishQuote(rootName) & " -f -k -a '(" & fn & ")'\n"
