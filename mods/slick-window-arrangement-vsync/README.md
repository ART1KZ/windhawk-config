# slick-window-arrangement-vsync

Форк мода [`slick-window-arrangement`](https://windhawk.net/mods/slick-window-arrangement) (автор — m417z). В Windhawk устанавливается как `local@slick-window-arrangement-vsync`, поэтому Windhawk не предлагает для него обновлений и не перезапишет правки.

- База upstream: [`ramensoftware/windhawk-mods@97ef7cd2031fef8f112ae3de6cfea173bbda0975`](https://github.com/ramensoftware/windhawk-mods/blob/97ef7cd2031fef8f112ae3de6cfea173bbda0975/mods/slick-window-arrangement.wh.cpp), версия 1.0.2. Копия лежит в `upstream.wh.cpp`.
- Правки относительно upstream: `slick-window-arrangement-vsync.patch`.

## Что изменено

- **Кадры по композиции вместо таймера 10 мс.** Отдельный поток ждёт каждый кадр DWM (compositor clock, запасной вариант `DwmFlush`) и посылает окну сообщение «следующий кадр». Окно двигается в своём потоке, поэтому UI приложения никогда не блокируется. При 120 Гц окно скользит со 120 кадрами в секунду, а не с ~64 неровными тиками таймера. При DRR на время скольжения запрашивается буст до реальной частоты.
- **Физика по реальному времени (QPC).** Оригинал считал, что каждый тик длится ровно 15,6 мс, поэтому при неровных тиках скольжение ускорялось и дёргалось. Затухание пересчитано в непрерывную форму с той же длиной скольжения, что у оригинала, и тем же пределом 0,78 с. Значение `SlidingAnimationSlowdown` теперь действительно ограничено диапазоном 1–99: в оригинале ограничение считалось, но не применялось.
- **Запасной путь — прежний таймер**, но уже с физикой по времени: он включается, если поток кадров не удалось запустить.
- **Безопасная выгрузка:** поток держит ссылку на DLL мода до своего завершения (`FreeLibraryAndExitThread`), а `Wh_ModUninit` дожидается всех таких потоков.
- **Не загружается в службы пункта управления MECHREVO** (`GCUService.exe`, `GCUBridge.exe`). Оригинальный Slick завис там при выгрузке: `Wh_ModUninit` ждал ответа от окна процесса, который не отвечал. Перетаскивать в этих процессах всё равно нечего (с `1.0.2-fork.2`).

## Если автор выпустил новую версию

1. Скачайте новый `mods/slick-window-arrangement.wh.cpp` из upstream и замените им `upstream.wh.cpp`.
2. Наложите правки: `git -c core.autocrlf=false apply --3way slick-window-arrangement-vsync.patch` (при конфликте разрешите его вручную).
3. Проверьте сборку: `powershell -File scripts\check-mod.ps1 -Path mods\slick-window-arrangement-vsync\slick-window-arrangement-vsync.wh.cpp`.
4. Обновите патч: `powershell -File scripts\make-patch.ps1 -Fork slick-window-arrangement-vsync`, затем переустановите форк: `powershell -File scripts\install-fork.ps1 -Fork slick-window-arrangement-vsync` (настройки форка сохранятся).
