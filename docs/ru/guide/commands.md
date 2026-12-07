# Команды и флаги

Явный API строит дерево команд вручную. Это стиль, близкий к Cobra: вы создаёте
объекты `Command`, регистрируете флаги и привязываете обработчик запуска.

## Основные типы

- **`Command`** — узел дерева. У команды могут быть дочерние команды, флаги,
  help-текст, алиасы, хуки и обработчик.
- **`Flag`** — один флаг командной строки: длинное имя, необязательные алиасы и
  короткое имя, default, `required`, `persistent`.
- **`ArgLimit`** — допустимое число позиционных аргументов.

## Построение дерева

```nim
import std/options
import nimbra

# Переменные флагов живут дольше `execute`: здесь они глобальные.
var
  verbose = false
  port = 8080

let root = newCommand("app", help = "demo application")
root.addFlag("verbose", verbose, short = some('v'), persistent = true,
             help = "talk more")

let serve = newCommand("serve", help = "start the server", aliases = @["s"])
serve.addFlag("port", port, short = some('p'), default = some(8080),
              help = "port to listen on")
serve.argLimit = atMost(1)
serve.setRun proc(args: seq[string]) =
  echo "serving on ", port, (if verbose: " (verbose)" else: "")
root.add serve

when isMainModule:
  root.executeOrQuit()
```

```text
$ app -v serve -p 9000
serving on 9000 (verbose)
$ app s cfg.toml --port=1
serving on 1
$ app bogus
unknown command 'bogus' for 'app'; available: serve
```

## Флаги

Три перегрузки `addFlag` хранят **адрес** выходной переменной и пишут в неё во
время разбора.

### Скалярные флаги

```nim
# excerpt
var port = 8080
cmd.addFlag("port", port,
            default = some(8080),
            required = false,
            short = some('p'),
            help = "port to listen on",
            persistent = false,
            hidden = false,
            deprecated = "")
```

- Последнее упоминание в одном разборе заменяет значение.
- Без `required` и без явного default отсутствующий флаг не трогает переменную.
- `required = true` даёт `MissingFlagError` (код 2).
- `default = some(value)` записывает значение, если флаг не указан.
- Bool-флаг не принимает значение (`-v` значит true), но понимает
  `--verbose=false`.
- Строковый флаг принимает `--name=` как явную пустую строку.

### Списки

```nim
# excerpt
var tags: seq[string]
cmd.addFlag("tag", tags, sep = some(','), help = "tags")
```

- Первое упоминание в одном `parse` заменяет значение и отбрасывает default;
  следующие дописывают.
- Между вызовами накопления нет.
- Без `sep` каждое упоминание — один элемент, пустое значение даёт `""`.
- С `sep` значение режется (`--only a,b`), пустые сегменты пропускаются, пустое
  значение очищает список при первом упоминании.
- Ошибка разбора не меняет переменную.

### `Option[T]`

```nim
# excerpt
var level: Option[int]
cmd.addFlag("level", level, help = "optional level")
```

При наличии флага переменная получает `some(value)`, иначе `none(T)`.

### Persistent-флаги

`persistent = true` копирует флаг всем дочерним командам, добавленным **после**
регистрации. Флаг работает и до подкоманды (`app -v serve`), и после неё
(`app serve -v`).

## Позиционные аргументы

`argLimit` задаёт допустимое число позиционных:

| Конструктор | Принимает |
|-------------|-----------|
| `noArgs()` | ровно 0 |
| `exact(n)` | ровно `n` |
| `atLeast(n)` | `n` и больше |
| `atMost(n)` | от 0 до `n` |
| `between(a, b)` | от `a` до `b` |

По умолчанию — любое число. Проверка идёт после разбора и до обработчика; при
несовпадении возникает `ArgCountError` (код 2). Для Usage-строки используйте
`argsHint`:

```nim
# excerpt
let cmd = newCommand("set", help = "activate a preset", argsHint = "<preset>")
```

## Обработчики

У `setRun` пять перегрузок; у команды один обработчик, новая установка очищает
предыдущий sync/async обработчик.

| Обработчик | Возврат | Запуск через |
|------------|---------|--------------|
| `proc(args: seq[string])` | ничего | `execute`, `executeCode`, `executeAsync` |
| `proc(args: seq[string]): int` | код выхода | `executeCode`, `tryExecuteCode`, `executeOrQuit` |
| `proc(args: seq[string]): Result[T, E]` | `Err` становится исключением | любой executor |
| `proc(args: seq[string]): Future[void]` | async | только `executeAsync` |
| `proc(args: seq[string]): Future[int]` | async-код | только `executeAsync` |

Асинхронный обработчик требует `executeAsync`; `execute` и `executeCode` вместо
`waitFor` дают `CliSettingError`.

Команда без `setRun` печатает help и выходит с кодом 0: лист — всегда, родитель
с подкомандами — только когда нет позиционных. Обязательные флаги такой команды
не проверяются, хуки не запускаются.

## Запуск

| Вызов | При успехе | При `CliError` |
|-------|------------|----------------|
| `execute()` | возвращается | исключение |
| `executeCode()` | возвращает `int` обработчика | исключение |
| `executeAsync()` | возвращается | исключение |
| `tryExecute()` | `ok()` | `err` |
| `tryExecuteCode()` | `ok(code)` | `err` |
| `tryExecuteAsync()` | `ok()` | `err` |
| `executeOrQuit()` | возвращается или выходит с кодом | печатает в stderr и выходит |

`executeOrQuit(prefix = "")` печатает `prefix & $err` в `root.err` и выходит с
`exitCode(err)`. `root.silenceErrors = true` сохраняет код, но убирает текст.

## Время жизни переменных флагов

`addFlag` и `defineCommand` хранят **адрес** переменной. Она должна жить до
последнего `parse` / `execute` дерева: используйте глобальную переменную или
локальную в той же процедуре, где вызывается `execute`.

```nim
# excerpt
# Правильно: переменная переживает execute.
var verbose = false
let app = newCommand("app")
app.addFlag("verbose", verbose)
app.executeOrQuit()
```

Не собирайте дерево в функции, которая возвращает `Command`, если переменные
флагов — её локальные: после возврата разбор будет писать по висячему указателю.

## См. также

- [Быстрый старт](../getting-started.md).
- [Оглавление русской документации](../README.md).
- [Английская версия](../../guide/commands.md).
- [Пример hello](../../../examples/hello/README.md).
