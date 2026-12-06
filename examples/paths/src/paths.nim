## Demonstrates path-typed flags: DirPath, FilePath, SymPath, and FreePath.
##
## Build (from repository root):
##   nim c --path:src examples/paths/src/paths.nim
## Run (portable setup):
##   mkdir -p work && printf 'hello\n' > work/input.txt
##   ./examples/paths/src/paths --dir work --file work/input.txt --out work/result.txt
## Expected output:
##   dir:  <repo>/work
##   file: <repo>/work/input.txt
##   link: (none)
##   out:  <repo>/work/result.txt
##
## Invalid value (stderr, exit code 2):
##   ./examples/paths/src/paths --dir work/input.txt --file work/input.txt --out work/result.txt
##   Error parsing flag --dir from 'work/input.txt': DirPath: not a directory: <repo>/work/input.txt

import std/options
import nimbra

when isMainModule:
  # The flag variables must outlive parse/execute because addFlag stores
  # their addresses (see command.nim "Variable lifetime"). Locals in the
  # same scope as executeOrQuit are safe.
  var
    dir: DirPath
    file: FilePath
    link: Option[SymPath]
    outPath: FreePath

  let app = newCommand(
    "paths",
    help = "Show resolved absolute paths for typed path flags."
  )

  # Each path type validates once during parsing via fromString:
  # a relative value is resolved against the current directory with
  # absolutePath(), so handlers always receive an absolute Path.
  app.addFlag("dir", dir, short = some('d'), required = true,
    help = "Existing directory (symlinks are rejected)")
  app.addFlag("file", file, short = some('f'), required = true,
    help = "Existing regular file (symlinks are rejected)")
  # SymPath is optional here: a normal run does not need a symlink.
  # When provided, SymPath requires the path to be a symlink (even broken).
  app.addFlag("link", link, short = some('l'),
    help = "Optional symlink path")
  # FreePath is for an output that must not overwrite anything: the parent
  # directory must already exist, but the target path itself must not exist.
  app.addFlag("out", outPath, short = some('o'), required = true,
    help = "Output path: parent exists, target does not")

  app.setRun(proc(args: seq[string]) =
    # The values are already absolute and kind-checked; $ prints the path.
    echo "dir:  ", dir
    echo "file: ", file
    echo "link: ", if link.isSome: $link.get() else: "(none)"
    echo "out:  ", outPath
  )

  # ParsingFlagError (bad path kind/value) is formatted and written to stderr
  # by executeOrQuit, which then exits with the CLI error code (2 for usage).
  app.executeOrQuit()
