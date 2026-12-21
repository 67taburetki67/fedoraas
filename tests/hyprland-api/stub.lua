-- Заглушка Hyprland (hl.*) для проверки наших Lua-конфигов без Hyprland.
-- Запуск: lua stub.lua файл1.lua [файл2.lua ...]  (файлы выполняются по очереди в одном окружении, как require в hyprland.lua)
-- Заглушка принимает только то, что принимает настоящий Hyprland (правила сняты с исходников, см. api.lua) и печатает
-- строку «ОШИБКА: ...» на каждое нарушение: неизвестный ключ конфига, лишняя или несуществующая кривая, неверный стиль анимации,
-- неизвестный диспетчер, форма аргументов, которую Hyprland отвергнет. Ошибки, которые наши конфиги глотают через pcall (try/safe),
-- видны здесь, потому что любое нарушение записывается до выброса исключения.
local dir = (arg[0]:match("^(.*)/[^/]*$") or ".")
local A = dofile(dir .. "/api.lua")

local errors = {}
local function bad(fmt, ...)
  local msg = string.format(fmt, ...)
  errors[#errors + 1] = msg
  error(msg, 0)
end

local function is_table(v) return type(v) == "table" end
local function is_num(v) return type(v) == "number" end
local function is_str(v) return type(v) == "string" end

local curves = {}
for k in pairs(A.builtin_curves) do curves[k] = "bezier" end
local submaps = {}
local config_seen = 0

-- стили анимаций: порт CHyprAnimationManager::styleValidInConfigVar
local function style_ok(leaf, style)
  if leaf:find("^window") then
    return style:find("^slide") or style == "gnome" or style == "gnomed" or style:find("^popin")
  elseif leaf:find("^workspaces") or leaf:find("^specialWorkspace") then
    return style == "slide" or style == "slidevert" or style == "fade" or style:find("^slide")
  elseif leaf:find("angle$") then
    return style == "loop" or style == "once"
  elseif leaf:find("^layers") then
    return style == "" or style == "fade" or style:find("^slide") or style:find("^popin")
  end
  return false
end

local function flatten(prefix, t, out)
  for k, v in pairs(t) do
    local key = prefix == "" and tostring(k) or (prefix .. "." .. tostring(k))
    if is_table(v) and not (v.colors or v.angle) and next(v) ~= nil and not v[1] then
      flatten(key, v, out)
    else
      out[#out + 1] = key
    end
  end
end

local config_keys_dotted = {}
for k in pairs(A.config_keys) do config_keys_dotted[(k:gsub(":", "."))] = true end

local function check_effects(kind, spec, allowed)
  if not is_table(spec) then bad("%s: нужна таблица", kind) end
  if not is_table(spec.match) then bad("%s: нет таблицы match", kind) end
  for k in pairs(spec) do
    if k ~= "match" and k ~= "name" and k ~= "enabled" and not allowed[k] then
      bad("%s: неизвестный эффект «%s»", kind, tostring(k))
    end
  end
end

local function vec2_ok(v)
  if is_str(v) then return select(2, v:gsub("%S+", "")) == 2 end
  return is_table(v) and #v == 2
end

local function ret_table() return setmetatable({}, { __index = function() return function() end end }) end

local hl = {}
function hl.config(t)
  if not is_table(t) then bad("hl.config: нужна таблица") end
  local keys = {}
  flatten("", t, keys)
  for _, k in ipairs(keys) do
    config_seen = config_seen + 1
    if not config_keys_dotted[k] then bad("hl.config: неизвестный ключ «%s»", k) end
  end
end

function hl.curve(name, spec)
  if not is_str(name) or name == "" then bad("hl.curve: нужно имя") end
  if not is_table(spec) then bad("hl.curve(%s): нужна таблица", name) end
  if spec.type == "bezier" then
    local p = spec.points
    if not (is_table(p) and #p == 2 and is_table(p[1]) and is_table(p[2]) and is_num(p[1][1]) and is_num(p[1][2]) and is_num(p[2][1]) and is_num(p[2][2])) then
      bad("hl.curve(%s): points должен быть {{x,y},{x,y}}", name)
    end
    curves[name] = "bezier"
  elseif spec.type == "spring" then
    local damp = spec.damping
    if damp == nil then damp = spec.dampening end
    if not (is_num(spec.stiffness) and spec.stiffness >= 0.5) then bad("hl.curve(%s): stiffness — число >= 0.5", name) end
    if not (is_num(damp) and damp >= 0.5) then bad("hl.curve(%s): damping — число >= 0.5", name) end
    if not is_num(spec.mass) then bad("hl.curve(%s): mass — число", name) end
    curves[name] = "spring"
  else
    bad("hl.curve(%s): type — bezier или spring", name)
  end
end

function hl.animation(spec)
  if not is_table(spec) then bad("hl.animation: нужна таблица") end
  if not (is_str(spec.leaf) and A.anim_leaves[spec.leaf]) then bad("hl.animation: нет листа анимации «%s»", tostring(spec.leaf)) end
  if spec.enabled ~= nil and type(spec.enabled) ~= "boolean" then bad("hl.animation(%s): enabled — boolean", spec.leaf) end
  if spec.enabled ~= false then
    if not (is_num(spec.speed) and spec.speed > 0) then bad("hl.animation(%s): speed — число > 0", spec.leaf) end
    local c = spec.bezier or spec.spring
    if c and not curves[c] then bad("hl.animation(%s): кривая «%s» не определена до этого вызова", spec.leaf, tostring(c)) end
    if spec.style ~= nil then
      if not (is_str(spec.style) and style_ok(spec.leaf, spec.style)) then bad("hl.animation(%s): стиль «%s» не подходит этому листу", spec.leaf, tostring(spec.style)) end
    end
  end
end

function hl.window_rule(spec)
  check_effects("hl.window_rule", spec, A.window_effects)
  for _, k in ipairs({ "size", "move" }) do
    if spec[k] ~= nil and not vec2_ok(spec[k]) then bad("hl.window_rule: %s — «x y» или {x, y} (два выражения), не %s", k, tostring(spec[k])) end
  end
end

function hl.layer_rule(spec) check_effects("hl.layer_rule", spec, A.layer_effects) end

local monitor_fields = { output = 1, reserved = 1, sdr_eotf = 1, mode = 1, position = 1, scale = 1, transform = 1, vrr = 1, mirror = 1, disabled = 1, bitdepth = 1, cm = 1, sdrbrightness = 1, sdrsaturation = 1,
  supports_wide_color = 1, supports_hdr = 1, sdr_min_luminance = 1, sdr_max_luminance = 1, min_luminance = 1, max_luminance = 1, max_avg_luminance = 1, icc = 1, reserved_area = 1 }
function hl.monitor(spec)
  if not is_table(spec) then bad("hl.monitor: нужна таблица") end
  if not is_str(spec.output) then bad("hl.monitor: нет output") end
  for k in pairs(spec) do
    if not monitor_fields[k] then bad("hl.monitor(%s): неизвестное поле «%s»", spec.output, tostring(k)) end
  end
  if spec.transform ~= nil and not (is_num(spec.transform) and spec.transform >= 0 and spec.transform <= 7) then bad("hl.monitor: transform 0..7") end
end

function hl.bind(keys, disp, opts)
  if not is_str(keys) or keys == "" then bad("hl.bind: нужна строка с клавишами") end
  if not (type(disp) == "function" or is_table(disp)) then bad("hl.bind(%s): диспетчер — функция или результат hl.dsp.*", keys) end
  if opts ~= nil then
    if not is_table(opts) then bad("hl.bind(%s): opts — таблица", keys) end
    for k in pairs(opts) do
      if not A.bind_opts[k] then bad("hl.bind(%s): неизвестная опция «%s»", keys, tostring(k)) end
    end
  end
  for part in keys:gmatch("[^+]+") do
    if part:match("^%s*$") then bad("hl.bind(%s): пустая клавиша в строке", keys) end
  end
end

function hl.unbind(keys) if not is_str(keys) then bad("hl.unbind: нужна строка") end end
function hl.env(name, value) if not (is_str(name) and (is_str(value) or is_num(value))) then bad("hl.env: имя и значение — строки") end end
function hl.exec_cmd(cmd) if not is_str(cmd) then bad("hl.exec_cmd: нужна строка") end end
-- hl.print в настоящем Hyprland нет (только глобальный print), поэтому здесь его тоже нет
function hl.on(event, fn)
  if not (is_str(event) and A.events[event]) then bad("hl.on: нет события «%s»", tostring(event)) end
  if type(fn) ~= "function" then bad("hl.on(%s): нужна функция", event) end
end
function hl.define_submap(name, a, b)
  if not is_str(name) then bad("hl.define_submap: нужно имя") end
  if not (type(a) == "function" or type(b) == "function") then bad("hl.define_submap(%s): нужна функция", name) end
  submaps[name] = true
end

local function dsp_group(group, names)
  return setmetatable({}, { __index = function(_, fn)
    if not names[fn] then bad("hl.dsp.%s.%s: такого диспетчера нет", group, tostring(fn)) end
    return function(...) return ret_table() end
  end })
end
hl.dsp = setmetatable({}, { __index = function(_, k)
  if A.dsp_groups[k] then return dsp_group(k, A.dsp_groups[k]) end
  if not A.dsp_top[k] then bad("hl.dsp.%s: такого диспетчера нет", tostring(k)) end
  return function(...) return ret_table() end
end })

-- окружение, как в Hyprland: hl, плюс то, чем пользуются наши файлы
_G.hl = hl

local failed = false
for i = 1, #arg do
  local f = arg[i]
  local chunk, e = loadfile(f)
  if not chunk then
    print("ОШИБКА: синтаксис " .. f .. ": " .. tostring(e)); failed = true
  else
    local ok, e2 = pcall(chunk)
    local known = false
    for _, m in ipairs(errors) do if tostring(e2) == m then known = true end end
    if not ok and not known then print("ОШИБКА: " .. f .. ": " .. tostring(e2)); failed = true end
  end
end
for _, m in ipairs(errors) do print("ОШИБКА: " .. m); failed = true end
if os.getenv("STUB_VERBOSE") then print(string.format("ключей hl.config проверено: %d", config_seen)) end
os.exit(failed and 1 or 0)
