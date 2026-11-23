# Установка форков и настройки

Форки лежат в `mods/<id>/<id>.wh.cpp`. В Windhawk каждый устанавливается как отдельный локальный мод `local@<id>`: Windhawk не предлагает для него обновлений, поэтому кнопка «Обновить» не сотрёт правки.

| Оригинал | Форк | Что исправлено |
|---|---|---|
| `windows-animations` | `windows-animations-drr` | ваши правки `_drr` + кадры CPU-пути по compositor clock, отложенное отпускание 120 Гц |
| `taskbar-autohide-instant-show` | `taskbar-autohide-instant-show-timing` | ваши правки `_timing`/`_zorder` + кадры по `DwmFlush` без `Sleep`, ранний буст |
| `slick-window-arrangement` | `slick-window-arrangement-vsync` | скольжение окон по кадрам композиции и реальному времени |
| `taskbar-dock-animation` | `taskbar-dock-animation-precise` | время кадра без округления до миллисекунд |

Подробности — в `mods/<id>/README.md`.

## 1. Установка одного форка

Ставьте форки **по одному** и проверяйте каждый: так сразу видно, какой из них что изменил.

1. **Выключите оригинал** в Windhawk (переключатель у мода), но не удаляйте его. Иначе оригинал и форк будут перехватывать одно и то же одновременно. Пока оригинал установлен, Windhawk продолжит сообщать о новых версиях автора.
2. В Windhawk нажмите «Создать новый мод» (*Create a New Mod*). Откроется редактор с шаблоном.
3. Замените весь текст шаблона содержимым `mods/<id>/<id>.wh.cpp` из этого репозитория.
4. Нажмите «Скомпилировать мод» (*Compile Mod*, Ctrl+B). Мод появится в списке как `local@<id>` и сразу включится.
5. Выйдите из режима редактирования (*Exit editing mode*).
6. Перенесите настройки оригинала (появится запрос UAC):

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\copy-mod-settings.ps1 -From windows-animations -To local@windows-animations-drr
   ```

   Сначала можно посмотреть, что будет скопировано: добавьте `-DryRun`.
7. Выключите и снова включите форк, чтобы он перечитал настройки.

## 2. Рекомендованные настройки

Источник — исследование в `docs/research/windhawk_mods.md`, раздел 5.

- **Частота экрана:** на зарядке ставьте фиксированные 120 Гц. При динамической частоте Windows ограничивает DXGI-отрисовку 60 Гц, и GPU-анимации windows-animations упираются в 60 FPS. Обойти это в моде безопасно нельзя.
- **taskbar-auto-hide-when-maximized:** `foregroundWindowOnly=1` вместе с `mode=maximized`. Почему так — в `mods/taskbar-autohide-instant-show-timing/HIDE-LOGIC.md`.
- **instant-show (форк):** `hideDelay` 250–400 мс вместо 1, `frameRate=120`.
- **taskbar-dock-animation (форк):** `LerpSpeed=60` вместо 36.
- **file-explorer-content-animation:** `fade=0` (известный глюк при первом открытии Проводника).
- **Плавная прокрутка в Проводнике:** оставьте её только в одном моде — либо `gpu-accelerated-explorer-view` (`smoothScrolling`), либо `smooth-scroll-win32`.
- **windows-animations (форк):** если сворачивание или закрытие кажется рваным, попробуйте эффект полегче вместо `ink_splash`/`perlin` и сравните `gpu_acceleration=0` и 1.

## 3. Как проверять

1. Сначала с фиксированными 120 Гц, потом с динамической частотой.
2. После каждого шага: свернуть и развернуть окно, закрыть окно, Win+Tab, бросить окно, навести курсор на панель задач, дождаться её появления и скрытия, полистать Проводник.
3. Если стало хуже, выключите форк и включите оригинал: оригинал остаётся установленным.

## 4. После любых изменений — бэкап

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\backup.ps1 -Commit
git push
```

## 5. Когда автор выпустил новую версию

Windhawk покажет обновление у **выключенного оригинала**. Не нажимайте «Обновить» у форка, у него этой кнопки и нет. Порядок переноса правок описан в `mods/<id>/README.md` («Если автор выпустил новую версию»).
