# Быстрый старт

## Требования

Nimbra требует Nim 2.2.10 или новее и пакет
[`results`](https://github.com/arnetheduck/nim-results).

```sh
nimble install nimbra
```

`nimble` ставит `results` автоматически. Для сборки обычным `nim c` без
`nimble` установите его один раз:

```sh
nimble install results
```

## Первая команда

Создайте `hello.nim`:

```nim
import std/options
import std/strutils
import nimbra

# Переменная на верхнем уровне: addFlag хранит адрес, а не копию.
var loud = false

let cmd = newCommand("hello", help = "Print a greeting.")
cmd.addFlag("loud", loud, short = some('l'), help = "Uppercase the greeting.")
cmd.argLimit = atMost(1)

cmd.setRun proc(args: seq[string]) =
  let name = if args.len == 0: "world" else: args[0]
  let message = "Hello, " & name & "!"
  echo(if loud: message.toUpperAscii() else: message)

when isMainModule:
  cmd.executeOrQuit()
```

Соберите и запустите:

```sh
nim c hello.nim
./hello Ann
./hello -l Ann
```

```text
Hello, Ann!
HELLO, ANN!
```

`--path` нужен только если Nimbra не установлена через `nimble`. Внутри
репозитория Nimbra примеры собираются с `--path:src`, чтобы использовались
локальные исходники, а не установленная копия.

## Что произошло

- `newCommand` создаёт дерево команд. `help` — однострочное описание для списка
  дочерних команд и для `--help`.
- `addFlag` регистрирует `--loud` с короткой формой `-l` и записывает
  разобранное значение прямо в `loud`.
- `argLimit = atMost(1)` разрешает ноль или один позиционный аргумент. Больше —
  ошибка использования, она возникает до вызова обработчика.
- `setRun` — обработчик. Он только читает уже разобранные значения.
- `executeOrQuit()` — единственная точка выхода: разбирает argv, запускает хуки
  и обработчик, печатает CLI-ошибку в stderr и выходит с нужным кодом.

## Дальше

- [Команды и флаги](guide/commands.md) — явный API.
- [Оглавление русской документации](README.md).
- [Примеры](../../examples/README.md).

## См. также

- [README на русском](../../README.ru.md).
- [Английская версия](../getting-started.md).
