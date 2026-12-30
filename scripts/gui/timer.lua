-- Countdown for the active research, shown next to the game's research box in
-- the top right corner. A mod cannot draw inside that box, so this is a small
-- window of its own. The player can drag it elsewhere.

local rqtech = require('scripts.rqtech')
local speed = require('scripts.speed')
local util = require('scripts.util')

local timer = {}

local NAME = 'rq_timer'
local LABEL = 'rq_timer_label'
local WIDTH = 110            -- approximate width of the countdown window
local SIDE_PANEL_WIDTH = 260 -- approximate width of the game's right hand column

local function default_location(player)
  local x = player.display_resolution.width - (SIDE_PANEL_WIDTH + WIDTH) * player.display_scale
  return {x = math.max(0, math.floor(x)), y = 0}
end

-- The saved position, kept inside the screen.
local function location_for(player, pdata)
  local saved = pdata.timer_location
  if not saved then
    return default_location(player)
  end
  local resolution = player.display_resolution
  return {
    x = math.max(0, math.min(saved.x, resolution.width - 50)),
    y = math.max(0, math.min(saved.y, resolution.height - 50)),
  }
end

function timer.destroy(player)
  local frame = player.gui.screen[NAME]
  if frame then frame.destroy() end
end

-- Creates, updates or removes the countdown of one player.
function timer.update(player)
  local pdata = storage.players[player.index]
  if not pdata then return end
  local force = player.force
  local tech = force.current_research
  local enabled = settings.get_player_settings(player)['rq-show-timer'].value
  if not (tech and enabled and storage.forces[force.index]) then
    timer.destroy(player)
    return
  end

  local frame = player.gui.screen[NAME]
  if not frame then
    frame = player.gui.screen.add{type = 'frame', name = NAME}
    local label = frame.add{type = 'label', name = LABEL, style = 'caption_label'}
    label.style.minimal_width = WIDTH - 24
    label.style.horizontal_align = 'center'
    label.drag_target = frame
    frame.location = location_for(player, pdata)
  end

  local seconds = speed.seconds_needed(force, rqtech.current(tech))
  local label = frame[LABEL]
  label.caption = '[img=quantity-time] ' .. (seconds and util.format_duration(seconds) or '[img=infinity]')
  label.tooltip = {'factorio-research-queue.timer-tooltip', tech.localised_name}
end

function timer.update_force(force)
  for _, player in pairs(force.connected_players) do
    timer.update(player)
  end
end

-- After a resolution or UI scale change the window is placed again.
function timer.reposition(player)
  timer.destroy(player)
  timer.update(player)
end

function timer.on_location_changed(event)
  local element = event.element
  if not (element and element.valid and element.name == NAME) then return end
  local pdata = storage.players[event.player_index]
  if not pdata then return end
  local location = element.location
  local default = default_location(game.get_player(event.player_index))
  if location.x == default.x and location.y == default.y then
    pdata.timer_location = nil
  else
    pdata.timer_location = {x = location.x, y = location.y}
  end
end

return timer
