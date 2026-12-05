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

suite "completion":
  test "bash lists the root, commands, aliases and flags":
    let script = sample().completionScript(shBash)
    check "_app_completion" in script
    check "complete -F" in script
    for word in ["app", "serve", "s", "--config", "--verbose", "--talk", "-v", "--port", "-p", "--help", "-h", "--version", "-V"]:
      check word in script
    check "--port=" in script
    check "--config=" in script
    check countToken(script, "--help") == 1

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
    if findExe("bash").len > 0:
      check execCmd("bash -n " & quoteShell(file)) == 0

  test "flat completion offers a subcommand flag at the root":
    check "--port" in sample().completionScript(shBash)
    let first = sample().completionScript(shBash)
    check first == sample().completionScript(shBash)

  test "zsh registers the completion function":
    if findExe("zsh").len == 0:
      skip()
    let file = getTempDir() / "nimbra-completion-register.zsh"
    let script = sample().completionScript(shZsh)
    check "#compdef app" in script
    writeFile(file, script)
    let probe =
      "autoload -U compinit; compinit -u; " &
      "source " & quoteShell(file) & "; " &
      "print -r -- ${_comps[app]}"
    let (output, code) = execCmdEx("zsh -f -c " & quoteShell(probe))
    check code == 0
    check output.strip == "_app_completion"

  test "nushell help shows typed flags":
    if findExe("nu").len == 0:
      skip()
    let file = getTempDir() / "nimbra-completion-app.nu"
    let script = sample().completionScript(shNushell)
    check "--config=" notin script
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
      if findExe(name).len == 0:
        continue
      let file = getTempDir() / ("nimbra-completion-" & name)
      writeFile(file, scriptOf.completionScript(shell))
      check syntaxOk(name, file)
