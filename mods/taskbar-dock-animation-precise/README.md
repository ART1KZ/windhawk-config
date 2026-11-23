# taskbar-dock-animation-precise

Форк мода [`taskbar-dock-animation`](https://windhawk.net/mods/taskbar-dock-animation) (автор — Ph0en1x-dev). В Windhawk устанавливается как `local@taskbar-dock-animation-precise`, поэтому Windhawk не предлагает для него обновлений и не перезапишет правки.

- База upstream: [`ramensoftware/windhawk-mods@d23ad55f18703e56934a130555304dbdb78b4dee`](https://github.com/ramensoftware/windhawk-mods/blob/d23ad55f18703e56934a130555304dbdb78b4dee/mods/taskbar-dock-animation.wh.cpp), версия 1.9.2. Копия лежит в `upstream.wh.cpp`.
- Правки относительно upstream: `taskbar-dock-animation-precise.patch`.

## Что изменено

- **Время кадра в дробных миллисекундах.** Раньше оно обрезалось до целых, и при 120 Гц шаг прыгал 8/9 мс, отчего увеличение значков шло неровно. Кадры по-прежнему приходят из XAML `CompositionTarget::Rendering`, а этот путь уже синхронизирован с экраном.

## Если автор выпустил новую версию

1. Скачайте новый `mods/taskbar-dock-animation.wh.cpp` из upstream и замените им `upstream.wh.cpp`.
2. Наложите правки: `git -c core.autocrlf=false apply --3way taskbar-dock-animation-precise.patch` (при конфликте разрешите его вручную).
3. Проверьте сборку: `powershell -File scripts\check-mod.ps1 -Path mods\taskbar-dock-animation-precise\taskbar-dock-animation-precise.wh.cpp`.
4. Обновите патч: `powershell -File scripts\make-patch.ps1 -Fork taskbar-dock-animation-precise`, затем переустановите форк: `powershell -File scripts\install-fork.ps1 -Fork taskbar-dock-animation-precise` (настройки форка сохранятся).
