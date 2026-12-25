# Руководство разработчика

[English](developer-guide.en.md) | **Русский** | [Назад к README](../README.ru.md)

Как подключить свой код к Talksmith Quests 0.3.0 и как аддон хранит и выполняет квесты. Авторам квестов эта страница не нужна.

- [Обзор](#обзор)
- [События из кода](#события-из-кода)
- [Своя экономика](#своя-экономика)
- [Хуки](#хуки)
- [Свои действия, награды и условия](#свои-действия-награды-и-условия)
- [Свои цели](#свои-цели)
- [Чтение и запуск квестов](#чтение-и-запуск-квестов)
- [Связка с Talksmith Dialogue](#связка-с-talksmith-dialogue)
- [Документ квеста](#документ-квеста)
- [Хранение](#хранение)
- [Добавление языка](#добавление-языка)
- [Общее окно Studio](#общее-окно-studio)
- [Проверка в игре](#проверка-в-игре)

## Обзор

Глобальная таблица — `TalksmithQuests`. Версия лежит в `TalksmithQuests.API.Version`, формат документа — в `TalksmithQuests.Schema` (2).

```text
lua/autorun/talksmith_quests_init.lua   загрузка
lua/talksmith_quests/core/              общее: схема, проверка, действия, языки
lua/talksmith_quests/server/            хранение, выполнение, сеть, Helix, связка с Dialogue
lua/talksmith_quests/client/            Studio, журнал, HUD, эффекты
lua/talksmith_quests/studio/            окно, общее с Talksmith Dialogue
lua/talksmith_quests/languages/         добавленные языки
lua/entities/                           квестовый NPC, доска, предмет
```

Держите свой код в своём аддоне, чтобы обновление Talksmith Quests его не удалило. Аддон загружается из `autorun`, поэтому дождитесь его:

```lua
hook.Add("Initialize", "MyAddon.Quests", function()
    if not TalksmithQuests then return end
    -- здесь регистрируйте свои расширения
end)
```

## События из кода

Проще всего подключить аддон через цель **Событие**. Задайте ей ID в Studio, например `door_opened`, и сообщите о событии на сервере:

```lua
TalksmithQuests.Event(ply, "door_opened")
TalksmithQuests.Event(ply, "door_opened", "quest_id") -- только для этого квеста
```

Функция возвращает `true`, если засчитана хотя бы одна цель. То же через хук, даже если аддон может быть не установлен:

```lua
hook.Run("TalksmithQuests.TriggerEvent", ply, "door_opened")
```

Для проверки есть консольная команда `talksmith_quest_event door_opened`. Ей нужно право `test`.

## Своя экономика

Деньги DarkRP и Helix работают сами. Для другой экономики добавьте серверные хуки, они проверяются первыми:

```lua
hook.Add("TalksmithQuests.GetMoney", "MyEconomy", function(ply)
    return ply:GetMyMoney()
end)

hook.Add("TalksmithQuests.GiveMoney", "MyEconomy", function(ply, amount, run)
    ply:AddMyMoney(amount)
    return true
end)

hook.Add("TalksmithQuests.TakeMoney", "MyEconomy", function(ply, amount, run)
    if ply:GetMyMoney() < amount then return false end
    ply:AddMyMoney(-amount)
    return true
end)
```

Для наград деньгами хватает одного `GiveMoney`. Чтобы забирать и передавать деньги, нужны все три.

## Хуки

| Хук | Сторона | Аргументы | Назначение |
| --- | --- | --- | --- |
| `TalksmithQuests.Permission` | Сервер | `ply, right` | Верните `true` или `false`, чтобы самому решить вопрос доступа. Права: `edit`, `publish`, `test`, `placements` |
| `TalksmithQuests.Finished` | Сервер | `ply, runID, status` | Прохождение закончилось: `completed`, `failed`, `abandoned`, `cancelled` или `expired` |
| `TalksmithQuests.TriggerEvent` | Сервер | `ply, event, questID` | Вызовите, чтобы засчитать цель **Событие** |
| `TalksmithQuests.GetMoney`, `GiveMoney`, `TakeMoney` | Сервер | см. выше | Своя экономика |
| `TalksmithQuests.StyleChanged` | Клиент | `style` | Изменилось оформление сервера |
| `TalksmithQuests.LanguageChanged` | Клиент | `code` | Изменился язык интерфейса |

## Свои действия, награды и условия

Регистрируйте их и на сервере, и на клиенте. `run` вызывается только на сервере.

```lua
TalksmithQuests.RegisterProvider("action", "my_chat", {
    validate = function(params)
        return isstring(params.text) and #params.text <= 128
    end,
    run = function(ply, run, params, effectID)
        ply:ChatPrint(params.text)
        return true
    end,
})
```

Виды: `action` (действие), `reward` (награда) и `condition` (условие). У условия `run(ply, run, params)` возвращает `true` или `false`. В ID допустимы строчные латинские буквы, цифры, `_` и `-`.

В Studio действие появится в группе **Другое** под своим ID. Чтобы у него была форма, опишите параметры на обеих сторонах:

```lua
TalksmithQuests.FeatureActions.my_chat = {
    title = "Chat message",
    fields = {
        text = { label = "Text", type = "string", default = "Hello!", max = 128 },
    },
}
```

Типы полей: `string`, `number` и `boolean`; для чисел можно указать `min` и `max`.

`validate` получает данные из редактора, поэтому проверяйте в ней каждый параметр. Неудавшееся действие само не повторяется.

## Свои цели

Регистрируйте цель и на сервере, и на клиенте. Она появится в списке типов целей Studio вместе со своими параметрами.

```lua
TalksmithQuests.Objectives.Register("open_crate", {
    title = "Open a crate",
    event = "crate_opened",
    params = {
        crate = { label = "Crate", type = "string", default = "red", max = 32 },
    },
    match = function(params, payload, ply, questID, runID)
        return payload.crate == params.crate
    end,
})
```

Затем сообщайте о прогрессе на сервере:

```lua
TalksmithQuests.Runtime.Emit(ply, "crate_opened", { crate = "red", key = "crate_" .. ent:EntIndex() })
```

`key` обозначает один случай, чтобы он не засчитался дважды. Никогда не передавайте сюда прогресс, полученный от клиента. Если свои параметры не нужны, проще взять цель **Событие**.

## Чтение и запуск квестов

Только на сервере:

```lua
local Q = TalksmithQuests

local definition = Q.Store.Published["quest_id"]              -- опубликованный квест или nil
local available, reason = Q.Runtime.Available(ply, definition) -- может ли игрок его взять
local ok, why = Q.Runtime.Start(ply, "quest_id")               -- взять с обычными проверками
local run = Q.Progress.GetRecord(ply, "quest_id")              -- текущее прохождение или nil
```

Полученные таблицы только читайте: прогресс меняйте через цели и события. Это внутренние функции, в следующих версиях они могут измениться.

## Связка с Talksmith Dialogue

Связка работает через публичные хуки и реестр интеграций Dialogue и включается сама. Файлы Dialogue не меняются. Всё остальное в квестах работает и без Dialogue.

### Ссылки на NPC

В полях NPC выдачи, NPC сдачи и NPC целей указывается ID квестового NPC (`giver1`) либо Actor из Dialogue: `dialogue:<ID обычного диалога Actor>`. В Studio оба выбираются из списка или прицелом.

### Из квеста в диалог

- Цель `talk` засчитывается, когда разговор с Actor завершён обычным образом. Если у цели указан свой диалог, Actor на этом шаге откроет его. С `confirm` цель засчитывает только действие `quest.confirm`.
- Цель `dialogue` засчитывает выбранный ответ в выбранной реплике.
- Если NPC сдачи — Actor, готовый квест сдаётся в конце разговора с ним. Можно уточнить диалог, реплику и ответ.

### Из диалога в квест

| Действие | Параметры | Результат |
| --- | --- | --- |
| `quest.start` | `quest` | Выдаёт квест, если он доступен игроку |
| `quest.confirm` | `quest`, `objective` (необязательно) | Засчитывает цель; без ID — разговор с этим Actor |
| `quest.emit_event` | `event`, `quest` (необязательно) | Засчитывает цели **Событие** |
| `quest.turn_in` | `quest` | Сдаёт готовый квест |
| `quest.fail` | `quest` | Проваливает квест |
| `quest.offers` | нет | Закрывает разговор и открывает журнал этого NPC |

Действие Dialogue `core.emit_event` тоже засчитывает цели **Событие**.

| Условие | Когда верно |
| --- | --- |
| `quest.can_start` | Игрок может взять квест |
| `quest.not_started` | Квест не взят и ни разу не был выполнен |
| `quest.active` | Квест выполняется |
| `quest.can_turn_in` | Квест готов к сдаче |
| `quest.completed` | Квест выполнен, тестовые запуски не считаются |
| `quest.objective` | Цель с указанным ID сейчас активна |

| Переменная | Текст |
| --- | --- |
| `{quest.title:ID}` | Название квеста |
| `{quest.status:ID}` | Состояние |
| `{quest.goal:ID}` | Текущая цель с прогрессом |
| `{quest.time:ID}` | Оставшееся время |

## Документ квеста

Studio показывает квест списком шагов. В JSON это граф узлов:

```text
Start → Stage → Stage → Reward → Success
```

| Поле | Содержимое |
| --- | --- |
| `schema`, `id` | Версия формата и ID квеста |
| `meta` | Название, описание, автор, ревизия |
| `settings` | Карта, выдача и сдача, повторы, лимиты, поведение, условия доступа |
| `start` | ID первого узла |
| `nodes` | Узлы по ID: тип, цели, события и переходы `edges` |

Типы узлов: `Start`, `Stage`, `Condition`, `Choice`, `Wait`, `Dialogue`, `Action`, `Reward`, `Success`, `Fail`, `Comment`, `Group`. Studio создаёт линейные квесты, а ветвления задаются в шагах. Документ с графом, собранным вручную, сохраняется, но в Studio у него доступны только основные настройки.

Небольшой квест целиком: [`first_steps.json`](../data_static/talksmith_quests/examples/first_steps.json).

Лимиты: 48 КБ на документ, 256 квестов, 32 созданных объекта на прохождение, 256 переходов подряд. По умолчанию у игрока может быть 5 активных квестов, это меняется в **Настройки → Лимиты**.

## Хранение

Всё лежит в `garrysmod/data/talksmith/quests/v2/`:

| Путь | Содержимое |
| --- | --- |
| `drafts/<id>.json` | Черновик с ревизией |
| `published/<id>.json` | Текущая опубликованная версия |
| `published/<id>/<ревизия>.json` | Снимки публикаций |
| `deleted/<id>_<время>.json` | Квесты, удалённые в Studio |
| `players/<SteamID64>.json` | Активные прохождения и история |
| `players/<SteamID64>_helix<персонаж>.json` | То же для персонажа Helix |
| `maps/<карта>.json` | Квестовые NPC и доски |
| `access.json` | Группы доступа, лимиты, отключённые действия |
| `style.json` | Цвета, HUD, уведомления, звуки |

- Прохождение хранит свой снимок квеста, поэтому новая публикация его не ломает.
- Записанный файл перечитывается и сверяется. Предыдущая копия остаётся рядом с расширением `.bak.txt`.
- Повреждённый файл не перезаписывается молча.
- Перед внешним эффектом, например деньгами, сохраняется отметка `pending`, после него `done` или `failed`. Если сервер упал между ними, эффект не повторяется: невыданная награда безопаснее двойной. Такой случай отмечается как `effect_requires_review`.

Перед восстановлением из копии остановите сервер.

## Добавление языка

1. Скопируйте [`_example.lua`](../lua/talksmith_quests/languages/_example.lua) и назовите файл по коду языка, например `de.lua`.
2. Укажите код и название в `AddLanguage`.
3. Возьмите список текстов из [`sh_i18n.lua`](../lua/talksmith_quests/core/sh_i18n.lua) и переведите правую часть. `%s`, `%d` и `%.1f` должны идти в том же порядке.
4. Перезапустите карту. Язык появится в **Настройках**.

Файл может лежать и в вашем аддоне, в такой же папке `lua/talksmith_quests/languages/`. Непереведённое показывается на английском, а команда `talksmith_quests_language_missing de` выводит список.

В коде самого аддона пишите тексты как `Q.L("Step %s", number)` и добавляйте русский перевод в `sh_i18n.lua`. Если перевода нет, об этом скажет тест.

## Общее окно Studio

Talksmith Quests и Talksmith Dialogue делят одно окно через `TalksmithStudio`, контракт 1. Другой аддон может добавить вкладку на клиенте:

```lua
TalksmithStudio.Register("my_tool", {
    contract = 1,
    title = "My tool",
    allowed = function() return LocalPlayer():IsSuperAdmin() end,
    mount = function(parent) return vgui.Create("DPanel", parent) end,
})
TalksmithStudio.Open("my_tool")
```

`allowed` лишь не даёт открыть вкладку. Права обязательно проверяйте и на сервере.

## Проверка в игре

Список проверок в самой игре: [manual-qa.ru.md](manual-qa.ru.md).
