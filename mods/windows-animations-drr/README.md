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

## Изменения форка поверх `_drr`

- **Кадры по compositor clock везде, где это безопасно.** CPU-путь и layered-GPU-путь ждут тик compositor clock, который синхронизирован с vblank, а не свободный таймер (тот дрейфует относительно кадров DWM: время от времени кадр двоится или пропадает). Composition swap chain оставлен на собственном DXGI-ожидании: дополнительное ожидание тика сдвинуло бы каждый кадр ещё на один vblank.
- **Работает и с фиксированной частотой.** Без DRR частота берётся из текущего режима монитора: часы всё равно выравнивают кадры по vblank, буст не запрашивается.
- **120 Гц отпускаются с задержкой 250 мс** (threadpool-таймер, который перевзводится при каждой новой анимации). Серия анимаций, например Win+D или несколько сворачиваний подряд, не дёргает панель между 60 и 120 Гц. При выгрузке мода таймер гасится, а все оставшиеся бусты отпускаются.
- **Частота кешируется на 2 с для каждого монитора**: `QueryDisplayConfig` больше не вызывается на каждую анимацию, а переключение Fn+R подхватывается за 2 с.
- **Таймаут ожидания тика — около двух кадров** (`max(10, 2000 / Гц)` мс) вместо фиксированных 34 мс.
- `DXGIDisableVBlankVirtualization` **не используется**: он действует на весь процесс и не отменяется, а мод загружается во все программы. Поэтому при DRR composition-путь остаётся на 60 Гц. Это ограничение Windows. Если нужно 120 Гц во всех анимациях, на зарядке ставьте фиксированные 120 Гц.
