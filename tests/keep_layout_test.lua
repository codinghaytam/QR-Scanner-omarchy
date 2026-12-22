-- Runs hypr/keep-keyboard-layout.lua against a stand-in for Hyprland.
-- Usage: lua tests/keep_layout_test.lua
local dir = io.popen("mktemp -d"):read("l")
os.execute("mkdir -p " .. dir .. "/omarchy " .. dir .. "/omarchy-addons")
package.loaded["default.hypr.paths"] = { config_home = dir, state_home = dir }

local session, config, keyboards, look, commands = "", {}, {}, nil, {}
os.getenv = function() return session end
hl = {
  get_config = function(key) return config[key:match("%.(.*)")] end,
  config = function(new) config = new.input end,
  get_devices = function() return keyboards end,
  exec_cmd = function(command) commands[#commands + 1] = command end,
  on = function() end,
  timer = function(callback) look = callback end,
}

local function put(layouts, variants)
  local file = io.open(dir .. "/omarchy/keyboard-layouts", "w")
  file:write("XKBLAYOUT=", layouts, "\nXKBVARIANT=", variants, "\n")
  file:close()
end
local function get(name)
  local file = io.open(dir .. name)
  local text = file:read("a")
  file:close()
  return text
end
local function saved() return get("/omarchy-addons/keyboard-layout"):match("layout=([^\n]*)") end
local function load()
  local text = get("/omarchy/keyboard-layouts")
  config = { kb_layout = text:match("XKBLAYOUT=([^\n]*)"), kb_variant = text:match("XKBVARIANT=([^\n]*)") }
  dofile("hypr/keep-keyboard-layout.lua")
end
local function keyboard(name, index)
  return { type = "keyboard", name = name, layout = config.kb_layout, active_layout_index = index }
end
local function login(name)
  session, keyboards, commands = name, {}, {}
  load()
  keyboards = { keyboard("kbd", 0), keyboard("power-button", 0), { type = "pointer", name = "mouse" } }
  look()
  return config.kb_layout .. "|" .. config.kb_variant
end
local function switch(index)
  keyboards[1].active_layout_index, keyboards[2].active_layout_index = index, index
  look()
end
local function wait() for _ = 1, 8 do look() end end
local function is(got, wanted)
  if got ~= wanted then
    error("got " .. tostring(got) .. ", wanted " .. tostring(wanted), 2)
  end
end

put("fr,us", ",")
is(login("1"), "fr,us|,")
switch(1)
is(saved(), "us:")
-- The list stays as it is until the next session, reloads included.
load()
is(config.kb_layout, "fr,us")
is(login("2"), "us,fr|,")
is(get("/omarchy/keyboard-layouts"), "XKBLAYOUT=us,fr\nXKBVARIANT=,\n")

-- A lock goes back to the first layout, and the check puts the layout back.
switch(1)
is(saved(), "fr:")
is(#commands, 0)
switch(0)
is(#commands, 1)
assert(commands[1]:find("locked") and commands[1]:find("switchxkblayout all 1"))
switch(1)
is(saved(), "fr:")
-- Without a lock, going back to the first layout was the user's choice.
switch(0)
wait()
is(saved(), "us:")
is(login("3"), "us,fr|,")

-- A keyboard that is plugged in follows the others and changes nothing.
switch(1)
keyboards[4] = keyboard("usb", 0)
look()
is(commands[#commands], "hyprctl --batch 'switchxkblayout usb 1'")
is(saved(), "fr:")

-- Variants move along, and the order stays.
put("fr,de,us", ",,dvorak")
login("4")
switch(2)
is(login("5"), "us,fr,de|dvorak,,")
-- A layout that was removed, and one that Omarchy never lets lead.
put("fr", "")
is(login("6"), "fr|")
put("us,ara", ",")
login("7")
switch(1)
is(login("8"), "us,ara|,")

os.execute("rm -rf " .. dir)
print("keep layout ok")
