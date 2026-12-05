## Подсказки «did you mean» по расстоянию Левенштейна.
## "did you mean" hints by Levenshtein distance.

import std/algorithm
import std/strutils

proc levenshtein*(a, b: string): int =
  ## Редакционное расстояние. Регистр значим.
  ## Edit distance. Case matters.
  var prev = newSeq[int](b.len + 1)
  for j in 0 .. b.len:
    prev[j] = j
  for i in 1 .. a.len:
    var cur = newSeq[int](b.len + 1)
    cur[0] = i
    for j in 1 .. b.len:
      let cost = if a[i - 1] == b[j - 1]: 0 else: 1
      cur[j] = min(min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost)
    prev = cur
  prev[b.len]

proc suggest*(word: string, candidates: seq[string], limit = 3): seq[string] =
  ## Близкие кандидаты: расстояние ≤ 2 или префикс при `word.len >= 2`.
  ## Порядок — расстояние, затем позиция. Не больше `limit`. Точное совпадение пропускается.
  ## Close candidates: distance ≤ 2, or a prefix when `word.len >= 2`.
  ## Order is distance, then position. At most `limit`. An exact match is skipped.
  var scored: seq[tuple[d, i: int, s: string]]
  for i, c in candidates:
    if c.len == 0 or c == word:
      continue
    let d = levenshtein(word, c)
    if d <= 2 or (word.len >= 2 and c.startsWith(word)):
      scored.add (d, i, c)
  scored.sort(proc(a, b: tuple[d, i: int, s: string]): int =
    if a.d != b.d: a.d - b.d else: a.i - b.i)
  for item in scored:
    if result.len == limit:
      break
    result.add item.s

proc suggestCanon*(
    word: string, rows: seq[tuple[text, canon: string]], limit = 3
): seq[string] =
  ## Сравнивает `text` (имя или алиас), возвращает каноническое имя.
  ## Matches `text` (a name or an alias) and returns the canonical name.
  if rows.len == 0 or limit <= 0:
    return
  var keys: seq[string]
  for row in rows:
    keys.add row.text
  let hits = suggest(word, keys, limit = keys.len)
  var seen: seq[string]
  for hit in hits:
    for row in rows:
      if row.text == hit and row.canon notin seen:
        if result.len == limit:
          return
        seen.add row.canon
        result.add row.canon
        break
