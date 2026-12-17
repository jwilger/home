-- Hyprland 0.55 Lua API. Keep layout-specific dispatchers behind runtime checks:
-- Noctalia changes the active workspace's layout without reloading keybindings.
local M = {}
local function dispatch(action)
  hl.dispatch(action)
end

function M.workspace(number)
  local monitor = hl.get_active_monitor()
  if not monitor then return end
  local id = number
  if monitor.active_workspace and monitor.active_workspace.id == id then return end
  dispatch(hl.dsp.focus({ workspace = tostring(id) }))
end

function M.move_to_workspace(number)
  local window = hl.get_active_window()
  if not window then return end
  dispatch(hl.dsp.window.move({
    workspace = tostring(number), follow = true,
  }))
end

local function tiled_window()
  local window = hl.get_active_window()
  if not window or window.floating then return nil end
  return window
end

local function focus_window_monitor(window)
  -- Layout messages target the active monitor, which can follow the pointer
  -- even while keyboard focus stays on a window on the other display.
  local monitor = hl.get_active_monitor()
  if not monitor or monitor.name ~= window.monitor.name then
    dispatch(hl.dsp.focus({ monitor = window.monitor.name }))
  end
end

function M.focus(direction)
  local window = hl.get_active_window()
  if not window then return end
  focus_window_monitor(window)
  local layout = not window.floating and window.workspace.tiled_layout
  if layout == "monocle" then
    dispatch(hl.dsp.layout((direction == "l" or direction == "u") and "cycleprev" or "cyclenext"))
  elseif layout == "scrolling" and (direction == "l" or direction == "r") then
    dispatch(hl.dsp.layout("focus " .. direction))
  else
    dispatch(hl.dsp.focus({ direction = direction }))
  end
end

function M.move(direction)
  local window = hl.get_active_window()
  if not window then return end
  focus_window_monitor(window)
  local column = not window.floating and window.layout and window.layout.column
  if column and window.workspace.tiled_layout == "scrolling"
      and (direction == "l" or direction == "r") then
    local adjacent = column.index + (direction == "l" and -1 or 1)
    for _, other in ipairs(hl.get_workspace_windows(window.workspace)) do
      local other_column = other.layout and other.layout.column
      if other_column and other_column.index == adjacent then
        dispatch(hl.dsp.layout("swapcol " .. direction))
        return
      end
    end
  end
  dispatch(hl.dsp.window.move({ direction = direction }))
end

function M.scrolling(command)
  local window = tiled_window()
  if window and window.workspace.tiled_layout == "scrolling" then
    dispatch(hl.dsp.layout(command))
  end
end

-- A running compositor can retain the resolved path of an older generation.
-- Its setup call must also release the old persistent workspace rules until login.
function M.setup()
  for number = 1, 9 do
    hl.workspace_rule({ workspace = tostring(number), persistent = false })
    hl.workspace_rule({ workspace = tostring(number + 10), persistent = false })
  end
end

return M
