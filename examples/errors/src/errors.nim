## Demonstrates Nimbra error handling: raise vs Result, exit codes, and
## tryExecute*/executeOrQuit boundaries.
##
## Build (from repo root):
##   nim c --path:src examples/errors/src/errors.nim
## Run (from repo root):
##   ./examples/errors/src/errors raise   # stderr: boom: raised as an exception   (exit 1)
##   ./examples/errors/src/errors result  # stderr: boom: returned as Result.err  (exit 1)
##   ./examples/errors/src/errors code    # no output                             (exit 7)
##   ./examples/errors/src/errors nope    # stderr: unknown command...            (exit 2)
##   ./examples/errors/src/errors try     # stdout: observed values               (exit 0)

import results
import nimbra

type AppError = object of CliError
  # A custom subtype lets callers distinguish domain failures. exitCode() keeps the
  # explicit `code` when set, otherwise falls back by kind (usage=2, other=1).

when isMainModule:
  let root = newCommand("errors", "Show exception vs Result error handling")

  let raiseCmd = newCommand("raise", "Raise a custom CliError subtype")
  # Raising is ergonomic for deep/imperative code: Nimbra catches CliError at the
  # execute boundary and turns it into a value or a process exit.
  raiseCmd.setRun proc(args: seq[string]) =
    raise (ref AppError)(msg: "boom: raised as an exception", code: 0)
  root.add raiseCmd

  let resultCmd = newCommand("result", "Return Result and let Nimbra map Err")
  # Result keeps failure in the return value. The Result overload of setRun maps
  # Err through toCliError(msg/ref CliError) and raises it; handlers stay explicit.
  resultCmd.setRun proc(args: seq[string]): Result[int, string] =
    err("boom: returned as Result.err")
  root.add resultCmd

  let codeCmd = newCommand("code", "Return a non-zero exit code")
  # An int handler means "work is done; use this process exit code". executeOrQuit
  # exits with it, without printing an error line.
  codeCmd.setRun proc(args: seq[string]): int =
    7
  root.add codeCmd

  let tryCmd = newCommand("try", "Observe failures without quitting")
  # tryExecute/tryExecuteCode return Result and never call quit. Use them in tests
  # or when the caller owns the process boundary; only executeOrQuit may quit.
  tryCmd.setRun proc(args: seq[string]) =
    let probe = newCommand("probe")
    probe.setRun proc(args: seq[string]) =
      raise (ref AppError)(msg: "caught by tryExecute", code: 0)
    let r = probe.tryExecute(@[])
    if r.isErr:
      echo "tryExecute err: ", r.error.msg
      echo "tryExecute exitCode: ", exitCode(r.error)

    let codeProbe = newCommand("codeProbe")
    codeProbe.setRun proc(args: seq[string]): int = 7
    let c = codeProbe.tryExecuteCode(@[])
    if c.isOk:
      echo "tryExecuteCode ok: ", c.get()

    let usageProbe = newCommand("usageProbe")
    usageProbe.add newCommand("child")
    let u = usageProbe.tryExecute(@["nope"])
    if u.isErr:
      echo "usage exitCode: ", exitCode(u.error)

  root.add tryCmd

  # The only quitting boundary. It prints CLI errors to stderr (unless silenced)
  # and quits with exitCode(err) or a non-zero handler code.
  root.executeOrQuit()
