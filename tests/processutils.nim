## Общие помощники для тестов, запускающих процессы.
## Shared helpers for tests that run child processes.

import std/streams

proc drain*(s: Stream): string =
  ## `readAll` останавливается на коротком чтении, а канал Windows отдаёт
  ## короткое чтение, когда данных меньше размера буфера. Читаем до реального
  ## EOF, иначе вывод обрезается после первой строки.
  ## `readAll` stops on a short read, but a Windows pipe returns a short read
  ## when less data is available than the buffer size. Drain until real EOF so
  ## multi-line output is not cut after the first line.
  var buffer: array[1024, char]
  while true:
    let n = s.readData(addr buffer[0], buffer.len)
    if n <= 0:
      break
    let old = result.len
    result.setLen(old + n)
    copyMem(addr result[old], addr buffer[0], n)
