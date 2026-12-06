## Динамический PowerShell-completion через `<program> __complete`.
## Скрипт не знает дерева команд: он спрашивает саму программу.
## Dynamic PowerShell completion through `<program> __complete`.
## The script knows no command tree: it asks the program itself.
##
## Цель — PowerShell 7+. Windows PowerShell 5.1 не поддерживается.
## Target is PowerShell 7+. Windows PowerShell 5.1 is not supported.

import std/strutils
import ../../exceptions

proc quotePs(s: string): string =
  ## Строка PowerShell в одинарных кавычках; `'` удваивается.
  ## A PowerShell single-quoted string; `'` is doubled.
  "'" & s.replace("'", "''") & "'"

proc pwshFnName(rootName: string): string =
  ## `_<sanitized>_completion`: всё, кроме `[A-Za-z0-9_]`, становится `_`.
  ## `_<sanitized>_completion`: everything outside `[A-Za-z0-9_]` becomes `_`.
  result = "_"
  for ch in rootName:
    if ch in {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}:
      result.add ch
    else:
      result.add '_'
  result.add "_completion"

const pwshTemplate = """# PowerShell 7+ dynamic completion for __ROOT__. Windows PowerShell 5.1 is not supported.
function global:__FN__ {
    param($wordToComplete, $commandAst, $cursorPosition)

    if ($null -eq $wordToComplete) { $wordToComplete = '' }
    if ($null -eq $cursorPosition) {
        if ($null -ne $commandAst) { $cursorPosition = $commandAst.Extent.EndOffset } else { $cursorPosition = 0 }
    }
    if ($null -eq $commandAst) { return $null }

    # Command elements before the cursor; the element under the cursor is kept.
    $elements = @()
    foreach ($element in $commandAst.CommandElements) {
        if ($element.Extent.StartOffset -lt $cursorPosition) { $elements += $element }
    }
    if ($elements.Count -eq 0) { return $null }

    $first = $elements[0]
    if ($first -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        $prog = $first.Value
    } else {
        $prog = $first.Extent.Text
    }
    if ([string]::IsNullOrEmpty($prog)) { return $null }

    $words = @()
    for ($i = 1; $i -lt $elements.Count; $i++) {
        $element = $elements[$i]
        if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
            $words += $element.Value
        } else {
            $words += $element.Extent.Text
        }
    }

    # A cursor past the last element means the current word is empty.
    $lastEnd = $elements[$elements.Count - 1].Extent.EndOffset
    if ($cursorPosition -gt $lastEnd) { $words += '' }

    $lines = @(& $prog __complete @words 2>$null)
    if ($lines.Count -eq 0) { return $null }

    # The last line is the directive list; earlier lines are value<TAB>description.
    $directives = [string]$lines[$lines.Count - 1]
    if ($directives.StartsWith(':')) { $directives = $directives.Substring(1) }

    $hasNoFile = $false
    $hasNoSpace = $false
    $hasDirs = $false
    $hasFiles = $false
    $hasKeepOrder = $false
    $hasError = $false
    $exts = @()
    $inExt = $false
    foreach ($part in $directives.Split(',')) {
        $part = $part.Trim()
        if ($part.StartsWith('ext=', [System.StringComparison]::OrdinalIgnoreCase)) {
            $inExt = $true
            $ext = $part.Substring(4).Trim()
            if ($ext.StartsWith('.')) { $ext = $ext.Substring(1) }
            if ($ext.Length -gt 0) { $exts += $ext }
            continue
        }
        if ($inExt -and $part.Length -gt 0 -and $part -notin @('nofile', 'nospace', 'dirs', 'files', 'keeporder', 'error')) {
            $ext = $part
            if ($ext.StartsWith('.')) { $ext = $ext.Substring(1) }
            if ($ext.Length -gt 0) { $exts += $ext }
            continue
        }
        $inExt = $false
        switch ($part.ToLowerInvariant()) {
            'nofile' { $hasNoFile = $true }
            'nospace' { $hasNoSpace = $true }
            'dirs' { $hasDirs = $true }
            'files' { $hasFiles = $true }
            'keeporder' { $hasKeepOrder = $true }
            'error' { $hasError = $true }
        }
    }
    if ($hasError) { return $null }

    $out = @()
    $matchedValues = 0
    for ($i = 0; $i -lt $lines.Count - 1; $i++) {
        $line = [string]$lines[$i]
        if ($line.Length -eq 0) { continue }
        $tab = $line.IndexOf([char]9)
        if ($tab -ge 0) {
            $value = $line.Substring(0, $tab)
            $description = $line.Substring($tab + 1)
        } else {
            $value = $line
            $description = ''
        }
        if ($value.Length -eq 0) { continue }
        # Literal case-insensitive prefix: -like would treat [, ?, * as wildcards.
        if ($value.StartsWith($wordToComplete, [System.StringComparison]::OrdinalIgnoreCase)) {
            $completionText = $value
            if ($value -notmatch '^[A-Za-z0-9_\-./\\:=@+,%~]+$') {
                $completionText = "'" + $value.Replace("'", "''") + "'"
            }
            $out += [System.Management.Automation.CompletionResult]::new($completionText, $value, 'ParameterValue', $description)
            $matchedValues += 1
        }
    }

    $current = ''
    if ($words.Count -gt 0) { $current = [string]$words[$words.Count - 1] }
    # --flag= is one complete token: no file completions behind it.
    $afterEq = ($current -like '-*' -and $current.Contains('='))

    if (-not $hasNoFile -and -not $afterEq) {
        $wantFiles = ($hasDirs -or $hasFiles -or $exts.Count -gt 0 -or $matchedValues -eq 0)
        if ($wantFiles) {
            $files = @([System.Management.Automation.CompletionCompleters]::CompleteFilename($wordToComplete))
            foreach ($file in $files) {
                if ($null -eq $file) { continue }
                $isDir = $false
                if ($null -ne $file.ListItem -and $null -ne $file.ListItem.PSIsContainer) {
                    $isDir = [bool]$file.ListItem.PSIsContainer
                } elseif ([string]$file.ResultType -eq 'ProviderContainer') {
                    $isDir = $true
                }
                if ($hasDirs -and -not $isDir) { continue }
                if ($exts.Count -gt 0) {
                    if ($isDir) { continue }
                    $name = [string]$file.ListItemText
                    if ($name.Length -eq 0) { $name = [string]$file.CompletionText }
                    $keep = $false
                    foreach ($ext in $exts) {
                        if ($name -like "*.$ext") { $keep = $true; break }
                    }
                    if (-not $keep) { continue }
                }
                $out += $file
            }
        }
    }

    # nospace and keeporder have no per-invocation switch here: order is returned as-is.
    if ($out.Count -eq 0) { return $null }
    $out
}
Register-ArgumentCompleter -Native -CommandName __ROOT__ -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    __FN__ $wordToComplete $commandAst $cursorPosition
}
"""

proc pwshScript*(rootName: string): string =
  ## Самодостаточный PowerShell 7+ скрипт для динамического completion.
  ## Последняя строка ответа `__complete` — директивы, остальные —
  ## `value` или `value<TAB>description`.
  ## Пустое `rootName` вызывает `CliSettingError`.
  ## A self-contained PowerShell 7+ script for dynamic completion.
  ## The last `__complete` line carries directives; the rest are
  ## `value` or `value<TAB>description`.
  ## Raises `CliSettingError` when `rootName` is empty.
  if rootName.len == 0:
    raiseCli("completion requires a root name")

  let fn = pwshFnName(rootName)
  result = pwshTemplate.replace("__FN__", fn).replace("__ROOT__", quotePs(rootName))
