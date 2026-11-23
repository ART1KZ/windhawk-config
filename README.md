# windhawk-config

Личная конфигурация Windhawk: исправленные моды (форки `local@…`) и полный бэкап настроек. Нужна, чтобы обновления Windhawk и модов ничего не ломали, а переустановка Windows восстанавливалась одной командой.

## Бэкап

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\backup.ps1 -Commit
```

Скрипт сохраняет в `backup\`:

- `windhawk.reg` — выгрузку `HKLM\SOFTWARE\Windhawk` (настройки всех модов, какие включены, настройки Windhawk);
- `ModsSource`, `Engine\Mods\32|64`, `Engine\ModsWritable`, `EditorWorkspace` — копии из `%ProgramData%\Windhawk`;
- `windhawk.ini`.

Права администратора не нужны. Если в файлах найдено имя пользователя, имя ПК или SID, скрипт ничего не коммитит и выходит с кодом 2.

## Тесты

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1
```
