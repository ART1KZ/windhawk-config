# Windhawk config: бэкап, восстановление и плавные анимации — план реализации

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Приватный репозиторий `ART1KZ/windhawk-config`, в котором лежат форки модов пользователя (на 120 Гц и под DRR анимации идут по реальным кадрам экрана) и штатный бэкап/восстановление всего Windhawk.

**Architecture:** Используем только штатные средства. Бэкап: `reg export HKLM\SOFTWARE\Windhawk` плюс копия `%ProgramData%\Windhawk`. Восстановление: остановить Windhawk, `reg import`, вернуть файлы, проверить целостность. Исправленные моды становятся форками `local@…`: исходник и патч к upstream лежат в `mods/<fork-id>/`. Собирает и устанавливает форки сам Windhawk в своём редакторе. Агент проверяет компиляцию через `clang++ -fsyntax-only` из комплекта Windhawk.

**Tech Stack:** Windows PowerShell 5.1 (скрипты и тесты-скрипты без Pester, установлен только 3.4), C++23 / clang 20 из `C:\Program Files\Windhawk\Compiler`, git, GitHub CLI (`gh`, авторизован как ART1KZ).

**Spec:** `docs/superpowers/specs/2026-11-23-windhawk-config-design.md`

## Global Constraints

- Windhawk 1.7.3 stable, `Portable=0`, `AppDataPath=%ProgramData%\Windhawk`, `RegistryKey=HKLM\SOFTWARE\Windhawk`, служба `Windhawk`.
- Агент работает без прав администратора. Запись в HKLM и `%ProgramData%\Windhawk` выполняет скрипт, запущенный через UAC (подтверждает пользователь), либо сам пользователь в UI Windhawk.
- В репозиторий не попадают имя пользователя, имя ПК и SID (`S-1-5-21-…`). Скрипты берут их из `$env:USERNAME` и `$env:COMPUTERNAME` во время запуска и никогда не записывают в файлы. В документации путь к репозиторию пишется как `%USERPROFILE%\windhawk-config`.
- ID форков: `windows-animations-drr`, `taskbar-autohide-instant-show-timing`, `slick-window-arrangement-vsync`, `taskbar-dock-animation-precise`. В Windhawk они становятся `local@<id>`. `@version` = версия upstream + `-fork.1` (например `1.3.7-fork.1`).
- Базовые коммиты upstream (`ramensoftware/windhawk-mods`):
  - `windows-animations`: `b54d0b4fdde083aa1d4e4e708a17153288a2e114`;
  - `taskbar-autohide-instant-show`: `8346ae1c33be7e1d792c7e8351455d26862a2aa0`;
  - slick и dock: последний коммит в `main`, затрагивающий файл мода (локальная копия совпадает с `main` побайтно).
- Флаги компиляции, как у Windhawk: `-std=c++23 -O2 -DUNICODE -D_UNICODE -DWINVER=0x0A00 -D_WIN32_WINNT=0x0A00 -D_WIN32_IE=0x0A00 -DNTDDI_VERSION=0x0A000008 -D__USE_MINGW_ANSI_STDIO=0 -DWH_MOD -DWH_MOD_ID=L"<id>" -DWH_MOD_VERSION=L"<ver>" -x c++ -include windhawk_api.h -target x86_64-w64-mingw32`, cwd = `C:\Program Files\Windhawk\Compiler`. Если в моде нет `@architecture`, проверяем ещё и `i686-w64-mingw32`.
- Тексты для пользователя (README, инструкции) пишутся на русском.

## Review Focus

1. Restore запущен при работающем Windhawk: DLL заблокированы, а работающий движок может перезаписать настройки. Ожидается, что скрипт сам остановит службу и процессы `windhawk.exe`, а если не смог — откажется продолжать.
2. В `.reg` (UTF-16LE) настройки мода содержат путь с именем пользователя. Ожидается, что проверка на личные данные читает UTF-16, находит совпадение и останавливает коммит со списком строк.
3. После восстановления `LibraryFileName` мода указывает на отсутствующую DLL. Ожидается, что проверка целостности падает и перечисляет ID модов.
4. Частота меняется посреди сессии (Fn+R 60↔120, сеть↔батарея). Ожидается, что форки берут период кадра у compositor clock при каждой анимации или из кеша, который сбрасывается по `WM_DISPLAYCHANGE` и не живёт дольше 2 с, а не хранят его вечно.
5. Процесс без `dcomp.dll` или сборка Windows без экспортов `DCompositionBoostCompositorClock`/`DCompositionWaitForCompositorClock`. Ожидается тихий откат на `DwmFlush`/таймер без падения (`GetProcAddress` проверяется на null).

---

### Task 1: Каркас репозитория и бэкап

**Files:**
- Create: `README.md`, `.gitignore`, `.gitattributes`
- Create: `scripts/Windhawk.Common.ps1`, `scripts/backup.ps1`
- Create: `tests/backup.Tests.ps1`, `tests/run-all.ps1`
- Create: `docs/research/windhawk_mods.md` (копия заметок исследования)

**Interfaces:**
- Produces (`scripts/Windhawk.Common.ps1`, подключается через dot-source):
  - `Get-WindhawkPaths` → `[pscustomobject]@{ AppData; RegistryKey='HKLM\SOFTWARE\Windhawk'; InstallDir }`. Значения читаются из `C:\Program Files\Windhawk\windhawk.ini`, `%ProgramData%` раскрывается.
  - `Find-PersonalData -Path <string[]>` → `[pscustomobject[]]` с полями `File`, `Line`, `Match`. Ищет `$env:USERNAME`, `$env:COMPUTERNAME` и `S-1-5-21-\d+-\d+-\d+`. Файлы `.reg` читает как UTF-16LE, остальные как UTF-8.
  - `Get-ModLibraryMap -RegFile <string>` → `hashtable` вида modId → LibraryFileName, разбирается из выгрузки `.reg`.
- Produces (`scripts/backup.ps1`): параметры `-Destination <string>` (по умолчанию `<repo>\backup`) и `-Commit` (switch). Результат: `backup\windhawk.reg`, `backup\ModsSource\`, `backup\Engine\Mods\{32,64}\`, `backup\Engine\ModsWritable\`, `backup\EditorWorkspace\`, `backup\windhawk.ini`. Если `Find-PersonalData` что-то нашёл, скрипт выходит с кодом 2 и ничего не коммитит.

- [ ] **Step 1:** `git init -b main` в `%USERPROFILE%\windhawk-config`. `.gitattributes`: `*.reg binary`, `*.dll binary`. `.gitignore`: `Engine/Symbols/`, `userprofile.json`, `*.tmp`. Скопировать `research_notes/.../windhawk_mods.md` в `docs/research/`.
- [ ] **Step 2: тест.** `tests/backup.Tests.ps1`:
  - запускает `backup.ps1 -Destination $tmp`;
  - проверяет, что `windhawk.reg` существует и начинается с BOM `FF FE`;
  - проверяет, что для каждого значения из `Get-ModLibraryMap "$tmp\windhawk.reg"` есть файл `$tmp\Engine\Mods\64\<LibraryFileName>`;
  - проверяет, что `Find-PersonalData` на синтетическом UTF-16LE-файле со строкой `C:\Users\$env:USERNAME\x` возвращает 1 совпадение.

  `tests/run-all.ps1` запускает все `*.Tests.ps1` и выходит с кодом ≠ 0 при первом исключении.
- [ ] **Step 3:** `powershell -NoProfile -File tests/run-all.ps1` → FAIL (`backup.ps1` не найден).
- [ ] **Step 4:** реализовать `Windhawk.Common.ps1` и `backup.ps1`. Реестр выгружать через `reg.exe export <key> <file> /y`, файлы копировать через `robocopy /MIR /R:1 /W:1` (коды 0–7 означают успех). Администратор не нужен.
- [ ] **Step 5:** `tests/run-all.ps1` → PASS.
- [ ] **Step 6:** запустить `backup.ps1` в `<repo>\backup`. Если сработала проверка на личные данные, показать найденные строки пользователю и не коммитить. Иначе закоммитить: `feat: штатный бэкап Windhawk (reg export + ProgramData)`.

### Task 2: Восстановление

**Files:**
- Create: `scripts/restore.ps1`, `tests/restore.Tests.ps1`
- Modify: `scripts/Windhawk.Common.ps1` (добавить функции)

**Interfaces:**
- Consumes: `Get-WindhawkPaths`, `Get-ModLibraryMap` (Task 1).
- Produces:
  - `Test-WindhawkBackup -BackupPath <string>` → `string[]` ID модов, у которых `LibraryFileName` не найден в `Engine\Mods\64` (или в `\32`, если `Architecture` включает x86). Пустой массив означает, что бэкап цел.
  - `restore.ps1 -BackupPath <string> [-DryRun]`. Без `-DryRun` скрипт:
    1. перезапускается через UAC (`Start-Process powershell -Verb RunAs`), если запущен без прав администратора;
    2. проверяет бэкап через `Test-WindhawkBackup` и при ошибках останавливается;
    3. выполняет `Stop-Service Windhawk` и завершает процессы `windhawk.exe`, затем убеждается, что их не осталось (иначе выход с кодом 3);
    4. `reg import`;
    5. копирует папки через `robocopy` (без `/MIR` для `Engine\Mods`, чтобы не удалить новые DLL);
    6. выполняет `Start-Service Windhawk` и запускает `windhawk.exe`.

    С `-DryRun` скрипт только печатает эти шаги и результат `Test-WindhawkBackup`, ничего не меняет.

- [ ] **Step 1: тест.** `tests/restore.Tests.ps1`:
  - `Test-WindhawkBackup` на копии `backup\` → пустой массив;
  - после удаления одной DLL из временной копии → массив из её modId;
  - `restore.ps1 -BackupPath $tmp -DryRun` → вывод содержит `Stop-Service Windhawk`, `reg import`, `robocopy`; код выхода 0; HKLM не тронут.
- [ ] **Step 2:** `tests/run-all.ps1` → FAIL.
- [ ] **Step 3:** реализовать по Interfaces.
- [ ] **Step 4:** `tests/run-all.ps1` → PASS.
- [ ] **Step 5:** коммит `feat: восстановление Windhawk из бэкапа (с DryRun и проверкой DLL)`.

### Task 3: Проверка сборки и заготовки форков

**Files:**
- Create: `scripts/check-mod.ps1`, `scripts/make-patch.ps1`
- Create: `mods/<fork-id>/upstream.wh.cpp`, `mods/<fork-id>/<fork-id>.wh.cpp`, `mods/<fork-id>/README.md` для четырёх форков
- Create: `tests/forks.Tests.ps1`

**Interfaces:**
- Produces:
  - `check-mod.ps1 -Path <wh.cpp>`: разбирает `@id`, `@version`, `@architecture`, `@compilerOptions` из шапки и запускает `clang++ -fsyntax-only` с флагами из Global Constraints для каждой нужной архитектуры. Выход 0 при успешной сборке.
  - `make-patch.ps1 -Fork <fork-id>` → `mods/<fork-id>/<fork-id>.patch` через `git diff --no-index upstream.wh.cpp <fork-id>.wh.cpp`.
- `upstream.wh.cpp` скачивается raw-файлом с GitHub на базовом коммите.
- Стартовый `<fork-id>.wh.cpp`:
  - для windows-animations и instant-show — текущий `%ProgramData%\Windhawk\ModsSource\<id>.wh.cpp` с правками пользователя (`_drr`, `_timing`);
  - для slick и dock — тот же upstream.

  В шапке меняются только `@id` (на fork-id), `@name` (+ ` (fork)`) и `@version` (+ `-fork.1`).

- [ ] **Step 1: тест.** `tests/forks.Tests.ps1` для каждого из четырёх форков:
  - `@id` в шапке равен имени папки;
  - `@version` заканчивается на `-fork.1`;
  - `check-mod.ps1` возвращает 0.
- [ ] **Step 2:** FAIL (файлов нет).
- [ ] **Step 3:** реализовать скрипты и заготовки, сгенерировать патчи.
- [ ] **Step 4:** PASS. Заготовки ещё не содержат новых исправлений, проверяется только сборка.
- [ ] **Step 5:** коммит `feat: заготовки форков и проверка сборки компилятором Windhawk`.

### Task 4: windows-animations-drr — кадры по compositor clock

**Files:** Modify `mods/windows-animations-drr/windows-animations-drr.wh.cpp`. Test: `tests/forks.Tests.ps1`.

Исправления W1–W5 из `docs/research/windhawk_mods.md` §3:
- **W1.** `waitForClock = boostedRefreshHz && hasPresentedFrame` без `!usingGpuBackend`. Ожидание frame-latency waitable в GPU-ветке остаётся.
- **W2.** Функция `static HMODULE DcompModule()` через `LoadLibraryExW(L"dcomp.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32)` вместо `GetModuleHandleW`.
- **W3.** Глобальный счётчик буста. `void AcquireRefreshBoost()` вызывается в точке перехвата minimize/restore/close/switch, `void ReleaseRefreshBoost()` снимает буст через 200 мс, только если за это время не началась новая анимация.
- **W4.** Кеш частоты на каждый `HMONITOR`, сбрасывается по `WM_DISPLAYCHANGE` или через 2000 мс.
- **W5.** Таймаут ожидания тика: `max(10u, 2000u / refreshHz)`.
- `DXGIDisableVBlankVirtualization` не вызывать (действует на весь процесс и не отменяется).

- [ ] **Step 1: тест.** Статические проверки в `forks.Tests.ps1` для этого форка:
  - есть `LOAD_LIBRARY_SEARCH_SYSTEM32` и `"dcomp.dll"`;
  - нет `GetModuleHandleW(L"dcomp.dll")`;
  - строка с `waitForClock =` не содержит `usingGpuBackend`;
  - есть `WM_DISPLAYCHANGE`;
  - нет `DXGIDisableVBlankVirtualization`;
  - результаты `GetProcAddress` для обоих экспортов dcomp проверяются на null (regex `if\s*\(!?\s*\w+\s*\)` рядом с присваиванием);
  - `check-mod.ps1` возвращает 0.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3:** внести W1–W5.
- [ ] **Step 4:** PASS. Обновить патч, `@version` → `1.3.7-fork.1`.
- [ ] **Step 5:** коммит `feat(windows-animations-drr): GPU-ветка по compositor clock, буст во всех процессах`.

### Task 5: taskbar-autohide-instant-show-timing — ровные кадры и логика скрытия

**Files:** Modify `mods/taskbar-autohide-instant-show-timing/…wh.cpp`. Create: `mods/taskbar-autohide-instant-show-timing/HIDE-LOGIC.md`. Test: `tests/forks.Tests.ps1`.

- **T1.** В fade-режимах после `DwmFlush` не вызывать `Sleep_Original`. Ограничение кадров только при `frameRate < currentRefreshHz` через `CreateWaitableTimerExW(…, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, …)`.
- **T2.** Во всех режимах кадр выравнивается через `DwmFlush` (или `DCompositionWaitForCompositorClock`). `ScopedTaskbarRefreshBoost refreshBoost(frameRate > 60)` действует для всех режимов.
- **T4.** Не поднимать панель в `HWND_TOPMOST`, когда `SHQueryUserNotificationState` возвращает `QUNS_BUSY`, `QUNS_RUNNING_D3D_FULL_SCREEN` или `QUNS_PRESENTATION_MODE`. Если мод сам выставил TOPMOST, снять его при скрытии.
- **Ложные скрытия.** Первая гипотеза подтверждена по коду. Автоскрытие в Windows выключено, панелью управляет `taskbar-auto-hide-when-maximized`. При `mode=intersected` и `foregroundWindowOnly=0` его `ShouldKeepTaskbarShown` перебирает через `EnumWindows` все окна монитора, и любое окно, чьи `DWMWA_EXTENDED_FRAME_BOUNDS` пересекают прямоугольник панели, её прячет (строки ~556–615). Из-за `TaskbarHeight=72` (taskbar-icon-size) это случается ещё чаще. Пользователю рекомендовано `foregroundWindowOnly=1`, при необходимости `mode=maximized`. В `HIDE-LOGIC.md` записать этот разбор и результат проверки пользователем. Код instant-show трогать только если ложные скрытия останутся и после смены настроек.

- [ ] **Step 1: тест.** Статические проверки:
  - в теле fade-ветки после `DwmFlush` нет `Sleep_Original`;
  - есть `CREATE_WAITABLE_TIMER_HIGH_RESOLUTION`;
  - есть `SHQueryUserNotificationState`;
  - `ScopedTaskbarRefreshBoost` создаётся с условием `frameRate > 60`;
  - `check-mod.ps1` возвращает 0.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3:** реализовать T1, T2, T4. Написать `HIDE-LOGIC.md`.
- [ ] **Step 4:** PASS. Обновить патч.
- [ ] **Step 5:** коммит `feat(instant-show-timing): кадры по vsync во всех режимах, защита z-order, разбор ложных скрытий`.

### Task 6: slick-window-arrangement-vsync и taskbar-dock-animation-precise

**Files:** Modify обоих `…wh.cpp`. Test: `tests/forks.Tests.ps1`.

- **Slick.** Вместо `SetTimer(…, 10, …)` — цикл анимации, привязанный к кадрам: `DCompositionWaitForCompositorClock` или откат на `DwmFlush`. Позиция считается от реального прошедшего времени (QPC). `SlidingAnimationSlowdown` по-прежнему означает торможение, но в секундах, а не в тиках таймера: при 60 Гц кривая должна совпадать с upstream.
- **Dock.** `dt` считать в `double` секундах по QPC, без округления до миллисекунд.

- [ ] **Step 1: тест.** Статические проверки:
  - в slick нет `SetTimer(` с интервалом 10;
  - есть `QueryPerformanceCounter`;
  - в dock нет приведения `dt` к целым миллисекундам (regex `\(int\)\s*\(?.*dt|DWORD\s+dt`);
  - `check-mod.ps1` возвращает 0 для обоих.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3:** реализовать.
- [ ] **Step 4:** PASS. Обновить патчи.
- [ ] **Step 5:** коммит `feat(slick, dock): анимации по реальному времени и кадрам экрана`.

### Task 7: Установка форков, перенос настроек, рекомендации

**Files:**
- Create: `scripts/copy-mod-settings.ps1`, `docs/INSTALL.md`
- Modify: `README.md`
- Test: `tests/settings.Tests.ps1`

**Interfaces:**
- Produces: `copy-mod-settings.ps1 -From <modId> -To <local@forkId> [-DryRun]`. Копирует `HKLM\SOFTWARE\Windhawk\Engine\Mods\<From>\Settings` в `…\<To>\Settings` (`reg export` → замена пути ключа → `reg import`). Запрашивает UAC, если нет прав администратора. С `-DryRun` печатает ключи и значения, которые будут скопированы.

`INSTALL.md` (по-русски) описывает:
1. Как установить форк: Windhawk → «Создать новый мод» → вставить `mods/<id>/<id>.wh.cpp` → «Скомпилировать» → мод появится как `local@<id>`.
2. Как перенести настройки: `copy-mod-settings.ps1`.
3. Как выключить оригинал, не удаляя его: так Windhawk продолжит сообщать о новых версиях upstream.
4. Рекомендованные настройки из `docs/research/windhawk_mods.md` §5:
   - dock: `LerpSpeed=60`;
   - content-animation: `fade=0`;
   - плавная прокрутка в Проводнике только в одном моде;
   - windows-animations: сравнить `gpu_acceleration=0` и 1, лёгкий эффект против `ink_splash`/`perlin`.
5. Порядок проверки на глаз: фиксированные 120 Гц, потом DRR; включать по одному моду.
6. Что делать, когда автор выпустил новую версию: применить `<id>.patch` к новому upstream и пересобрать форк.

- [ ] **Step 1: тест.** `copy-mod-settings.ps1 -From windows-animations -To local@windows-animations-drr -DryRun` выводит не меньше одного значения из `Settings` оригинала, возвращает код 0 и ничего не записывает (до и после ключ `local@…` отсутствует или не изменился).
- [ ] **Step 2:** FAIL.
- [ ] **Step 3:** реализовать скрипт и написать `INSTALL.md` и `README.md`.
- [ ] **Step 4:** PASS.
- [ ] **Step 5:** коммит `docs: установка форков и перенос настроек`.

### Task 8: GitHub и первый полный бэкап

- [ ] **Step 1:** `tests/run-all.ps1` → PASS. `Find-PersonalData` по всему репозиторию (без `.git`) → 0 совпадений.
- [ ] **Step 2:** `gh repo create ART1KZ/windhawk-config --private --source . --push`.
- [ ] **Step 3:** `gh repo view ART1KZ/windhawk-config --json visibility` → `PRIVATE`.
- [ ] **Step 4:** пользователь ставит форки по `INSTALL.md` (UAC и UI Windhawk). Затем `backup.ps1 -Commit` и `git push`. Проверить, что в `backup\windhawk.reg` есть ключи `local@…` всех четырёх форков.
