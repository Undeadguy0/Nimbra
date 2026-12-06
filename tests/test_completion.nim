## Статические completion-скрипты.
## Static completion scripts.

import std/options
import std/os
import std/osproc
import std/strutils
import std/unittest
import nimbra

proc sample(): Command =
  var
    config = ""
    port = 0
    verbose = false
  result = newCommand("app")
  result.version = "1.2.3"
  result.addFlag("config", config, persistent = true, help = "config file")
  result.addFlag("verbose", verbose, short = some('v'), aliases = @["talk"])
  let serve = newCommand("serve", help = "start the server", aliases = @["s"])
  serve.addFlag("port", port, short = some('p'), help = "port to listen on")
  result.add serve

proc countToken(script, token: string): int =
  var i = 0
  while true:
    let j = script.find(token, i)
    if j < 0:
      break
    let after = j + token.len
    if after >= script.len or script[after] notin {'=', 'A' .. 'Z', 'a' .. 'z', '0' .. '9', '_'}:
      inc result
    i = j + token.len

proc quotePs(s: string): string =
  "'" & s.replace("'", "''") & "'"

proc stripAnsi(s: string): string =
  ## `nu help` paints names when CLICOLOR_FORCE is set.
  var i = 0
  while i < s.len:
    if s[i] == '\e' and i + 1 < s.len and s[i + 1] == '[':
      i += 2
      while i < s.len and s[i] notin {'A' .. 'Z', 'a' .. 'z'}:
        inc i
      if i < s.len:
        inc i
    else:
      result.add s[i]
      inc i

proc outputLines(output: string): seq[string] =
  if output.strip.len == 0:
    return
  for line in output.strip.splitLines:
    if line.len > 0:
      result.add line

proc bashReply(script, words: string, cword: int): seq[string] =
  let probe = script & "\nCOMP_WORDS=(" & words & ")\nCOMP_CWORD=" & $cword &
    "\n_app_completion\nprintf '%s\\n' \"${COMPREPLY[@]}\"\n"
  let (output, code) = execCmdEx("bash --noprofile --norc -c " & quoteShell(probe))
  check code == 0
  outputLines(output)

proc zshReply(script, words: string, current: int): seq[string] =
  let probe =
    "compdef() { : }\n" &
    "compadd() { if [[ \"$1\" == '--' ]]; then shift; fi; if (( $# )); then printf '%s\\n' \"$@\"; fi }\n" &
    script & "\nwords=(" & words & ")\nCURRENT=" & $current & "\n_app_completion\n"
  let (output, code) = execCmdEx("zsh -f -c " & quoteShell(probe))
  check code == 0
  outputLines(output)

proc fishReply(script, cmdline: string): seq[string] =
  let probe = script & "\ncomplete -C " & quoteShell(cmdline) & "\n"
  let (output, code) = execCmdEx("fish --no-config -c " & quoteShell(probe))
  check code == 0
  outputLines(output)

proc syntaxOk(shell, file: string): bool =
  case shell
  of "bash": execCmd("bash -n " & quoteShell(file)) == 0
  of "zsh": execCmd("zsh -n " & quoteShell(file)) == 0
  of "fish": execCmd("fish -n " & quoteShell(file)) == 0
  of "pwsh":
    let probe = " $e=$null; [void][System.Management.Automation.Language.Parser]::ParseFile(" &
      quotePs(file) & ", [ref]$null, [ref]$e); if ($null -ne $e -and $e.Count -gt 0) { exit 1 }"
    execCmd("pwsh -NoProfile -Command " & quoteShell(probe)) == 0
  of "nu": execCmd("nu -c " & quoteShell("source " & file)) == 0
  else: false

proc shellUsable(name: string): bool =
  ## `findExe` can return a launcher that does not work: Windows ships a WSL
  ## stub for bash, and WSL may have no distribution installed.
  if findExe(name).len == 0:
    return false
  let probe =
    case name
    of "bash": "bash --noprofile --norc -c " & quoteShell("exit 0")
    of "zsh": "zsh -f -c " & quoteShell("exit 0")
    of "fish": "fish --no-config -c " & quoteShell("exit 0")
    of "pwsh": "pwsh -NoProfile -Command " & quoteShell("exit 0")
    of "nu": "nu -c " & quoteShell("exit 0")
    else: return false
  let (_, code) = execCmdEx(probe)
  code == 0

suite "completion":
  test "bash lists the root, commands, aliases and flags":
    let script = sample().completionScript(shBash)
    check "_app_completion" in script
    check "complete -F" in script
    for word in ["app", "serve", "s", "--config", "--verbose", "--talk", "-v", "--port", "-p", "--help", "-h", "--version", "-V"]:
      check word in script
    check "--port=" in script
    check "--config=" in script
    check countToken(script, "--help") == 2
    check countToken(script, "--version") == 1

  test "every shell mentions the same commands":
    let root = sample()
    check "#compdef" in root.completionScript(shZsh)
    check "serve" in root.completionScript(shZsh)
    check "complete -c" in root.completionScript(shFish)
    check "Register-ArgumentCompleter" in root.completionScript(shPwsh)
    check "extern" in root.completionScript(shNushell)
    for shell in [shBash, shZsh, shFish, shPwsh]:
      let script = root.completionScript(shell)
      check "--port=" in script
      check "--help" in script
      check "--version" in script
    let nu = root.completionScript(shNushell)
    check "--port=" notin nu
    check "--port(-p): int" in nu
    check "--verbose(-v)" in nu
    check "export extern \"app serve\"" in nu

  test "a user help flag is not duplicated":
    var help = false
    let cmd = newCommand("app")
    cmd.addFlag("help", help, help = "custom help")
    let script = cmd.completionScript(shBash)
    check countToken(script, "--help") == 1
    check "--version" notin cmd.completionScript("bash")

  test "string shell names and errors":
    let cmd = newCommand("app")
    check cmd.completionScript("bash") == cmd.completionScript(shBash)
    check cmd.completionScript("BASH") == cmd.completionScript(shBash)
    check cmd.completionScript("nu") == cmd.completionScript(shNushell)
    expect CliSettingError:
      discard cmd.completionScript("tcsh")
    expect CliSettingError:
      discard completionScript(newCommand(""), shBash)
    expect CliSettingError:
      discard completionScript(newCommand(""), "zsh")

  test "names with spaces and quotes stay valid":
    var name = false
    let root = newCommand("a b")
    let child = newCommand("we\"ird", help = "say \"hi\"")
    child.addFlag("label", name, help = "o'brien")
    root.add child
    for shell in [shBash, shZsh, shFish, shPwsh, shNushell]:
      let script = root.completionScript(shell)
      check "we\"ird" in script or "we\\\"ird" in script
      check script.len > 0
    let bash = root.completionScript(shBash)
    let file = getTempDir() / "nimbra-completion-quote.bash"
    writeFile(file, bash)
    if shellUsable("bash"):
      check execCmd("bash -n " & quoteShell(file)) == 0

  test "two calls return the same script":
    let root = sample()
    for shell in [shBash, shZsh, shFish, shPwsh, shNushell]:
      check root.completionScript(shell) == root.completionScript(shell)

  test "zsh registers the completion function":
    let file = getTempDir() / "nimbra-completion-register.zsh"
    let script = sample().completionScript(shZsh)
    check "#compdef app" in script
    if not shellUsable("zsh"):
      skip()
    else:
      writeFile(file, script)
      let probe =
        "autoload -U compinit; compinit -u; " &
        "source " & quoteShell(file) & "; " &
        "print -r -- ${_comps[app]}"
      let (output, code) = execCmdEx("zsh -f -c " & quoteShell(probe))
      check code == 0
      check output.strip == "_app_completion"

  test "nushell help shows typed flags":
    let file = getTempDir() / "nimbra-completion-app.nu"
    let script = sample().completionScript(shNushell)
    check "--config=" notin script
    if not shellUsable("nu"):
      skip()
    else:
      writeFile(file, script)
      let (rootRaw, rootCode) = execCmdEx("nu -c " & quoteShell("source " & file & "; help app"))
      let rootHelp = stripAnsi(rootRaw)
      check rootCode == 0
      check "--config <string>" in rootHelp
      check "--verbose" in rootHelp
      let (serveRaw, serveCode) = execCmdEx("nu -c " & quoteShell("source " & file & "; help \"app serve\""))
      let serveHelp = stripAnsi(serveRaw)
      check serveCode == 0
      check "--port <int>" in serveHelp

  test "hidden command and flag are left out of every shell":
    var
      shown = false
      secret = false
    let root = newCommand("app")
    root.addFlag("shown", shown)
    root.addFlag("hiddenflag", secret, hidden = true)
    let visible = newCommand("visible")
    let concealed = newCommand("concealed", hidden = true)
    root.add visible
    root.add concealed
    for shell in [shBash, shZsh, shFish, shNushell, shPwsh]:
      let script = root.completionScript(shell)
      check "visible" in script
      check "--shown" in script
      check "concealed" notin script
      check "--hiddenflag" notin script

  test "installed shells accept the script":
    let scriptOf = sample()
    let shells = @[
      ("bash", shBash), ("zsh", shZsh), ("fish", shFish), ("pwsh", shPwsh), ("nu", shNushell),
    ]
    for (name, shell) in shells:
      if not shellUsable(name):
        continue
      let file = getTempDir() / ("nimbra-completion-" & name)
      writeFile(file, scriptOf.completionScript(shell))
      check syntaxOk(name, file)

suite "contextual completion":
  test "bash follows the command and a flag value":
    if not shellUsable("bash"):
      skip()
    else:
      let script = sample().completionScript(shBash)
      let serve = bashReply(script, "app serve --", 2)
      check "--port" in serve
      check "--port=" in serve
      check "--config" in serve
      check "--help" in serve
      check "--verbose" notin serve
      check "-p" notin serve
      let open = bashReply(script, "app serve \"\"", 2)
      check "-p" in open
      check "--port" in open
      check "--verbose" notin open
      let rootWords = bashReply(script, "app --", 1)
      check "--verbose" in rootWords
      check "--config" in rootWords
      check "--port" notin rootWords
      let rootOpen = bashReply(script, "app \"\"", 1)
      check "-v" in rootOpen
      check "serve" in rootOpen
      check "s" in rootOpen
      check "--port" notin rootOpen
      let stayed = bashReply(script, "app --config serve --", 3)
      check "--verbose" in stayed
      check "--port" notin stayed
      let entered = bashReply(script, "app --config file serve \"\"", 4)
      check "--port" in entered
      check "--verbose" notin entered
      let viaAlias = bashReply(script, "app s \"\"", 2)
      check "--port" in viaAlias
      check "--verbose" notin viaAlias
      check bashReply(script, "app serve -- \"\"", 3).len == 0

  test "zsh follows the command and a flag value":
    if not shellUsable("zsh"):
      skip()
    else:
      let script = sample().completionScript(shZsh)
      let serve = zshReply(script, "app serve --", 3)
      check "--port" in serve
      check "--port=" in serve
      check "-p" in serve
      check "--config" in serve
      check "--help" in serve
      check "--verbose" notin serve
      let rootWords = zshReply(script, "app --", 2)
      check "--verbose" in rootWords
      check "--port" notin rootWords
      let stayed = zshReply(script, "app --config serve --", 4)
      check "--verbose" in stayed
      check "--port" notin stayed
      let viaAlias = zshReply(script, "app s \"\"", 3)
      check "--port" in viaAlias
      check "--verbose" notin viaAlias
      check zshReply(script, "app serve -- \"\"", 4).len == 0

  test "fish complete -C follows the command":
    if not shellUsable("fish"):
      skip()
    else:
      let script = sample().completionScript(shFish)
      check "__app_complete" in script
      let serve = fishReply(script, "app serve --")
      check "--port" in serve
      check "--config" in serve
      check "--help" in serve
      check "--verbose" notin serve
      check "-p" notin serve
      let rootWords = fishReply(script, "app --")
      check "--verbose" in rootWords
      check "--port" notin rootWords
      let open = fishReply(script, "app serve ")
      check "-p" in open
      check "--port" in open
      check "--verbose" notin open
      let stayed = fishReply(script, "app --config serve --")
      check "--verbose" in stayed
      check "--port" notin stayed
      let viaAlias = fishReply(script, "app s ")
      check "--port" in viaAlias
      check "--verbose" notin viaAlias
      check fishReply(script, "app serve -- ").len == 0

  test "powershell script walks the command path":
    let script = sample().completionScript(shPwsh)
    check "CommandElements" in script
    check "'/serve'" in script
    check "'--port'" in script
    check "'--verbose'" in script
    if not shellUsable("pwsh"):
      skip()
    else:
      let file = getTempDir() / "nimbra-completion-context.ps1"
      writeFile(file, script)
      let probe = "& { . " & quotePs(file) &
        "; $line = 'app serve --'; $r = TabExpansion2 -inputScript $line -cursorColumn $line.Length; " &
        "$r.CompletionMatches | ForEach-Object { $_.CompletionText } }"
      let (output, code) = execCmdEx("pwsh -NoProfile -Command " & quoteShell(probe))
      check code == 0
      check "--port" in output
      check "--verbose" notin output
