-- Keeps the keyboard layout in use. A new session, Omarchy's screen lock and a
-- keyboard that is plugged in all start on the first layout in the list. Omarchy
-- loads this file from its toggles folder, where install.sh puts it.

local paths = require("default.hypr.paths")
local list_file = paths.config_home .. "/omarchy/keyboard-layouts"
local state_file = paths.state_home .. "/omarchy-addons/keyboard-layout"
local session = os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""

-- Layouts that can't type Latin letters. Omarchy never lets one lead, since its
-- shortcuts would stop working. From default/hypr/input.lua.
local non_latin =
  " af am ara bd bg by et ge gr il in iq ir kg kh kz la lk mk mm mn mv np rs ru sy th tj ua "

local function read(path)
  local file = io.open(path, "r")
  if not file then
    return ""
  end
  local text = file:read("a")
  file:close()
  return text
end

-- Renaming replaces the file in one step, so it is never half written.
local function write(path, text)
  local file = io.open(path .. ".new", "w")
  if not file then
    return false
  end
  local written = file:write(text)
  return file:close() and written and os.rename(path .. ".new", path)
end

local function split(text)
  local items = {}
  for item in ((text or "") .. ","):gmatch("([^,]*),") do
    items[#items + 1] = item
  end
  return items
end

-- Turning the list keeps the order that the next-layout keys go through.
local function turn(items, count, by)
  local turned = {}
  for i = 1, count do
    turned[i] = items[(i - 1 + by) % count + 1] or ""
  end
  return table.concat(turned, ",")
end

-- The position of a layout, written "us:" or "us:dvorak", or nil.
local function position(layouts, variants, key)
  for i, layout in ipairs(layouts) do
    if layout .. ":" .. (variants[i] or "") == key then
      return i - 1
    end
  end
end

local state = read(state_file)
local saved = state:match("^layout=([^\n]*)") or ""

local function store(key)
  write(state_file, "layout=" .. key .. "\nsession=" .. session .. "\n")
end

-- A new session: put the saved layout first in Omarchy's list. The list never
-- changes later, because Fcitx types with its own copy of it.
if state:match("session=([^\n]*)") ~= session then
  local text = read(list_file)
  local list, variant_list = text:match("XKBLAYOUT=([^\n]*)"), text:match("XKBVARIANT=([^\n]*)")
  -- The user's own config can set another list, which is left alone.
  if list and list == hl.get_config("input.kb_layout") then
    local layouts, variants = split(list), split(variant_list)
    local by = position(layouts, variants, saved) or 0
    if by > 0 and not non_latin:find(" " .. layouts[by + 1] .. " ", 1, true) then
      list, variant_list = turn(layouts, #layouts, by), turn(variants, #layouts, by)
      if write(list_file, "XKBLAYOUT=" .. list .. "\nXKBVARIANT=" .. variant_list .. "\n") then
        hl.config({ input = { kb_layout = list, kb_variant = variant_list } })
      end
    end
  end
  store(saved)
end

local layouts, variants = split(hl.get_config("input.kb_layout")), split(hl.get_config("input.kb_variant"))
local list = table.concat(layouts, ",")
-- The position to keep, and the one each keyboard had at the last look.
local kept = position(layouts, variants, saved) or 0
local seen
-- Looks since everything went back to the first layout.
local reset

local function look()
  local now, chosen, arrived = {}, nil, {}
  for _, device in ipairs(hl.get_devices()) do
    if device.type == "keyboard" and device.layout == list and not device.name:find("^hl%-virtual") then
      local index = device.active_layout_index or 0
      now[device.name] = index
      if seen and not seen[device.name] then
        if index ~= kept and not device.name:find("[^%w%._():-]") then
          arrived[#arrived + 1] = "switchxkblayout " .. device.name .. " " .. kept
        end
      elseif index ~= (seen and seen[device.name] or 0) then
        chosen = index
      end
    end
  end
  if not next(now) then
    return
  end
  seen = now
  if #arrived > 0 then
    hl.exec_cmd("hyprctl --batch '" .. table.concat(arrived, " ; ") .. "'")
  end

  if chosen and chosen ~= kept then
    store(layouts[chosen + 1] .. ":" .. (variants[chosen + 1] or ""))
    if chosen == 0 then
      -- The user's choice, or the lock, which resets the keyboards shortly
      -- before it counts as locked. Only then is the layout put back.
      reset = 0
      hl.exec_cmd("for i in 1 2 3 4 5 6; do sleep 0.3; if hyprctl -j locked | grep -q true; then hyprctl switchxkblayout all "
        .. kept .. "; break; fi; done")
    else
      kept, reset = chosen, nil
    end
  elseif chosen then
    store(layouts[kept + 1] .. ":" .. (variants[kept + 1] or ""))
    reset = nil
  elseif reset then
    reset = reset + 1
    if reset > 5 then
      kept, reset = 0, nil
    end
  end
end

-- Hyprland has no event for a switched layout. A look takes a few microseconds,
-- and two a second catch a switch before the screen locks.
hl.on("window.active", function()
  -- Focus can move many times in the time the lock takes.
  if not reset then
    look()
  end
end)
hl.timer(look, { timeout = 500, type = "repeat" })
