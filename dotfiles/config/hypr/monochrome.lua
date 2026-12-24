-- Оформление и привязки райса: одна согласованная конфигурация.
-- Цвета рамок и тени потом переопределяет theme.lua (его генерирует команда theme).
-- Остальные привязки (SUPER+Q/C/V/M, рабочие столы, мышь) берутся из стандартного hyprland.lua.
local mod = "SUPER"

hl.env("XCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("XCURSOR_SIZE", "24")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")

hl.config({
  general = {
    gaps_in = 5,
    gaps_out = 12,
    border_size = 2,
    col = {
      active_border = { colors = { "rgba(c4c4c6ff)", "rgba(4a4a4eff)" }, angle = 45 },
      inactive_border = "rgba(1c1c1eff)",
    },
  },
  decoration = {
    rounding = 16,
    rounding_power = 3,
    active_opacity = 0.96,
    inactive_opacity = 0.88,
    dim_inactive = true,
    dim_strength = 0.1,
    shadow = { enabled = true, range = 24, render_power = 3, color = "rgba(00000099)" },
    blur = { enabled = true, size = 8, passes = 3, noise = 0.06, vibrancy = 0.1 },
  },
  misc = {
    force_default_wallpaper = 0,
    disable_hyprland_logo = true,
    allow_session_lock_restore = true,
  },
})

-- анимации
hl.curve("soft", { type = "spring", mass = 1, stiffness = 90, damping = 14, dampening = 14 })   -- damping в новых версиях, dampening в прежних: хватает обоих
-- easeOutQuint в анимациях ниже: задаём кривую сами, чтобы не зависеть от встроенных имён (повторное объявление безвредно)
pcall(hl.curve, "easeOutQuint", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })

hl.animation({ leaf = "windowsIn",           enabled = true, speed = 4, spring = "soft", style = "popin 85%" })
hl.animation({ leaf = "windowsOut",          enabled = true, speed = 3, bezier = "easeOutQuint", style = "popin 85%" })
hl.animation({ leaf = "windowsMove",         enabled = true, speed = 4, spring = "soft" })
hl.animation({ leaf = "fade",                enabled = true, speed = 4, bezier = "easeOutQuint" })
hl.animation({ leaf = "fadeIn",              enabled = true, speed = 3, bezier = "easeOutQuint" })
hl.animation({ leaf = "fadeOut",             enabled = true, speed = 3, bezier = "easeOutQuint" })
hl.animation({ leaf = "border",              enabled = true, speed = 8, bezier = "easeOutQuint" })
hl.animation({ leaf = "workspaces",          enabled = true, speed = 5, bezier = "easeOutQuint", style = "slidefade 20%" })
hl.animation({ leaf = "workspacesIn",        enabled = true, speed = 5, bezier = "easeOutQuint", style = "slidefade 20%" })
hl.animation({ leaf = "workspacesOut",       enabled = true, speed = 5, bezier = "easeOutQuint", style = "slidefade 20%" })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 4, bezier = "easeOutQuint", style = "slidefadevert -50%" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 4, bezier = "easeOutQuint", style = "slidefadevert -50%" })

-- слои: размытие и анимация появления (namespace совпадают с WlrLayershell.namespace в Quickshell)
hl.layer_rule({ match = { namespace = "waybar" },         blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "swaync-.*" },      blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "qs-launcher" },    blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quick-settings" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "player" },         blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "cheatsheet" },     blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "notes" },          blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "wallpick" },       blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "soundpad" },       blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "switcher" },       blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "clip" },            blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "waybar" },         animation = "slide top" })
hl.layer_rule({ match = { namespace = "swaync-.*" },      animation = "slide right" })

-- окна
hl.bind(mod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
hl.bind(mod .. " + SHIFT + left",  hl.dsp.window.move({ direction = "left" }))
hl.bind(mod .. " + SHIFT + right", hl.dsp.window.move({ direction = "right" }))
hl.bind(mod .. " + SHIFT + up",    hl.dsp.window.move({ direction = "up" }))
hl.bind(mod .. " + SHIFT + down",  hl.dsp.window.move({ direction = "down" }))

-- приложения и оверлеи (полный список: SUPER+/)
hl.bind(mod .. " + B", hl.dsp.exec_cmd("firefox"))
hl.bind(mod .. " + D", hl.dsp.exec_cmd("quickshell ipc call launcher toggle"))
hl.bind(mod .. " + W", hl.dsp.exec_cmd("quickshell ipc call widgets toggle"))
hl.bind(mod .. " + N", hl.dsp.exec_cmd("quickshell ipc call quicksettings toggle"))
hl.bind(mod .. " + A", hl.dsp.exec_cmd("quickshell ipc call player toggle"))
hl.bind(mod .. " + O", hl.dsp.exec_cmd("quickshell ipc call notes toggle"))
hl.bind(mod .. " + slash", hl.dsp.exec_cmd("quickshell ipc call cheatsheet toggle"))
hl.bind(mod .. " + F1",    hl.dsp.exec_cmd("quickshell ipc call cheatsheet toggle"))

-- острова (быстрые выплывашки сверху, как по клику в Waybar): часы, cpu, ram.
-- Повторное нажатие закрывает остров, другая цифра при открытом острове переключает на соседний.
-- Ctrl, а не Alt: в virt-manager Ctrl+Alt это «отпустить мышь», такие сочетания до гостя могут не дойти.
hl.bind(mod .. " + CTRL + 1", hl.dsp.exec_cmd("quickshell ipc call island clock"))
hl.bind(mod .. " + CTRL + 2", hl.dsp.exec_cmd("quickshell ipc call island cpu"))
hl.bind(mod .. " + CTRL + 3", hl.dsp.exec_cmd("quickshell ipc call island ram"))

-- громкость и яркость с плашкой на экране (Quickshell OSD).
-- Клавиши Fn+F1 (без звука), Fn+F2/F3 (тише/громче), Fn+F5/F6 (яркость) ноутбук отдаёт как XF86-клавиши.
-- Стандартные привязки из hyprland.lua меняют громкость без плашки: сначала снимаем их, иначе шаг сработает дважды.
-- hl.unbind снимает привязки, объявленные ДО него, поэтому monochrome подключается в конце hyprland.lua.
for _, key in ipairs({ "XF86AudioMute", "XF86AudioLowerVolume", "XF86AudioRaiseVolume", "XF86AudioMicMute", "XF86MonBrightnessDown", "XF86MonBrightnessUp" }) do
  hl.unbind(key)
end
local osd = "bash $HOME/.config/quickshell/scripts/osd.sh "
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd(osd .. "mute"),    { locked = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd(osd .. "voldown"), { locked = true, repeating = true })
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd(osd .. "volup"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(osd .. "bridown"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd(osd .. "briup"),   { locked = true, repeating = true })
-- то же самое обычными клавишами, для виртуальной машины: окно ВМ часто не получает Fn-клавиши
hl.bind(mod .. " + SHIFT + F1", hl.dsp.exec_cmd(osd .. "mute"))
hl.bind(mod .. " + SHIFT + F2", hl.dsp.exec_cmd(osd .. "voldown"), { repeating = true })
hl.bind(mod .. " + SHIFT + F3", hl.dsp.exec_cmd(osd .. "volup"),   { repeating = true })
hl.bind(mod .. " + SHIFT + F5", hl.dsp.exec_cmd(osd .. "bridown"), { repeating = true })
hl.bind(mod .. " + SHIFT + F6", hl.dsp.exec_cmd(osd .. "briup"),   { repeating = true })

-- ИГРЫ. Всё, что завязано на возможности Hyprland, которые нельзя проверить без живого сеанса,
-- обёрнуто в pcall: если в твоей версии Hyprland какое-то поле или вызов называется иначе, остальной конфиг
-- продолжит работать, а в журнале Hyprland появится строка «fedoraas: ...».
local function safe(what, fn)
  local ok, err = pcall(fn)
  -- в таблице hl функции print нет (переопределён только глобальный print): с ней обработчик ошибки сам падал и обрывал остаток конфига
  if not ok then print("fedoraas: " .. what .. ": " .. tostring(err)) end
end

-- игровой режим: SUPER+G (сам включается, пока открыто окно игры Steam или gamescope; подробности в README)
hl.bind(mod .. " + G", hl.dsp.exec_cmd("$HOME/.local/bin/game toggle"))

-- переключение окон: SUPER+Tab. Быстрое нажатие прыгает на предыдущее окно, как Alt+Tab (и на другой стол, если оно там).
-- Если держать SUPER и жать Tab дальше, rice-switch открывает панель со всеми окнами (живые превью, Quickshell: Switcher.qml),
-- отпускание SUPER переходит на выбранное. Окна на скрытых столах Telegram и Discord в списке тоже есть.
safe("window switcher", function()
  local sw = "$HOME/.local/bin/rice-switch "
  hl.bind(mod .. " + Tab", hl.dsp.exec_cmd(sw .. "tab"))
  hl.bind(mod .. " + SHIFT + Tab", hl.dsp.exec_cmd(sw .. "tab back"))
end)
-- отпускание SUPER завершает переключение. Запасной путь: панель сама ловит отпускание, а если и оно потерялось,
-- следующий Tab через пару секунд начинает всё заново. Каждое отпускание SUPER оставляет отметку rice-switch.rel: так быстрый тап,
-- у которого SUPER отпустили раньше, чем rice-switch успел записать состояние, не считается началом долгого переключения.
-- Python запускается только если переключение идёт (есть файл состояния).
-- transparent = true обязателен: в Hyprland 0.57 бинд, чей полный набор клавиш сейчас зажат, «затеняется» любым другим событием
-- клавиатуры (Tab нажали и отпустили), и release-бинд на сам SUPER после SUPER+Tab молча не срабатывает (m_shadowed в keybinds/Manager.cpp,
-- shadowBinds пропускает только binds с флагом transparent).
safe("window switcher release", function()
  hl.bind(mod .. " + Super_L", hl.dsp.exec_cmd("sh -c 'r=\"${XDG_RUNTIME_DIR:-/tmp}\"; touch \"$r/rice-switch.rel\"; [ -e \"$r/rice-switch.json\" ] && exec \"$HOME/.local/bin/rice-switch\" commit'"), { release = true, transparent = true })
end)

-- скрытые рабочие столы поверх игры: Telegram на SUPER+T, Discord на SUPER+Y, повторное нажатие прячет
hl.bind(mod .. " + T", hl.dsp.exec_cmd("$HOME/.local/bin/scratch tg"))
hl.bind(mod .. " + Y", hl.dsp.exec_cmd("$HOME/.local/bin/scratch dc"))
-- закрепить окно поверх всех столов (видео в уголке): SUPER+CTRL+P, повторно открепить
hl.bind(mod .. " + CTRL + P", hl.dsp.exec_cmd("$HOME/.local/bin/scratch pin"))

-- микрофон: Fn+F4 (кнопка микрофона на ноутбуках) и запасная SUPER+SHIFT+F4 для виртуалки;
-- SUPER+SHIFT+D приглушает всё, кроме голосовых чатов, и возвращает как было
local mixer = "bash $HOME/.config/quickshell/scripts/mixer.sh "
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd(mixer .. "mic"), { locked = true })
hl.bind(mod .. " + SHIFT + F4", hl.dsp.exec_cmd(mixer .. "mic"))
hl.bind(mod .. " + SHIFT + D", hl.dsp.exec_cmd(mixer .. "duck"))
-- игровой остров
hl.bind(mod .. " + CTRL + 4", hl.dsp.exec_cmd("quickshell ipc call island game"))
hl.bind(mod .. " + CTRL + 5", hl.dsp.exec_cmd("quickshell ipc call island wifi"))
hl.bind(mod .. " + CTRL + 6", hl.dsp.exec_cmd("quickshell ipc call island battery"))
-- окно настроек (раскладки, окна, острова, панель): большая вещь, поэтому не среди островов
hl.bind(mod .. " + backslash", hl.dsp.exec_cmd("quickshell ipc call settings toggle"))
-- выбор обоев: лента из папки текущей темы, новые обои растекаются из угла
hl.bind(mod .. " + SHIFT + W", hl.dsp.exec_cmd("quickshell ipc call wallpick toggle"))
-- саундпад: панель звуков из ~/Sounds. Сочетание меняется в настройках (SUPER+\, страница «Звуки»): settings.lua снимает это и ставит своё.
hl.bind("CTRL + slash", hl.dsp.exec_cmd("quickshell ipc call soundpad toggle"))

-- правила окон. Каждое правило отдельно: непонятное поле не должно ломать соседние.
local function wrule(what, t)
  safe("правило " .. what, function() hl.window_rule(t) end)
end
local GAME = "^(steam_app_[0-9]+|gamescope)$"
-- игровое окно не должно просвечивать: прозрачность ломает прямой вывод на экран и портит картинку
wrule("игра непрозрачна", { name = "game-opaque", match = { class = GAME }, opaque = true })
-- экран не гаснет, пока игра в фокусе (геймпад не считается за ввод)
wrule("игра не даёт гаснуть экрану", { name = "game-idle", match = { class = GAME }, idle_inhibit = "focus" })
-- тирринг включается отдельно командой «game tearing on»; правило без неё ничего не делает
wrule("игра с тирингом", { name = "game-immediate", match = { class = GAME }, immediate = true })
-- Telegram и Discord живут на скрытых столах и всплывают плавающим окном по SUPER+T / SUPER+Y
-- размер окна запоминает rice-scratchd (~/.local/state/fedoraas/scratch-size.conf, строки «tg 1344 864»); нет файла: 70% x 80%
-- запомненные размер и положение окна приложения (пишет rice-scratchd): строка «имя ширина высота [X% Y%]»,
-- положение в процентах от экрана (после смены монитора окно не окажется за краем); старые строки с пикселями дают только размер
local function saved_geometry(key)
  local ok, res = pcall(function()
    local f = io.open((os.getenv("HOME") or "") .. "/.local/state/fedoraas/scratch-size.conf", "r")
    if not f then return nil end
    local size, pos
    for l in f:lines() do
      local n, w, h, x, y = l:match("^(%S+) (%d+) (%d+) (%-?%d+)%% (%-?%d+)%%%s*$")
      if not n then n, w, h = l:match("^(%S+) (%d+) (%d+)") end
      if n == key then
        -- размер Hyprland принимает как «число число» через пробел («1344x864» отвергает: vec2 requires two expressions separated by whitespace)
        size = w .. " " .. h
        -- положение: выражения от размера экрана, «monitor_w*0.12» (форма с таблицей из двух выражений есть в примерах Hyprland для Lua)
        pos = x and { string.format("monitor_w*%.2f", math.max(0, math.min(90, tonumber(x))) / 100),
                      string.format("monitor_h*%.2f", math.max(0, math.min(90, tonumber(y))) / 100) } or nil
      end
    end
    f:close()
    return { size = size, pos = pos }
  end)
  if ok and res then return res.size, res.pos end
  return nil, nil
end
local function scratch_rule(name, key, class, ws)
  wrule(name .. ": на скрытый стол", { name = name .. "-ws", match = { class = class }, workspace = ws .. " silent" })
  local size, pos = saved_geometry(key)
  local r = { name = name .. "-float", match = { class = class }, float = true, size = size or "70% 80%" }
  -- есть запомненное положение: ставим туда, иначе по центру
  if pos then r.move = pos else r.center = true end
  wrule(name .. ": плавающее окно", r)
end
scratch_rule("telegram", "tg", "^(org\\.telegram\\.desktop|TelegramDesktop)$", "special:tg")
scratch_rule("discord", "dc", "(?i)^(discord|vesktop|webcord|legcord|armcord)$", "special:dc")

-- скрытые окна: стандартный SUPER+SHIFT+S только прячет окно в special:magic, а вернуть его нечем.
-- Свой вариант переключает: спрятать окно или, если оно уже спрятано, вернуть на текущий рабочий стол.
-- (SUPER+S из hyprland.lua по-прежнему показывает и убирает скрытый рабочий стол.)
hl.unbind(mod .. " + SHIFT + S")
hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd("$HOME/.local/bin/winhide"))

-- скриншоты, буфер обмена, лёгкий режим
hl.bind("Print", hl.dsp.exec_cmd("$HOME/.local/bin/shot.sh region"))
hl.bind(mod .. " + Print", hl.dsp.exec_cmd("$HOME/.local/bin/shot.sh full"))
hl.bind(mod .. " + SHIFT + Print", hl.dsp.exec_cmd("$HOME/.local/bin/shot.sh edit"))
hl.bind(mod .. " + CTRL + S", hl.dsp.exec_cmd("$HOME/.local/bin/shot.sh region"))
hl.bind(mod .. " + ALT + R", hl.dsp.exec_cmd("$HOME/.local/bin/rec toggle region"))
hl.bind(mod .. " + ALT + SHIFT + R", hl.dsp.exec_cmd("$HOME/.local/bin/rec toggle full"))
hl.bind(mod .. " + SHIFT + V", hl.dsp.exec_cmd("quickshell ipc call clip toggle"))
hl.bind(mod .. " + SHIFT + P", hl.dsp.exec_cmd("$HOME/.local/bin/perf toggle"))
hl.bind(mod .. " + L", hl.dsp.exec_cmd("$HOME/.local/bin/rice-lock"))

-- режим, пока открыт оверлей виджетов (входит и выходит Quickshell)
hl.define_submap("widgets", function()
  hl.bind(mod .. " + W", hl.dsp.exec_cmd("quickshell ipc call widgets toggle"))
  hl.bind(mod .. " + SHIFT + R", hl.dsp.submap("reset"))
end)

-- запуск сессии: один обработчик
hl.on("hyprland.start", function()
  hl.exec_cmd("hyprctl setcursor Bibata-Modern-Classic 24")
  hl.exec_cmd("$HOME/.local/bin/theme wall apply")
  hl.exec_cmd("$HOME/.local/bin/rice up")
end)
