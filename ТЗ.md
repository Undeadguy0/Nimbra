# ТЗ: P0-исправления Nimbra

Статус: draft
Ветка: `Undeadguy/P0_bugfixes`

## 0. Scope

В это ТЗ входят четыре P0-дефекта, которые ломают предсказуемость ядра и мешают дальнейшему развитию:

| ID | Дефект | Тип |
|---|---|---|
| P0-1 | Родитель с int-обработчиком не принимает позиционные аргументы | функциональный баг |
| P0-2 | Команда без `setRun` молча ничего не делает; help не побеждает required-флаги | поведенческий баг |
| P0-3 | `--help`/`--version` — псевдофлаги: не работают `=`, кластеры, `false` | несовместимость с Cobra/pflag |
| P0-4 | `seq`-флаги накапливают состояние между вызовами `parse/execute` | баг состояния |

**Вне scope:** публичный API `Changed`, completion, async, persistent-флаги в отдельной секции help, `defineCommand` и `Result[T, E]`. P0-4 создаёт основу для `Changed`, но сам API `Changed` сюда не входит.

---

## 1. Общие требования

1. Не ломать существующее документированное поведение, кроме мест, перечисленных ниже.
2. Все изменения — через цикл «падающий тест → реализация → зелёный тест», как уже принято в репозитории.
3. `nimble test` — все тесты зелёные, включая новые.
4. `nimble check` — пакет валиден.
5. `nimble examples` — примеры собираются.
6. README обновить синхронно в EN и RU.
7. Обновить `tests/test_readme.nim`-совместимые nim-блоки, если они затрагиваются.
8. Так как меняется поведение (P0-2 и P0-4), поднять версию в `nimbra.nimble` с `0.2.0` до `0.3.0` и добавить `CHANGELOG.md` с разделом Breaking changes.
9. Не менять алгоритм поиска команд: автофлаги обрабатываются у уже выбранной команды. `app --help serve` остаётся help корня, `app serve --help` — help `serve`.

---

## 2. P0-1: родитель с int-обработчиком не принимает позиционные

### 2.1. Где

- `src/commands/command.nim`, `checkCommand`, строки 833–843.
- `src/commands/command.nim`, `wantsHelp`, строки 805–810.
- `src/commands/command.nim`, `executeCode`, строки 883–897.

Текущий код:

```nim
proc checkCommand(cmd: Command, args: seq[string]) =
  if args.len == 0 or cmd.subcommands.len == 0 or cmd.runImpl.isSome:
    return
  ...
```

### 2.2. Сейчас

Проверяется только `runImpl`, но не `runCodeImpl`. В результате:

```nim
let parent = newCommand("p")
parent.add newCommand("c")
parent.setRun proc(args: seq[string]): int = 0

parent.tryExecute(@["x"])
# UnknownCommandError: unknown command 'x' for 'p'; available: c
```

При этом `executeCode(@["x"])` должен вызвать int-обработчик и вернуть его код. Сейчас команда считается нерунабельной, хотя `setRun` был вызван.

### 2.3. Как должно быть

Ввести единый предикат:

```nim
proc isRunnable*(cmd: Command): bool =
  cmd.runImpl.isSome or cmd.runCodeImpl.isSome
```

Использовать его везде, где проверяется «есть ли run»:

```nim
proc checkCommand(cmd: Command, args: seq[string]) =
  if args.len == 0 or cmd.subcommands.len == 0 or cmd.isRunnable:
    return
  ...
```

`wantsHelp` тоже перевести на `isRunnable`:

```nim
proc wantsHelp*(parsed: Parsed): bool =
  let cmd = parsed.path[^1]
  not cmd.isRunnable and
    (cmd.subcommands.len == 0 or parsed.args.len == 0)
```

### 2.4. Поведение после фикса

| Команда | run | subcommands | argv | Результат |
|---|---|---|---|---|
| parent | int | есть | `["x"]` | int-обработчик получает `["x"]`, код возвращается |
| parent | int | есть | `[]` | int-обработчик получает `[]` |
| parent | void | есть | `["x"]` | работает как раньше |
| parent | нет | есть | `["x"]` | `UnknownCommandError` как раньше |
| leaf | int | нет | `["x"]` | работает как раньше |

### 2.5. Тесты

Добавить в `tests/test_exit_codes.nim` или `tests/test_interspersed.nim`:

1. Родитель с подкомандами + int-обработчик + позиционный аргумент — `tryExecute` ok, аргумент дошёл, `executeCode` вернул код.
2. То же без аргументов — обработчик вызван.
3. Родитель с подкомандами + int-обработчик + `--help` — help, обработчик не вызван.
4. Родитель без run + позиционный — по-прежнему `UnknownCommandError`.
5. `wantsHelp` для int-родителя без аргументов — `false`.

Обновить существующий тест `tests/test_interspersed.nim:188` «parent with run handler or leaf keeps positionals»: добавить int-вариант; утверждение про leaf вынести в P0-2.

### 2.6. Acceptance

- `parent.tryExecute(@["x"])` с int-обработчиком — `isOk`.
- `executeCode` возвращает код int-обработчика.
- `UnknownCommandError` для нерунабельного родителя не изменился.
- Все старые тесты про void-обработчики проходят.

---

## 3. P0-2: команда без `setRun` и help против required-флагов

### 3.1. Где

- `src/commands/command.nim`, `wantsHelp`, 805–810.
- `src/commands/command.nim`, `executeCode`, 883–897.
- `src/commands/command.nim`, `checkCommand`, 833–843.
- `src/commands/command.nim`, `finishAbsent`, 604–607.
- `src/commands/command.nim`, `parse`, 683–700.

### 3.2. Сейчас

Есть два связанных дефекта.

**Дефект A. Листовая команда без run молча принимает аргументы.**

```nim
let leaf = newCommand("leaf")
leaf.tryExecute(@["x"])  # ok, ничего не выведено, exit 0
```

`checkCommand` возвращает управление, потому что `subcommands.len == 0`; `argLimit` по умолчанию принимает любое число аргументов; хуков нет; `execute` возвращает 0.

**Дефект B. Help не побеждает required-флаги у нерунабельной команды.**

```nim
var need = 0
let parent = newCommand("p")
parent.add newCommand("c")
parent.addFlag("need", need, required = true)

parent.tryExecute(@[])
# Missing required flag --need, а не help
```

Причина: `parse` вызывает `finishAbsent`, который кидает `MissingFlagError`, ещё до того, как `executeCode` проверит `wantsHelp`. Аналогично для листовой команды без run с required-флагом.

Это противоречит README: «A command with subcommands and no `setRun`, called without positionals, prints its help and exits 0».

### 3.3. Решение

Принимаем Cobra-поведение:

- команда без run и без подкоманд (`leaf`) — всегда help, exit 0;
- команда без run с подкомандами и без позиционных (`parent`) — help, exit 0;
- команда без run с подкомандами и с позиционными (`parent x`) — `UnknownCommandError` как раньше;
- required-флаги нерунабельной команды **не проверяются**, потому что команда всё равно не запускается;
- help выводится в stdout, exit 0, хуки не запускаются.

`wantsHelp`:

```nim
proc wantsHelp*(parsed: Parsed): bool =
  let cmd = parsed.path[^1]
  not cmd.isRunnable and
    (cmd.subcommands.len == 0 or parsed.args.len == 0)
```

`finishAbsent` должен пропускать required-флаги у нерунабельной команды:

```nim
proc finishAbsent(cmd: Command, seen: seq[bool]) =
  for idx in 0 ..< cmd.flags.len:
    if not seen[idx]:
      if cmd.flags.required(idx) and not cmd.isRunnable:
        continue
      cmd.flags.invokeAbsent(idx)
```

Для этого добавить в `commands/flag.nim`:

```nim
proc required*(s: FlagSet, i: int): bool =
  s.flags[i].required
```

Либо передавать `enforceRequired: bool` в `invokeAbsent`. Важно: defaults и bool-значения для необязательных флагов продолжают применяться; пропускаются только required-ошибки.

`checkCommand` использует `isRunnable` из P0-1, поэтому `parent x` с int-обработчиком теперь идёт в run, а не в UnknownCommand.

### 3.4. Матрица поведения

| Команда | run | subcommands | argv | Результат |
|---|---|---|---|---|
| leaf | нет | нет | `[]` | help stdout, exit 0 |
| leaf | нет | нет | `["x"]` | help stdout, exit 0 |
| leaf | нет | нет | `["x"]`, required-флаг | help stdout, exit 0 |
| parent | нет | есть | `[]` | help stdout, exit 0 |
| parent | нет | есть | `[]`, required-флаг | help stdout, exit 0 |
| parent | нет | есть | `["x"]` | `UnknownCommandError`, exit 2 |
| leaf | есть | нет | `["x"]` | run |
| parent | есть | есть | `["x"]` | run |

### 3.5. Тесты

Обновить:

- `tests/test_help.nim:178` «bare parent without run shows help, others do not»: теперь leaf без run тоже `wantsHelp == true`; переименовать тест.
- `tests/test_interspersed.nim:188` «parent with run handler or leaf keeps positionals»: убрать утверждение `plain.tryExecute(@["word"]).isOk` или заменить на проверку help.
- `tests/test_hooks.nim:94` «group without run executes»: команда `sub` без run теперь печатает help; тест остаётся `isOk`, но название/комментарий стоит уточнить.

Добавить:

1. `newCommand("leaf").parse(@[]).wantsHelp == true`.
2. `newCommand("leaf").parse(@["x"]).wantsHelp == true`.
3. Родитель без run + подкоманды + аргумент — `wantsHelp == false`, `tryExecute` даёт `UnknownCommandError`.
4. Родитель без run + required-флаг + пустой argv — help, не `MissingFlagError`.
5. Лист без run + required-флаг + аргумент — help, не `MissingFlagError`.
6. Рунабельная команда + required-флаг без значения — по-прежнему `MissingFlagError`.
7. `--help=false` на листе без run — всё равно help (потому что команда нерунабельная).
8. `--help=false` на рунабельной команде — команда выполняется.
9. Process-тест: отдельная фикстура `tests/no_run_app.nim` с командами:
   - `app` — help, exit 0;
   - `app leaf` — help leaf, exit 0;
   - `app leaf x` — help leaf, exit 0;
   - `app group` — help group, exit 0;
   - `app group nope` — `UnknownCommandError`, exit 2;
   - `app run --help=false` — выполняется, exit 0.

Если добавляется `tests/no_run_app.nim`, обновить `README.md` (раздел Project Structure) и, при необходимости, `tests/all_tests.nim` не трогать — фикстура не является тестовым модулем.

### 3.6. Acceptance

- Любая команда без run и без подкоманд печатает help и выходит с 0.
- Нерунабельный родитель без аргументов печатает help, даже если у него есть required-флаги.
- Нерунабельный родитель с неизвестным позиционным по-прежнему даёт `UnknownCommandError`.
- Рунабельные команды не изменили поведение.
- Хуки нерунабельных команд не вызываются.

---

## 4. P0-3: `--help`/`--version` как полноценные автофлаги

### 4.1. Где

- `src/commands/command.nim`, `isHelpToken`, 533–537.
- `src/commands/command.nim`, `isVersionToken`, 539–545.
- `src/commands/command.nim`, предварительный scan help/version, 657–681.
- `src/commands/command.nim`, `parseLong`, 547–566.
- `src/commands/command.nim`, `parseShort`, 568–602.
- `src/commands/command.nim`, `helpText`/`flagRows`, 744–750.

### 4.2. Сейчас

`-h`, `--help`, `-V`, `--version` распознаются только как точные токены. Поэтому:

```text
--help=true   -> unknown flag
--help=false  -> unknown flag
-h=false      -> unknown flag
-vh           -> unknown flag -h
--version=x   -> unknown flag
```

В Cobra/pflag это настоящие bool-флаги: `--help=false` отключает help, `-vh` работает в кластере, `--version=true` валиден.

### 4.3. Требуемое поведение

Автофлаги остаются **синтетическими**, не добавляются в пользовательский `FlagSet`, но обрабатываются полноценно:

- long: `--help`, `--help=<bool>`; `--version`, `--version=<bool>`;
- short: `-h`, `-h=<bool>`, `-V`, `-V=<bool>`;
- в кластере: `-vh`, `-hV`, `-vV` и т.п.;
- bool-значение разбирается тем же правилом, что и обычный bool-флаг Nimbra: без `=` — `true`; `=false/no/off/0` — `false`; `=true/yes/on/1` — `true`; пустое `=` — `false`; мусор — `ParsingFlagError`;
- последнее упоминание автофлага выигрывает:
  - `--help --help=false` → help не показывается;
  - `--help=false --help` → help показывается;
  - `--version --version=false` → версия не показывается;
- если итоговый help = true — help важнее version и важнее required/ошибок других флагов;
- если help = false, а version = true — version;
- если оба false — обычный разбор;
- невалидное значение автофлага (`--help=maybe`) — `ParsingFlagError` с `flag = "help"`, `raw = "maybe"`, exit code 2; ошибка не маскируется последующим валидным help;
- `--` прекращает поиск автофлагов; после `--` `--help` — позиционный;
- значение пользовательского флага не считается автофлагом: `--name --help`, `-p --help`, `-p80h` (если `p` принимает значение) — `--help`/`h` являются значением;
- пользовательский `--help` отключает только long-автофлаг, пользовательский `-h` — только short; аналогично для version;
- version работает только у корня с непустым `root.version`; у подкоманд и у корня без версии `--version` остаётся неизвестным флагом, если пользователь его не объявил;
- help работает у любой команды, даже без run.

### 4.4. Матрица поведения

| argv | Результат |
|---|---|
| `--help`, `-h`, `--help=true`, `-h=true`, `--help=1` | help, exit 0 |
| `--help=false`, `-h=false`, `--help=0` | help не показывается; обычный разбор |
| `--help=maybe`, `-h=maybe` | `ParsingFlagError(flag="help", raw="maybe")`, exit 2 |
| `--help --help=false` | help не показывается |
| `--help=false --help` | help |
| `-vh` (v — bool) | help |
| `-hv` | help |
| `-h=false` | help не показывается |
| `-vh=false` | help не показывается, v разбирается |
| `-p80h` (p принимает значение) | `h` — часть значения, help нет |
| `-vh` (v принимает значение) | `h` — значение v, help нет |
| `--name --help` (name принимает значение) | `--help` — значение, help нет |
| `-- --help` | `--help` — позиционный |
| `--version`, `-V`, `--version=true`, `-V=true`, `--version=1` | version, exit 0 |
| `--version=false`, `-V=false` | version не показывается |
| `--version=maybe` | `ParsingFlagError(flag="version", raw="maybe")`, exit 2 |
| `--version` у подкоманды | unknown flag, если не объявлен |
| `--version` у корня без version | unknown flag, если не объявлен |
| `--help --version` | help |
| `--help=false --version` | version |
| `--help --version=false` | help |

### 4.5. Реализация

Рекомендуемый вариант: **отдельный pre-scan + no-op при обычном разборе**.

1. Ввести helper-функции доступности автофлагов:

   ```nim
   proc autoHelpLong(cmd: Command): bool =
     cmd.flags.findLong("help").isNone

   proc autoHelpShort(cmd: Command): bool =
     cmd.flags.findShort('h').isNone

   proc autoVersionLong(root, cmd: Command): bool =
     cmd == root and root.version.len > 0 and
       cmd.flags.findLong("version").isNone

   proc autoVersionShort(root, cmd: Command): bool =
     cmd == root and root.version.len > 0 and
       cmd.flags.findShort('V').isNone
   ```

2. Заменить текущий scan на проход, который:
   - умеет long/short/кластеры/`=`;
   - пропускает значения известных пользовательских флагов через существующую логику `skipFlag`/`parseShort`;
   - хранит последнее значение help и version;
   - при невалидном bool сразу кидает `ParsingFlagError`;
   - не трогает значения пользовательских флагов.

3. После scan:

   ```nim
   if helpValue:
     return Parsed(path: path, args: @[], help: true)
   if versionValue:
     return Parsed(path: path, args: @[], version: true)
   ```

   `version` не должен выставляться, если help true.

4. В обычном `parseLong`/`parseShort` автофлаги должны быть **no-op**, чтобы `--help=false` и `-h=false` не падали как unknown:
   - `parseLong`: если ключ — доступный auto help/version, разобрать bool, ничего не записывать, `inc i`, выйти;
   - `parseShort`: если символ — доступный auto help/version, разобрать bool из остатка после `=` или `true`, продолжить/выйти по кластеру; не вызывать `findShort`.
   - Это нужно только для false-значений, потому что true-значения уже вернулись из pre-scan.

5. `finishAbsent` для автофлагов не вызывается — их нет в `FlagSet`.

6. `helpText` не меняется: он уже синтезирует строки `-h, --help` и `-V, --version` по `findLong/findShort`.

**Почему не регистрировать автофлаги в `FlagSet`:**

- help должен побеждать required-флаги и ошибки других флагов до обычного разбора;
- пришлось бы менять `finishAbsent`, `seen`, `Changed`, порядок вывода;
- пользовательские флаги с теми же именами должны переопределять автофлаги;
- синтетический слой проще и не ломает существующую модель.

### 4.6. Тесты

Добавить suite в `tests/test_help.nim` (или отдельный `tests/test_auto_flags.nim`):

1. Все формы true/false для help/version.
2. Last-wins.
3. Invalid bool: поля `flag`, `raw`, `isShort`, код 2.
4. Кластеры `-vh`, `-hv`, `-vV`, `-Vh`.
5. `-p80h` и `-vh` с value-taking `v` — help не срабатывает.
6. `--name --help` — help не срабатывает.
7. `--` — help/version позиционные.
8. Пользовательский `--help`/`-h`/`--version`/`-V` — авто отключается только в своём namespace.
9. `--help=false` + missing required → `MissingFlagError`, не help.
10. `--help=true` + missing required → help.
11. `--help=false` на нерунабельной команде → help из-за P0-2.
12. Process-тесты на `tests/exit_demo_app.nim`:
    - `demo fine --help=false` → `fine`, exit 0;
    - `demo fine --help=true` → help, exit 0;
    - `demo fine --help=maybe` → stderr, exit 2;
    - `demo --version=false fine` → `fine`;
    - `demo --version=true` → `demo 1.2.3`;
    - `demo --version=maybe` → exit 2.

### 4.7. Acceptance

- Все строки матрицы 4.4 выполняются.
- `--help`/`--version` больше не падают на `=`, `false` и кластерах.
- Help по-прежнему важнее required и ошибок других флагов.
- Пользовательские флаги с теми же именами не ломаются.
- `helpText` не изменился.

---

## 5. P0-4: `seq`-флаги не должны накапливать состояние

### 5.1. Где

- `src/commands/flag.nim`, `Flag.onValue`, 34; `invokeValue`, 109–113.
- `src/commands/command.nim`, `addFlag` для `seq`, 362–378.
- `src/commands/command.nim`, `parseLong`, 564–565.
- `src/commands/command.nim`, `parseShort`, 593–600.
- Тесты: `tests/test_flags.nim:150-160`, `tests/test_flags.nim:230-237`, `tests/test_list_sep.nim:20-27`.

### 5.2. Сейчас

`seq`-флаги просто дописывают элементы:

```nim
var tags = @["keep"]
root.addFlag("tag", tags)

root.tryExecute(@["--tag", "a"])  # @["keep", "a"]
root.tryExecute(@["--tag", "b"])  # @["keep", "a", "b"]
```

Проблемы:

1. Первое упоминание не заменяет текущее значение/дефолт, а дописывает к нему.
2. Состояние протекает между вызовами `parse`/`execute`.
3. При ошибке разбора первого элемента возможна частичная запись (для `sep`).
4. Нет базы для `Changed`.

Текущие тесты это фиксируют, но для Cobra/pflag-совместимости поведение нужно изменить.

### 5.3. Требуемое поведение

Для `seq[T]`:

- при **первом** упоминании флага в рамках одного `parse` список заменяется значениями из этого упоминания;
- при последующих упоминаниях — дописывается;
- `default` используется только при отсутствии флага; если флаг присутствует, дефолт отбрасывается;
- между разными вызовами `parse`/`execute` накопления нет: каждый вызов начинает с первого упоминания;
- если первый разбор значения не удался, переменная не меняется (атомарность);
- `sep`-семантика сохраняется: пустые сегменты пропускаются; `--only=` при первом упоминании очищает список;
- для списка без `sep` `--tag=` по-прежнему даёт элемент `""` (это существующее поведение, не меняем);
- absent без default — переменная не трогается;
- absent с default — записывается default;
- required + присутствующий флаг (даже пустой) — required удовлетворён.

Пример:

```nim
var tags = @["keep"]
root.addFlag("tag", tags, default = some(@["d"]))

root.tryExecute(@[])                    # @["d"]
root.tryExecute(@["--tag", "a"])        # @["a"], не @["d", "a"]
root.tryExecute(@["--tag", "b"])        # @["b"], не @["a", "b"]
root.tryExecute(@["--tag", "a", "--tag", "b"])  # @["a", "b"]
```

### 5.4. Реализация

Рекомендуемый вариант: передавать в `onValue` признак первого упоминания.

`src/commands/flag.nim`:

```nim
onValue*: proc(raw: string; first: bool) {.closure.}

proc invokeValue*(s: FlagSet, i: int, raw: string, first: bool) =
  let fn = s.flags[i].onValue
  fn(raw, first)
```

В парсере:

```nim
let first = not seen[idx]
seen[idx] = true
cmd.flags.invokeValue(idx, raw, first)
```

В `addFlag`:

- scalar/Option/bool — `first` игнорируется, поведение прежнее;
- `seq` — парсить в временный `seq[T]`, затем:

```nim
if first:
  slot[] = parsed
else:
  slot[].add parsed
```

Это даёт атомарность: при ошибке `fromString` временный список не применяется.

Для `sep`:

```nim
var parsed: seq[T]
for segment in raw.split(splitter.get):
  if segment.len == 0:
    continue
  parsed.add fromString(T, segment)

if first:
  slot[] = parsed
else:
  slot[].add parsed
```

`onAbsent` не меняется.

Если менять сигнатуру `Flag.onValue` нежелательно, альтернатива — добавить в `Flag` отдельный `onFirstValue`/`onParseStart` callback и сбрасывать флаг в начале `parse`. Но вариант с `first` чище, проще тестируется и сразу даёт основу для `Changed`. Рекомендуется он.

### 5.5. Обновление существующих тестов

`tests/test_flags.nim:150-160`:

- было: `@["d", "a", "b"]` после `--tag a --tag b`;
- стало: `@["a", "b"]`;
- было: после `--tag=a,b` дописывание;
- стало: `@["a,b"]`;
- было: после `--tag=` дописывание `""`;
- стало: `@[""]` (первое упоминание заменяет).

`tests/test_flags.nim:230-237`:

- absent → `@["keep"]`;
- `--tag a` → `@["a"]`;
- absent → `@["a"]`;
- повторный `--tag b` → `@["b"]`.

`tests/test_list_sep.nim:20-27`:

- после `--only=` при первом упоминании список становится `@[]`, а не остаётся `@["a", "b"]`.

### 5.6. Новые тесты

1. Первое упоминание заменяет initial value.
2. Первое упоминание заменяет default.
3. Повторные упоминания в одном parse дописываются.
4. Повторный parse не накапливает.
5. `sep`: первое упоминание заменяет, последующие дописывают.
6. `sep`: `--only=` очищает список.
7. `seq[int]`: невалидный первый элемент оставляет старое значение.
8. Persistent `seq`: флаг до и после подкоманды — первое упоминание сбрасывает, второе дописывает.
9. Required `seq`: присутствие флага (в том числе пустого) не даёт `MissingFlagError`.
10. Absent без default не трогает переменную; absent с default ставит default.

### 5.7. Acceptance

- Все старые тесты, кроме осознанно обновлённых, зелёные.
- `seq` больше не накапливает значения между вызовами.
- Первое упоминание заменяет initial/default.
- Ошибка разбора не оставляет частично записанный список.
- `sep` и empty-value semantics задокументированы и покрыты тестами.

---

## 6. Изменения в README

Обновить EN и RU синхронно.

### 6.1. Parsing rules / Правила разбора

Добавить:

- `-h/--help` и `-V/--version` принимают `=`, работают в кластерах, `=false` отключает;
- последнее упоминание автофлага выигрывает;
- невалидное bool-значение автофлага — usage error;
- пользовательский флаг с тем же именем отключает авто только в своём namespace;
- help важнее required/ошибок других флагов, если итоговое значение true.

### 6.2. Help and version

Добавить:

- команда без run (лист или родитель без аргументов) печатает help и выходит с 0;
- required-флаги нерунабельной команды не проверяются;
- родитель без run с неизвестным позиционным по-прежнему даёт `UnknownCommandError`;
- `--help=false` на нерунабельной команде не отменяет help, потому что команда всё равно не запускается.

### 6.3. List flags

Добавить:

- первое упоминание `seq`-флага заменяет текущее значение/дефолт, последующие дописывают;
- состояние не переносится между вызовами `parse/execute`;
- `--tag=` без `sep` даёт пустой элемент; `--only=` с `sep` очищает список;
- ошибка разбора не меняет переменную.

### 6.4. Project structure

Если добавляется `tests/no_run_app.nim`, обновить дерево тестов.

### 6.5. Roadmap

Не менять, если P0 не закрывает пункты roadmap. При желании добавить в roadmap отдельный пункт «публичный `Changed`/FlagSet API», но это не часть P0-багов.

---

## 7. Порядок работ

1. **P0-1** — `isRunnable`, `checkCommand`, `wantsHelp`; тесты int-родителя.
2. **P0-2** — расширить `wantsHelp`, пропуск required для нерунабельных, process-фикстура; обновить конфликтующие тесты.
3. **P0-3** — pre-scan автофлагов + no-op в обычном разборе; матрица тестов; process-тесты.
4. **P0-4** — `first` в `Flag.onValue`, сброс `seq`, атомарный разбор; обновить тесты списков.
5. README EN/RU, CHANGELOG, версия `0.3.0`.
6. Финальный прогон `nimble test`, `nimble check`, `nimble examples`.

P0-1 и P0-2 лучше делать одним PR/коммитом, потому что они делят `isRunnable` и `wantsHelp`. P0-3 и P0-4 независимы и могут идти отдельными PR.

---

## 8. Definition of Done

- [ ] P0-1: int-родитель принимает позиционные, код возвращается.
- [ ] P0-2: нерунабельные команды печатают help, required не мешает; неизвестная подкоманда по-прежнему ошибка.
- [ ] P0-3: `--help`/`--version` поддерживают `=`, кластеры, false, last-wins, invalid-value.
- [ ] P0-4: `seq`-флаги сбрасываются на первом упоминании, не текут между parse, ошибки атомарны.
- [ ] Все новые тесты добавлены и проходят.
- [ ] Старые тесты обновлены только там, где поведение меняется осознанно.
- [ ] `nimble test`, `nimble check`, `nimble examples` — успешно.
- [ ] README EN/RU обновлён.
- [ ] Версия и CHANGELOG обновлены.
- [ ] Нет новых предупреждений компилятора (по возможности).

---

## 9. Риски и совместимость

- **P0-2** меняет поведение листовых команд без run: раньше — тихий no-op, теперь — help. Это breaking change; нужен minor bump и запись в CHANGELOG.
- **P0-4** меняет семантику `seq`-флагов; приложения, полагавшиеся на накопление, сломаются. Это тоже breaking change.
- **P0-3** меняет `Parsed.help/version` для `=false`: теперь false-значения не показывают help/version и не прерывают разбор.
- **P0-4** меняет внутреннюю сигнатуру `Flag.onValue`; если `Flag` считается публичным API, это breaking change. Если нет — отметить в CHANGELOG как internal.
- Основной риск P0-3 — сложность сканера кластеров. Обязательно покрыть матрицу 4.4 тестами, особенно value-taking флаги и пользовательские переопределения.
- P0-2 требует аккуратно не сломать `UnknownCommandError` для родителей с подкомандами и аргументами.
