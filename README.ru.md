# Talksmith Quests

[English](README.md) | **Русский**

**[Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3863252702)** · **[Документация](https://ramzkeks.github.io/talksmith-docs/ru/quests)** · **[Быстрый старт](https://ramzkeks.github.io/talksmith-docs/ru/quests/getting-started/quick-start)** · **[Talksmith Dialogue](https://github.com/Ramzkeks/talksmith_dialogue)**

### Продвинутая система квестов для Garry's Mod

Создавайте квесты с шагами, ветвлениями, врагами, транспортом и наградами прямо в игре, без кода на Lua.

![Garry's Mod](https://img.shields.io/badge/Garry's%20Mod-Addon-4B69FF?style=flat-square)
![Talksmith Quests Studio](https://img.shields.io/badge/Visual-Talksmith%20Quests%20Studio-35B8C5?style=flat-square)
![Языки](https://img.shields.io/badge/Interface-English%20%7C%20Russian-E7A93B?style=flat-square)
![Версия](https://img.shields.io/badge/Version-0.3.0-1F252B?style=flat-square)
[![Лицензия MIT](https://img.shields.io/badge/License-MIT-1F252B?style=flat-square)](licenses/LICENSE)

---

<p align="center">
  <a href="screenshots/fight.jpg"><img src="screenshots/fight.jpg" alt="Цель «бой»: игрок и двое врагов в переулке" width="100%"></a>
</p>

## Что такое Talksmith Quests

Talksmith Quests — готовая система квестов для серверов Garry's Mod: редактор внутри игры для авторов, а для игроков журнал, трекер задания и метки в мире.

В одном квесте можно объединить:

- шаги с одной или несколькими целями сразу;
- 17 типов целей: от разговора с NPC до сопровождения, обороны и PvP;
- 36 действий: создание NPC и транспорта, камера, музыка, перемещение игрока и другие;
- ветвления: по условию, случайно или к выбранному шагу;
- награды: здоровье, броня, оружие, патроны, деньги, предметы Helix и серверные команды;
- условия доступа: пройденные квесты, профессии, фракции, перерывы между повторами и лимит времени;
- квестовых NPC и доски заданий на карте.

Аддон работает самостоятельно. **Sandbox, DarkRP и Helix** поддерживаются сразу (в Sandbox деньги берутся из nMoney2), а вместе с [Talksmith Dialogue](https://github.com/Ramzkeks/talksmith_dialogue) квесты и диалоги могут ссылаться друг на друга.

## Скриншоты

<p align="center">
  <a href="screenshots/quest-giver.jpg"><img src="screenshots/quest-giver.jpg" alt="Квестовый NPC с именем и меткой квеста" width="49%"></a>
  <a href="screenshots/quest-offer.jpg"><img src="screenshots/quest-offer.jpg" alt="Журнал с предложением квеста и наградой" width="49%"></a>
</p>

<p align="center">
  <a href="screenshots/drive.jpg"><img src="screenshots/drive.jpg" alt="Метка показывает дорогу к складу" width="49%"></a>
  <a href="screenshots/collect.jpg"><img src="screenshots/collect.jpg" alt="Сбор посылок на складе" width="49%"></a>
</p>

<p align="center">
  <a href="screenshots/quest-board.jpg"><img src="screenshots/quest-board.jpg" alt="Доска заданий в полицейском участке" width="49%"></a>
  <a href="screenshots/escort.jpg"><img src="screenshots/escort.jpg" alt="Сопровождение свидетеля до отеля" width="49%"></a>
</p>

<p align="center">
  <a href="screenshots/quest-completed.jpg"><img src="screenshots/quest-completed.jpg" alt="Уведомление о выполненном квесте с наградой" width="100%"></a>
</p>

Скриншоты сделаны на карте RP_SouthSide. Карта, машина и модели персонажей в аддон не входят.

## Главные возможности

| Возможность | Что она даёт |
| --- | --- |
| Редактор в игре | Создавайте, проверяйте, тестируйте и публикуйте квесты, не выходя с сервера |
| Цели по шагам | Несколько целей в шаге: выполнить все, любую или заданное количество |
| Точки на карте | Место указывается прицелом или своей позицией, координаты вводить не нужно |
| Объекты квеста | Созданные NPC, предметы и транспорт принадлежат прохождению одного игрока и убираются после него |
| Безопасный тест | Пройдите черновик сами до публикации, награды за квест при этом не выдаются |
| Готовые примеры | Патруль, сбор припасов, две волны, оборона, ежедневное задание и поручение от NPC |
| Журнал и HUD | Доступные, активные и завершённые квесты, трекер, метки и уведомления со звуком |
| Оформление сервера | Цвета, сторона и размер HUD, уведомления и звуки для всех игроков |
| Несколько редакторов | Сохранение или публикация устаревшей копии не затирает чужие правки молча |
| Отдельные права | Правка, публикация, тест и расстановка NPC разрешаются по отдельности |

## Установка

Проще всего подписаться в [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3863252702). Для сервера добавьте аддон в его коллекцию Workshop и полностью перезапустите сервер.

Можно установить и вручную: склонируйте репозиторий в `garrysmod/addons` и перезапустите сервер.

```text
cd garrysmod/addons
git clone https://github.com/Ramzkeks/talksmith_quests.git
```

Зайдите как `superadmin` и откройте **Q-меню → Utilities → Talksmith Quests → Talksmith Quests Studio**. Дальше поможет [быстрый старт](https://ramzkeks.github.io/talksmith-docs/ru/quests/getting-started/quick-start).

## Документация

Документация лежит на [сайте Talksmith](https://ramzkeks.github.io/talksmith-docs/ru/quests), на русском и английском.

| Тема | Страницы |
| --- | --- |
| Начало | [Установка](https://ramzkeks.github.io/talksmith-docs/ru/quests/getting-started/installation), [Быстрый старт](https://ramzkeks.github.io/talksmith-docs/ru/quests/getting-started/quick-start) |
| Редактор | [Talksmith Quests Studio](https://ramzkeks.github.io/talksmith-docs/ru/quests/studio) |
| Сборка квеста | [Цели](https://ramzkeks.github.io/talksmith-docs/ru/quests/building/goals), [Действия](https://ramzkeks.github.io/talksmith-docs/ru/quests/building/actions), [Примеры](https://ramzkeks.github.io/talksmith-docs/ru/quests/building/examples) |
| Интеграции | [DarkRP и Helix](https://ramzkeks.github.io/talksmith-docs/ru/quests/integrations/game-modes), [Talksmith Dialogue](https://ramzkeks.github.io/talksmith-docs/ru/quests/integrations/dialogue) |
| Lua | [Разработчикам](https://ramzkeks.github.io/talksmith-docs/ru/quests/developers/overview) |
| Помощь | [Команды](https://ramzkeks.github.io/talksmith-docs/ru/quests/reference/commands), [Права](https://ramzkeks.github.io/talksmith-docs/ru/quests/reference/permissions), [Частые вопросы](https://ramzkeks.github.io/talksmith-docs/ru/quests/reference/faq) |

Нашли ошибку? Создайте [issue](https://github.com/Ramzkeks/talksmith_quests/issues): шаги для повторения, ошибки из консоли или лога сервера, карта и режим игры.

## Лицензия

Talksmith Quests распространяется с открытым исходным кодом по [лицензии MIT](licenses/LICENSE). Его можно использовать, менять и распространять, в том числе в коммерческих проектах, соблюдая условия лицензии.

У сторонних файлов в комплекте свои лицензии:

- шрифты Manrope: [SIL Open Font License 1.1](licenses/OFL.txt);
- иконки Phosphor: [MIT License](licenses/PHOSPHOR_LICENSE.txt).
