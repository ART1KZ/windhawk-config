# windows-animations-drr

Форк мода [`windows-animations`](https://windhawk.net/mods/windows-animations) (автор — ReDrag). В Windhawk устанавливается как `local@windows-animations-drr`, поэтому Windhawk не предлагает для него обновлений и не перезапишет правки.

- База upstream: [`ramensoftware/windhawk-mods@b54d0b4fdde083aa1d4e4e708a17153288a2e114`](https://github.com/ramensoftware/windhawk-mods/blob/b54d0b4fdde083aa1d4e4e708a17153288a2e114/mods/windows-animations.wh.cpp), версия 1.3.7. Копия лежит в `upstream.wh.cpp`.
- Правки относительно upstream: `windows-animations-drr.patch`.

## Что изменено

- Правки пользователя `_drr`: при динамической частоте обновления (DRR) анимации запрашивают буст compositor clock до реальной частоты панели (120 Гц) и идут по его тикам, а не по заниженной до 60 Гц частоте из `EnumDisplaySettings`.

## Если автор выпустил новую версию

1. Скачайте новый `mods/windows-animations.wh.cpp` из upstream и замените им `upstream.wh.cpp`.
2. Наложите правки: `git -c core.autocrlf=false apply --3way windows-animations-drr.patch` (при конфликте разрешите его вручную).
3. Проверьте сборку: `powershell -File scripts\check-mod.ps1 -Path mods$1$1.wh.cpp`.
4. Обновите патч: `powershell -File scripts\make-patch.ps1 -Fork windows-animations-drr`, затем переустановите форк по `docs/INSTALL.md`.
