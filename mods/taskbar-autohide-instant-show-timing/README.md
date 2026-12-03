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
3. Проверьте сборку: `powershell -File scripts\check-mod.ps1 -Path mods\taskbar-autohide-instant-show-timing\taskbar-autohide-instant-show-timing.wh.cpp`.
4. Обновите патч: `powershell -File scripts\make-patch.ps1 -Fork taskbar-autohide-instant-show-timing`, затем переустановите форк: `powershell -File scripts\install-fork.ps1 -Fork taskbar-autohide-instant-show-timing` (настройки форка сохранятся).

## Изменения форка поверх `_timing`

Всё ниже касается собственных анимаций мода (`slideFade`, `fade`, `elastic`, `bounce`, `overshoot`). Нативный `slide` по-прежнему работает через перехват `Sleep` в коде Windows.

- **Каждый кадр выравнивается через `DwmFlush`**, а не только в fade-режимах. Из цикла убран `Sleep`: в explorer.exe он работает с шагом ~15,6 мс и пропускал 1–2 кадра при 120 Гц (особенно в `slideFade`).
- **FPS ограничивается только тогда, когда `frameRate` реально ниже частоты экрана.** Частота берётся из `DwmGetCompositionTimingInfo` и меняется вместе с Fn+R и бустом DRR. Ограничивает высокоточный waitable-таймер, а сетка кадров начинается от первой композиции. При `frameRate` ≥ частоты экрана цикл держит только `DwmFlush`, без лишних ожиданий.
- **120 Гц (буст DRR) запрашиваются в самом начале `TrayUI_SlideWindow_Hook`**, до подготовительных `DwmFlush`: переключение частоты занимает несколько композиций, и раньше первые ~45 мс анимации шли на 60 Гц.
- **Панель не поднимается в TOPMOST поверх полноэкранной D3D-игры и в режиме презентации** (`SHQueryUserNotificationState`; в лог пишется, когда подъём пропущен). `QUNS_BUSY` намеренно не учитывается: Explorer выставляет его и для развёрнутых приложений без рамки, а именно для них нужна правка z-order. Обратно в NOTOPMOST панель не опускается: в обычном режиме она TOPMOST, и такое опускание ломало показ.
- **Смена дисплея не замораживает панель задач** (fork.2–3). Когда подключают или отключают монитор, меняют разрешение или частоту, Explorer несколько раз переставляет панель, причём и с `animate=true`. Раньше мод анимировал каждую перестановку, и каждый `DwmFlush` ждал перестраивающийся DWM по 0,4–2 с: поток панели задач не отвечал по несколько секунд подряд (замер 4 декабря 2026 г.: 177 из 186 снимков стека зависшего потока — в `DoCustomAnimation`). Теперь:
  - перед каждой перестановкой мод сравнивает «отпечаток» дисплеев (`GetDisplaySignature`: мониторы, их положение, разрешение и частота). Если он изменился, панель встаёт на место без анимации, ещё до любого `DwmFlush`, и следующие 2 с тоже;
  - перестановка с `animate=false` проходит в оригинал как есть;
  - все `DwmFlush` идут через `FlushComposition()`: если вызов длился дольше 100 мс, анимация заканчивается в конечной позиции, и 2 с мод не ждёт DWM.
- Разбор ложных скрытий панели: [`HIDE-LOGIC.md`](HIDE-LOGIC.md).
