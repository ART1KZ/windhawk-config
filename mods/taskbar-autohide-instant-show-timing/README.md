# taskbar-autohide-instant-show-timing

Форк мода [`taskbar-autohide-instant-show`](https://windhawk.net/mods/taskbar-autohide-instant-show) (автор — Bo0ii). В Windhawk устанавливается как `local@taskbar-autohide-instant-show-timing`, поэтому Windhawk не предлагает для него обновлений и не перезапишет правки.

- База upstream: [`ramensoftware/windhawk-mods@8346ae1c33be7e1d792c7e8351455d26862a2aa0`](https://github.com/ramensoftware/windhawk-mods/blob/8346ae1c33be7e1d792c7e8351455d26862a2aa0/mods/taskbar-autohide-instant-show.wh.cpp), версия 2.2. Копия лежит в `upstream.wh.cpp`.
- Правки относительно upstream: `taskbar-autohide-instant-show-timing.patch`.

## Что изменено

- Правки пользователя `_timing`: прогресс анимации считается по реальному времени, а не по числу кадров (исправляет upstream #3894: 30–45 FPS вместо 60 из-за грубого `Sleep`); буст DRR для fade-режимов.
- Правка `_zorder`: панель поднимается в `HWND_TOPMOST`, если Explorer показал её под развёрнутым окном.

## Если автор выпустил новую версию

1. Скачайте новый `mods/taskbar-autohide-instant-show.wh.cpp` из upstream и замените им `upstream.wh.cpp`.
2. Наложите правки: `git -c core.autocrlf=false apply --3way taskbar-autohide-instant-show-timing.patch` (при конфликте разрешите его вручную).
3. Проверьте сборку: `powershell -File scripts\check-mod.ps1 -Path mods$1$1.wh.cpp`.
4. Обновите патч: `powershell -File scripts\make-patch.ps1 -Fork taskbar-autohide-instant-show-timing`, затем переустановите форк по `docs/INSTALL.md`.
