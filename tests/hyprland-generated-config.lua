local config_file, profile = assert(arg[1]), assert(arg[2])
local binds, rules, controls, config = {}, {}, {}, {}
local monitor_focus, command
local function noop() end
local function action() return noop end
local methods = { "workspace", "move_to_workspace", "focus", "move", "scrolling" }
local controller = {}
for _, method in ipairs(methods) do
  controller[method] = function(value) controls[#controls + 1] = { method, value } end
end
package.preload["desktop-controls"] = function() return controller end
hl = {
  bind = function(keys, callback)
    assert(not binds[keys], "duplicate shortcut: " .. keys)
    assert(type(callback) == "function", "shortcut must be callable: " .. keys)
    binds[keys] = callback
  end,
  workspace_rule = function(rule) rules[tonumber(rule.workspace)] = rule end,
  config = function(value)
    for key, section in pairs(value) do config[key] = section end
  end,
  env = noop, layer_rule = noop, monitor = noop, window_rule = noop, on = noop,
  dsp = {
    exec_cmd = function(cmd) return function() command = cmd end end,
    focus = function(args) return function() monitor_focus = args.monitor end end,
    window = { close = action, fullscreen = action, resize = action, float = action },
  },
}
dofile(config_file)
assert(next(rules) == nil, "dynamic workspaces must not have fixed rules")
assert(config.binds.window_direction_monitor_fallback == false)
assert(config.input.follow_mouse == 0)
assert(binds["SUPER + T"])()
assert(command == "noctalia msg plugin maddingo/hypr-layout-switcher:poller all cycle")
local function check(keys, method, value)
  assert(binds[keys], "missing shortcut: " .. keys)()
  local last = controls[#controls]
  assert(last[1] == method and last[2] == value, "wrong shortcut: " .. keys)
end
for n = 1, 9 do
  check("SUPER + " .. n, "workspace", n)
  check("SUPER + SHIFT + " .. n, "move_to_workspace", n)

end
for key, dir in pairs({ H = "l", J = "d", K = "u", L = "r", LEFT = "l", DOWN = "d", UP = "u", RIGHT = "r" }) do
  check("SUPER + " .. key, "focus", dir)
  check("SUPER + SHIFT + " .. key, "move", dir)
end
for key, dir in pairs({ H = "l", L = "r", LEFT = "l", RIGHT = "r" }) do
  assert(not binds["SUPER + CTRL + SHIFT + " .. key])
  assert(binds["SUPER + CTRL + " .. key])()
  assert(monitor_focus == dir, "wrong monitor focus shortcut")
end
assert(not binds["SUPER + BRACKETLEFT"] and not binds["SUPER + BRACKETRIGHT"])
check("SUPER + C", "scrolling", "fit active")
check("SUPER + R", "scrolling", "colresize +conf")
check("SUPER + MINUS", "scrolling", "colresize -0.1")
check("SUPER + EQUAL", "scrolling", "colresize +0.1")
assert(binds["SCROLL_LOCK"] and binds["SUPER + RETURN"] and binds["SUPER + SPACE"])
print("ok - generated " .. profile .. " Lua, bindings and workspace rules")
