# taskbar-auto-hide-when-maximized-fg

Форк мода [`taskbar-auto-hide-when-maximized`](https://windhawk.net/mods/taskbar-auto-hide-when-maximized) (автор — m417z). В Windhawk устанавливается как `local@taskbar-auto-hide-when-maximized-fg`, поэтому Windhawk не предлагает для него обновлений и не перезапишет правки.

- База upstream: [`ramensoftware/windhawk-mods@2a7304911a79819683903696a3a7a34a1bb59633`](https://github.com/ramensoftware/windhawk-mods/blob/2a7304911a79819683903696a3a7a34a1bb59633/mods/taskbar-auto-hide-when-maximized.wh.cpp), версия 1.2.6. Копия лежит в `upstream.wh.cpp`.
- Правки относительно upstream: `taskbar-auto-hide-when-maximized-fg.patch`.

## Что изменено

Рекомендуемые настройки: `mode=intersected` + `foregroundWindowOnly=1`. Панель прячется, только если **активное** окно развёрнуто или заходит на панель. Окна позади (например, Steam, который вылезает за низ экрана) её не прячут. Если активное окно её не задевает, панель видна и не закрывает его.

У оригинала в режиме «только активное окно» есть баг. Служебные окна оболочки он считает обычными активными окнами, которым «не нужно прятать панель». В итоге:

- **при Alt+Tab** панель выезжает, пока виден список окон, и уезжает после выбора окна;
- **клик по самой панели** или Win+T могут её спрятать;
- **«Пуск», поиск и центр уведомлений** тоже переключают её состояние.

В форке `IsShellTransientWindow()` распознаёт такие окна: список Alt+Tab (`XamlExplorerHostIslandWindow`), саму панель и её трей, а также «Пуск», поиск и центр уведомлений (`Windows.UI.Core.CoreWindow` верхнего уровня). Пока активно одно из них, решение принимается по **последнему рабочему окну**: последнему видимому активному окну, которое не относится к оболочке. Это работает, только пока такое окно ещё на экране и не свёрнуто. Если его свернули (например, кнопкой на панели) или закрыли, панель показывается.

Подмена сделана внутри ветки «только активное окно». Поэтому правила оригинала, которые срабатывают раньше («всегда показывать при Win+Tab», `mode=never`), не перекрываются: первая версия форка их перекрывала, это поймало ревью. Невидимые служебные окна (например, владелец меню трей-приложения) не запоминаются. Без `foregroundWindowOnly=1` форк ведёт себя как оригинал.

## Если автор выпустил новую версию

1. Скачайте новый `mods/taskbar-auto-hide-when-maximized.wh.cpp` из upstream и замените им `upstream.wh.cpp`.
2. Наложите правки: `git -c core.autocrlf=false apply --3way taskbar-auto-hide-when-maximized-fg.patch` (при конфликте разрешите его вручную).
3. Проверьте сборку: `powershell -File scripts\check-mod.ps1 -Path mods\taskbar-auto-hide-when-maximized-fg\taskbar-auto-hide-when-maximized-fg.wh.cpp`.
4. Обновите патч: `powershell -File scripts\make-patch.ps1 -Fork taskbar-auto-hide-when-maximized-fg`, затем переустановите форк: `powershell -File scripts\install-fork.ps1 -Fork taskbar-auto-hide-when-maximized-fg` (настройки форка сохранятся).
