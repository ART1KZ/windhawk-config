# windhawk-config

Личная конфигурация Windhawk: исправленные моды (форки `local@…`) и полный бэкап настроек. Нужна, чтобы обновления Windhawk и модов ничего не ломали, а переустановка Windows восстанавливалась одной командой.

Используются только штатные средства: `reg export`/`reg import`/`reg copy`, `robocopy` и редактор Windhawk. Свой формат бэкапа не придумывался. Когда выйдет стабильный Windhawk 2.0 со встроенным бэкапом, можно будет перейти на него.

## Форки

Четыре мода с исправлениями под 120 Гц и динамическую частоту лежат в `mods/`. Как их установить и какие настройки рекомендованы — в [`docs/INSTALL.md`](docs/INSTALL.md).

## Бэкап

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\backup.ps1 -Commit
```

Скрипт сохраняет в `backup\`:

- `windhawk.reg` — выгрузку `HKLM\SOFTWARE\Windhawk` (настройки всех модов, какие включены, настройки Windhawk);
- `ModsSource`, `Engine\Mods\32|64`, `Engine\ModsWritable` (без временных `mod-status`/`mod-task`), `EditorWorkspace` — копии из `%ProgramData%\Windhawk`;
- `windhawk.ini`.

Права администратора не нужны. Если в файлах найдено имя пользователя, имя ПК или SID, скрипт ничего не коммитит и выходит с кодом 2. `-Commit` коммитит только папку бэкапа.

## Восстановление

На новой системе сначала установите Windhawk, затем:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\restore.ps1 -BackupPath backup -DryRun
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\restore.ps1 -BackupPath backup
```

- **Пробный запуск (`-DryRun`)** проверяет бэкап и показывает точные команды, ничего не меняя.
- **Настоящий запуск** запрашивает UAC, закрывает Windhawk, заменяет настройки модов из бэкапа, импортирует реестр и копирует файлы. Затем снова запускает службу Windhawk и проверяет, что у каждого мода есть его DLL. Лог показывается в исходном окне.
- **Моды, установленные после бэкапа, сохраняются**: и их ключи реестра, и их файлы.

Коды выхода: 0 — готово, 3 — Windhawk не удалось остановить, 4 — бэкап неполный, 5 — отказ в UAC, 6 — Windhawk не установлен, 7 — ошибка посередине (служба запускается снова), 8 — после восстановления у части модов нет DLL.

## Тесты

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1
```

Тесты только читают систему: бэкап идёт во временную папку, восстановление и перенос настроек запускаются с `-DryRun`, форки собираются компилятором Windhawk во временную DLL.
