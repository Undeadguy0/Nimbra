## Динамический zsh-completion через `<program> __complete`.
## Скрипт не знает дерева команд: он спрашивает саму программу.
## Dynamic zsh completion through `<program> __complete`.
## The script knows no command tree: it asks the program itself.

import std/strutils

proc zshFnName(rootName: string): string =
  ## `rootName`, где всё, кроме `[A-Za-z0-9_]`, заменено на `_`.
  ## Everything outside `[A-Za-z0-9_]` becomes `_`.
  var name = ""
  for ch in rootName:
    if ch in {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}:
      name.add ch
    else:
      name.add '_'
  "_" & name & "_completion"

proc quoteZsh(s: string): string =
  ## Одинарные кавычки zsh: `'` экранируется как `'\''`.
  ## Zsh single-quoting: `'` is escaped as `'\''`.
  "'" & s.replace("'", "'\\''") & "'"

proc zshScript*(rootName: string): string =
  ## Самодостаточный zsh-скрипт: регистрация и функция `_<name>_completion`.
  ## A self-contained zsh script: registration plus `_<name>_completion`.
  let fn = zshFnName(rootName)
  var simpleName = true
  for ch in rootName:
    if ch in Whitespace or ch == '\'' or ch == '"':
      simpleName = false
      break
  if simpleName:
    result = "#compdef " & rootName & "\n"
  else:
    result = "# zsh completion (name is quoted in compdef below)\n"
  result.add "compdef " & fn & " " & quoteZsh(rootName) & "\n"
  result.add "\n"
  result.add fn & "() {\n"
  result.add "  local -a lines values descs exts\n"
  result.add "  local line value desc directives d cur\n"
  result.add "  local n i extlist pat\n"
  result.add "  local has_nofile=0 has_nospace=0 has_dirs=0 has_files=0\n"
  result.add "  local has_ext=0 has_keeporder=0 has_error=0\n"
  result.add "  local after_eq=0\n"
  result.add "  local prog=\"${words[1]}\"\n"
  result.add "  local -a args\n"
  result.add "  args=(\"${(@)words[2,CURRENT]}\")\n"
  result.add "  lines=(\"${(@f)$(\"$prog\" __complete \"${args[@]}\")}\")\n"
  result.add "  n=${#lines}\n"
  result.add "  if (( n > 0 )); then\n"
  result.add "    directives=\"${lines[n]}\"\n"
  result.add "  else\n"
  result.add "    directives=\":\"\n"
  result.add "  fi\n"
  result.add "  for (( i = 1; i < n; i++ )); do\n"
  result.add "    line=\"${lines[i]}\"\n"
  result.add "    if [[ \"$line\" == *$'\\t'* ]]; then\n"
  result.add "      value=\"${line%%$'\\t'*}\"\n"
  result.add "      desc=\"${line#*$'\\t'}\"\n"
  result.add "    else\n"
  result.add "      value=\"$line\"\n"
  result.add "      desc=\"\"\n"
  result.add "    fi\n"
  result.add "    [[ -z \"$value\" ]] && continue\n"
  result.add "    values+=(\"$value\")\n"
  result.add "    descs+=(\"$desc\")\n"
  result.add "  done\n"
  result.add "  d=\"${directives#:}\"\n"
  result.add "  [[ \",$d,\" == *,nofile,* ]] && has_nofile=1\n"
  result.add "  [[ \",$d,\" == *,nospace,* ]] && has_nospace=1\n"
  result.add "  [[ \",$d,\" == *,dirs,* ]] && has_dirs=1\n"
  result.add "  [[ \",$d,\" == *,files,* ]] && has_files=1\n"
  result.add "  [[ \",$d,\" == *,keeporder,* ]] && has_keeporder=1\n"
  result.add "  [[ \",$d,\" == *,error,* ]] && has_error=1\n"
  result.add "  if [[ \"$d\" == *\"ext=\"* ]]; then\n"
  result.add "    has_ext=1\n"
  result.add "    extlist=\"${d#*ext=}\"\n"
  result.add "    extlist=\"${extlist%%,keeporder*}\"\n"
  result.add "    extlist=\"${extlist%%,error*}\"\n"
  result.add "    exts=(\"${(@s:,:)extlist}\")\n"
  result.add "  fi\n"
  result.add "  # `--flag=` is a complete token: no file fallback behind it.\n"
  result.add "  cur=\"${words[CURRENT]}\"\n"
  result.add "  [[ \"$cur\" == -*=* ]] && after_eq=1\n"
  result.add "  (( has_error )) && return 0\n"
  result.add "  if (( ${#values[@]} )); then\n"
  result.add "    if (( has_keeporder && has_nospace )); then\n"
  result.add "      compadd -V values -S '' -d descs -- \"${values[@]}\"\n"
  result.add "    elif (( has_keeporder )); then\n"
  result.add "      compadd -V values -d descs -- \"${values[@]}\"\n"
  result.add "    elif (( has_nospace )); then\n"
  result.add "      compadd -S '' -d descs -- \"${values[@]}\"\n"
  result.add "    else\n"
  result.add "      compadd -d descs -- \"${values[@]}\"\n"
  result.add "    fi\n"
  result.add "  fi\n"
  result.add "  (( has_nofile || after_eq )) && return 0\n"
  result.add "  if (( has_dirs )); then\n"
  result.add "    _files -/\n"
  result.add "    return 0\n"
  result.add "  fi\n"
  result.add "  if (( has_files )); then\n"
  result.add "    _files\n"
  result.add "    return 0\n"
  result.add "  fi\n"
  result.add "  if (( has_ext )); then\n"
  result.add "    if (( ${#exts[@]} == 1 )); then\n"
  result.add "      _files -g \"*.${exts[1]}\"\n"
  result.add "    elif (( ${#exts[@]} > 1 )); then\n"
  result.add "      setopt localoptions extendedglob\n"
  result.add "      pat=\"*.(${(j:|:)exts})\"\n"
  result.add "      _files -g \"$pat\"\n"
  result.add "    else\n"
  result.add "      _files\n"
  result.add "    fi\n"
  result.add "    return 0\n"
  result.add "  fi\n"
  result.add "  # No explicit file directive: files only for an empty list.\n"
  result.add "  if (( ${#values[@]} == 0 )); then\n"
  result.add "    _files\n"
  result.add "  fi\n"
  result.add "}\n"
