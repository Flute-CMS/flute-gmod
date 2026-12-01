<a href="https://flute-cms.com">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/banner-dark.png">
    <img alt="flute-gmod, плагин для Flute CMS" src=".github/banner-light.png">
  </picture>
</a>

<p align="center">
  Связывает сервер Garry's Mod с сайтом на Flute CMS. Чистый GLua, без бинарных модулей и открытых портов.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue"></a>
  <a href="https://gmod.facepunch.com"><img alt="Garry's Mod" src="https://img.shields.io/badge/Garry's%20Mod-GLua-555"></a>
</p>

<p align="center"><a href="README.md">English</a> · <b>Русский</b></p>

<p align="center">
  <img src=".github/demo.gif" width="720" alt="Привязка игрового аккаунта в профиле сайта на Flute CMS">
</p>

> На живом сервере Garry's Mod с игроками аддон ещё не запускался.

## Что умеет

- <img src=".github/icons/server-square.svg" width="18" height="18" align="top"> Передаёт сайту игроков онлайн с их группой, карту, режим и тикрейт.
- <img src=".github/icons/programming.svg" width="18" height="18" align="top"> Выполняет команды сайта: консольные команды, кик, сообщения, группы, баны, блокировки чата и голоса, деньги DarkRP и Pointshop, предметы Pointshop. На каждую уходит ответ, дважды она не выполняется.
- <img src=".github/icons/bell.svg" width="18" height="18" align="top"> Сообщает о входах, выходах, смертях, концах раундов TTT, банах ULX и FAdmin и шлёт `player.stats`.
- <img src=".github/icons/link-round.svg" width="18" height="18" align="top"> `!link КОД` привязывает Steam-аккаунт к сайту, `!login` даёт одноразовую ссылку для входа, `!balance` показывает баланс на сайте.
- <img src=".github/icons/flag.svg" width="18" height="18" align="top"> `!report` отправляет жалобу с убийствами, смертями и последними строками чата игрока.
- <img src=".github/icons/widget.svg" width="18" height="18" align="top"> `!flute` открывает меню сайта в окне Derma.

## Что нужно на сайте

| Функция плагина | Модуль сайта | Цена |
|---|---|---|
| Привязка аккаунта, ссылка для входа, баланс, меню сайта, игроки онлайн | Ядро Flute | бесплатный |
| Баны, муты и гэги | [Sentinel](https://flute-cms.com) | платный |
| Статистика игроков | [Stats](https://flute-cms.com) | бесплатный |
| Жалобы на игроков | [Reports](https://flute-cms.com) | платный |
| Выдача групп и привилегий | [GiveCore](https://flute-cms.com) | бесплатный |

## Установка

1. Скачайте `flute-gmod-addon-1.0.0.zip` из [Releases](https://github.com/Flute-CMS/flute-gmod/releases) и распакуйте в `garrysmod/addons/`. Получится `garrysmod/addons/flute_connect/`.
2. Перезапустите сервер.
3. На сайте: Админка → Серверы → ваш сервер → **GameLink** → скопируйте токен.
4. В консоли сервера:

   ```
   flute_setup "https://ваш-сайт.example" flute_srv_xxxxxxxx
   ```

   Кавычки обязательны: консоль Source считает `//` без кавычек началом комментария. Ответ `Connected to … (server #N)` значит, что всё работает, `flute_status` показывает состояние в любой момент.

## Настройки

`garrysmod/data/flute/config.json`, создаётся с умолчаниями при первом запуске. После правки выполните `flute_reload`. Что меняют в первую очередь:

| Ключ | По умолчанию | Смысл |
|---|---|---|
| `managed_groups` | `["vip"]` | группы, которые может выдавать сайт, от младшей к старшей |
| `replaceable_groups` | `["user"]` | группы, которые можно заменить управляемой; админ сохраняет свой ранг |
| `currency` | `""` | экономика, если сайт её не указал; пусто значит первая найденная: DarkRP, Pointshop, Pointshop 2 |
| `allow_raw` | `false` | выполнять консольные команды сайта; без них остаются только типовые действия |
| `allow_insecure_http` | `false` | разрешить адрес сайта с `http://` (только для сайта на этой же машине) |
| `allow_admin_groups` | `false` | разрешить сайту выдавать админ-группы |
| `commands` | `link`, `login`, `balance`, `flute`, `settings`, `report` | переименуйте команду, если она занята другим аддоном (`!menu` у ULX) |

Токен не покидает сервер: в каждом запросе id ключа и подпись, а из неподписанного ответа плагин ничего не выполняет. `flute_setup` работает только в консоли сервера.

Все ключи, действия сайта, группы, безопасность и чего пока нет: [docs/connect](docs/connect/README.ru.md).

## Ссылки

[Flute CMS](https://flute-cms.com) · [Все плагины](https://github.com/Flute-CMS) · [Полная документация](docs/connect/README.ru.md) · Лицензия: [GPL-3.0](LICENSE)
