# slick-window-arrangement-vsync

Форк мода [`slick-window-arrangement`](https://windhawk.net/mods/slick-window-arrangement) (автор — m417z). В Windhawk устанавливается как `local@slick-window-arrangement-vsync`, поэтому Windhawk не предлагает для него обновлений и не перезапишет правки.

- База upstream: [`ramensoftware/windhawk-mods@97ef7cd2031fef8f112ae3de6cfea173bbda0975`](https://github.com/ramensoftware/windhawk-mods/blob/97ef7cd2031fef8f112ae3de6cfea173bbda0975/mods/slick-window-arrangement.wh.cpp), версия 1.0.2. Копия лежит в `upstream.wh.cpp`.
- Правки относительно upstream: `slick-window-arrangement-vsync.patch`.

## Что изменено

- Пока без изменений кода (только шапка).

## Если автор выпустил новую версию

1. Скачайте новый `mods/slick-window-arrangement.wh.cpp` из upstream и замените им `upstream.wh.cpp`.
2. Наложите правки: `git -c core.autocrlf=false apply --3way slick-window-arrangement-vsync.patch` (при конфликте разрешите его вручную).
3. Проверьте сборку: `powershell -File scripts\check-mod.ps1 -Path mods\slick-window-arrangement-vsync\slick-window-arrangement-vsync.wh.cpp`.
4. Обновите патч: `powershell -File scripts\make-patch.ps1 -Fork slick-window-arrangement-vsync`, затем переустановите форк по `docs/INSTALL.md`.
