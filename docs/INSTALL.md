# Установка форков и настройки

Форки лежат в `mods/<id>/<id>.wh.cpp`. В Windhawk каждый устанавливается как отдельный локальный мод `local@<id>`: Windhawk не предлагает для него обновлений, поэтому кнопка «Обновить» не сотрёт правки.

| Оригинал | Форк | Что исправлено |
|---|---|---|
| `windows-animations` | `windows-animations-drr` | ваши правки `_drr` + кадры CPU-пути по compositor clock, отложенное отпускание 120 Гц |
| `taskbar-autohide-instant-show` | `taskbar-autohide-instant-show-timing` | ваши правки `_timing`/`_zorder` + кадры по `DwmFlush` без `Sleep`, ранний буст |
| `slick-window-arrangement` | `slick-window-arrangement-vsync` | скольжение окон по кадрам композиции и реальному времени |
| `taskbar-dock-animation` | `taskbar-dock-animation-precise` | время кадра без округления до миллисекунд |
| `taskbar-auto-hide-when-maximized` | `taskbar-auto-hide-when-maximized-fg` | в режиме «только активное окно» список Alt+Tab, панель, «Пуск» и поиск не переключают состояние панели |

Подробности — в `mods/<id>/README.md`.

## 1. Установка (основной путь)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\install-fork.ps1 -Fork taskbar-autohide-instant-show-timing -DryRun
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\install-fork.ps1 -Fork taskbar-autohide-instant-show-timing
```

`install-fork.ps1` делает то же, что редактор Windhawk при компиляции локального мода. Порядок:

1. Собирает DLL компилятором Windhawk. Если сборка не прошла, ничего не меняется и UAC не спрашивается.
2. Запрашивает UAC и выключает оригинал.
3. Записывает форк выключенным и копирует DLL и исходник.
4. Переносит настройки оригинала: только при первой установке или с ключом `-CopySettings`.
5. Включает форк.

Если что-то пошло не так, оригиналу возвращается прежнее состояние, а форк остаётся выключенным. Можно ставить несколько форков сразу, через запятую: `-Fork a,b`. Пробный запуск (`-DryRun`) показывает, что будет записано.

**Обновление форка** (например, после правок или переноса на новую версию автора): запустите ту же команду ещё раз. DLL пересоберётся, а настройки форка сохранятся.

## 2. Установка вручную через Windhawk (запасной путь)

1. **Выключите оригинал** переключателем у мода, но не удаляйте его.
2. Нажмите «Создать новую модификацию» и замените весь текст шаблона содержимым `mods/<id>/<id>.wh.cpp`.
3. Перед компиляцией снимите галочку «Включить модификацию», чтобы форк не запустился с настройками по умолчанию.
4. Нажмите «Скомпилировать модификацию», затем «Выйти из режима редактирования» (*Exit Editing Mode*). В списке форк появится под своим именем «… (fork)» с пометкой «отредактирована локально». ID `local@<id>` видно на странице модификации.
5. Перенесите настройки (UAC):

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\copy-mod-settings.ps1 -From windows-animations -To local@windows-animations-drr
   ```

6. Включите форк.

**Обновлять вручную** нужно через «Редактировать» у установленного форка: вставьте новый текст и нажмите «Скомпилировать модификацию». Настройки сохранятся. «Создать новую модификацию» с тем же ID Windhawk отклонит. Если удалить форк, удалятся и его настройки.

## 3. Рекомендованные настройки

- **Частота экрана:** на зарядке ставьте фиксированные 120 Гц. При динамической частоте Windows держит DXGI-цепочки на 60 Гц, и анимации windows-animations, которые идут через composition swap chain (видеокарта), упираются в 60 FPS. CPU-путь форк при этом ускоряет до 120 Гц. Если важна плавность именно при динамической частоте, попробуйте `gpu_acceleration=0`.
- **taskbar-auto-hide-when-maximized (форк `-fg`):** `mode=intersected`, `foregroundWindowOnly=1`. Панель прячется, только если активное окно развёрнуто или заходит на неё. Подробности и разбор других сочетаний — в `mods/taskbar-autohide-instant-show-timing/HIDE-LOGIC.md`.
- **instant-show (форк):** `hideDelay` 250–400 мс вместо 1 (тоже из HIDE-LOGIC), `frameRate=120`.
- **taskbar-dock-animation (форк):** `LerpSpeed=60` вместо 36 (исследование, раздел 5).
- **file-explorer-content-animation:** `fade=0` (известный глюк при первом открытии Проводника).
- **Плавная прокрутка в Проводнике:** оставьте её только в одном моде — либо `gpu-accelerated-explorer-view` (`smoothScrolling`), либо `smooth-scroll-win32`.
- **Консольные программы исключены из Windhawk целиком.** Моды с `@include *` (windows-animations, slick, dark-menus, modernize-folder-picker-dialog, explorer-details-better-file-sizes) грузились в каждый `git`, `bash`, `python`, `conhost` вместе с d3d11, dcomp, dxgi, d2d1 и dwrite, хотя окон у этих программ нет. Агенты запускают их десятками в секунду (замер 24 ноября 2026 г.: 357 новых процессов за 32 с), и это отнимало процессор у анимаций. Список лежит в `HKLM\SOFTWARE\Windhawk\Engine\Settings`, значение `Exclude` (в интерфейсе: «Настройки → Дополнительно → Список исключений процессов»), попадает в бэкап и вступает в силу после перезапуска службы Windhawk: `C:\Program Files\Git\*`, `conhost.exe`, `python.exe`, `python3.exe`, `node.exe`, `rtk.exe`, `rg.exe`, `fnm.exe`, `wsl.exe`, `wslhost.exe`, `powershell.exe`, `pwsh.exe`, `cmd.exe`, `uv.exe`, `*\claude-code\*\claude.exe`. Результат: запуск `git --version` 103 → ~50 мс, `whoami` 53 → 13 мс. Цена: у старых консольных окон (`conhost`) нет анимаций и тёмных меню; Windows Terminal это не затрагивает. Те же программы добавлены в `[UnloadDll]` файла `C:\Program Files\MacType\MacType.ini` — он в бэкап не входит.
- **windows-animations (форк), набор с 24 ноября 2026 г.:** `minimize_restore.effect_style=genie`, `minimize_restore.duration_ms=240`, `minimize_restore.launch_animation=0`, `close.close_animation=0`. Сворачивание и разворачивание втягиваются в панель задач за 240 мс; открытие и закрытие окон — системные, без эффектов мода. Прежний набор (`ink_splash` 320 мс, запуск включён, закрытие `perlin`) на тёмных окнах выглядел как чёрная клякса.
- **После перезапуска службы Windhawk перезапускайте Chromium- и Electron-программы** (Edge, Discord, Claude, ChatGPT, VS Code и т. п.) из «Пуска» или с панели задач. Windhawk 1.7.3 загружает в них моды только при запуске, через родительский процесс с движком (Проводник). В уже запущенные программы этого типа движок не попадает: 32-битная служба может выделить в 64-битном процессе память только ниже 4 ГБ, а такие программы резервируют эту область целиком (`VirtualAllocEx` → `ERROR_NOT_ENOUGH_MEMORY`). Службу перезапускают изменение списка исключений, `restore.ps1` и обновление Windhawk. По той же причине программа, запущенная из терминала из списка исключений, остаётся без модов. Разбор — в `docs/research/chromium-injection.md`. Steam (`steamwebhelper`) и Happ без модов намеренно: Steam стоит во встроенном списке игр Windhawk, Happ — в нашем списке исключений.
- **windows-11-file-explorer-styler выключен** (тема LiquidGlass с `acrylicblur`): окно Проводника при открытии на мгновение становилось чёрным. Остальные стайлеры включены.

## 4. Как проверять

1. Сначала с фиксированными 120 Гц, потом с динамической частотой.
2. После каждого шага: свернуть и развернуть окно, закрыть окно, Win+Tab, бросить окно, навести курсор на панель задач, дождаться её появления и скрытия, полистать Проводник.
3. Если стало хуже, выключите форк и включите оригинал.
4. Если в какой-то программе нет анимаций, посмотрите, в каких окнах не загружен движок или мод и почему. Скрипт ничего не меняет и выходит с кодом 1, если какую-то программу нужно перезапустить:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check-injection.ps1
```

## 5. После любых изменений — бэкап

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\backup.ps1 -Commit
```

```powershell
git push
```

## 6. Когда автор выпустил новую версию

Windhawk покажет обновление у **выключенного оригинала**. Нажимать «Обновить» у оригинала можно. Но тогда запасной вариант «включить оригинал обратно» превратится в чистую версию автора, уже без ваших правок `_drr`/`_timing`: они живут только в форке. Перенос правок на новую версию описан в `mods/<id>/README.md` («Если автор выпустил новую версию»). После переноса запустите `install-fork.ps1` ещё раз.
