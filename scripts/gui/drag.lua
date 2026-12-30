-- Drag and drop in the research queue.
-- Based on factoriomod_dnd by yuyaryshev (github.com/yuyaryshev/factoriomod_dnd),
-- reduced and adapted to the research queue.
--
-- Factorio has no drag and drop and gives mods no mouse position, so it is
-- emulated from custom inputs on the mouse buttons and hover/leave events:
--   1. Left button down on a hovered handle (technology button or grip) arms the drag.
--   2. The first leave of the handle means the technology is being dragged.
--   3. While the button is held the game only sends hover/leave for the pressed
--      handle, so the other cards cannot react to the mouse. After the release the
--      element under the mouse is hovered; if it belongs to a card, the dragged
--      technology takes that card's place on the next tick.
--   Moving back over the handle and out again keeps the drag alive. Any other
--   further leave of the handle means "released elsewhere".
--
-- State per player in storage.drag[index]:
--   root, cards (by position), handles and targets (element index -> entry),
--   hover, press, flash

local drag = {}

drag.MOUSE_DOWN = 'rq-drag-start'
drag.CANCEL = 'rq-drag-cancel'

local TIMEOUT_TICKS = 1800
local FLASH_TICKS = 42

-- State saved by an earlier test build has another shape and is ignored; it is
-- replaced the next time the queue is rebuilt.
local function state_of(index)
  local state = storage.drag and storage.drag[index]
  return state and state.targets and state or nil
end

-- True if the element and all its parents are visible and enabled.
local function is_usable(element)
  if not element.valid then return false end
  while element do
    if not element.visible or not element.enabled then return false end
    element = element.parent
  end
  return true
end

---------------------------------------------------------------------------
-- Cards
---------------------------------------------------------------------------

-- mode: nil (normal), 'dragged' or 'confirmed'
local function paint(card, mode)
  if card.frame.valid then
    card.frame.style = mode and ('rq_tech_queue_item_' .. mode) or 'rq_tech_queue_item'
  end
end

---------------------------------------------------------------------------
-- Building (called while the queue column is rebuilt)
---------------------------------------------------------------------------

-- Starts over for a window.
function drag.attach(window)
  local index = window.player_index
  drag.detach(index)
  storage.drag = storage.drag or {}
  storage.drag[index] = {root = window, cards = {}, handles = {}, targets = {}}
end

-- Registers the next queue card. It can be picked up by its handles and dropped
-- on anywhere inside it.
function drag.add_card(frame, id, handles)
  local state = state_of(frame.player_index)
  local card = {frame = frame, id = id, position = #state.cards + 1}
  state.cards[card.position] = card

  local function add_target(element)
    element.raise_hover_events = true
    state.targets[element.index] = {element = element, card = card}
    for _, child in pairs(element.children) do
      add_target(child)
    end
  end
  add_target(frame)

  for _, handle in ipairs(handles) do
    state.handles[handle.index] = {element = handle, card = card}
  end
end

---------------------------------------------------------------------------
-- Ending a drag
---------------------------------------------------------------------------

local function clear_flash(state)
  if state.flash then
    paint(state.flash.card, nil)
    state.flash = nil
  end
end

function drag.cancel(index)
  local state = state_of(index)
  if not state then return end
  clear_flash(state)
  local press = state.press
  if not press then return end
  state.press = nil

  local handle = press.handle.element
  if handle.valid then handle.toggled = press.was_toggled end
  if press.overlay.valid then press.overlay.destroy() end
  if press.refresh and press.refresh.valid then press.refresh.destroy() end
  for _, card in pairs(state.cards) do
    paint(card, nil)
  end
end

function drag.detach(index)
  drag.cancel(index)
  if storage.drag then storage.drag[index] = nil end
end

---------------------------------------------------------------------------
-- Input events
---------------------------------------------------------------------------

-- Hovering outside the handles only raises events for elements that ask for them.
local function watch(element)
  if element.ignored_by_interaction then return end
  element.raise_hover_events = true
  for _, child in pairs(element.children) do
    watch(child)
  end
end

function drag.on_mouse_down(event)
  local index, element = event.player_index, event.element
  local state = state_of(index)
  if not state then return end
  drag.cancel(index)
  if not (element and element.valid and state.root.valid) then return end
  local handle = state.handles[element.index]
  if not (handle and handle.element == element and state.hover == element and is_usable(element)) then return end

  watch(state.root)
  local player = game.get_player(index)
  -- Invisible full-screen layer behind the window, so releasing outside is noticed
  local overlay = player.gui.screen.add{type = 'empty-widget', raise_hover_events = true}
  overlay.location = {0, 0}
  overlay.style.size = {
    math.ceil(player.display_resolution.width / player.display_scale),
    math.ceil(player.display_resolution.height / player.display_scale),
  }
  state.root.bring_to_front()

  state.press = {handle = handle, overlay = overlay, tick = event.tick, was_toggled = element.toggled}
  element.toggled = true -- keep the handle looking pressed after the mouse leaves it
  paint(handle.card, 'dragged')
end

function drag.on_leave(event)
  local state = state_of(event.player_index)
  if not state then return end
  if state.hover == event.element then state.hover = nil end

  local press = state.press
  if not press or press.handle.element ~= event.element then return end
  if not press.allowed then
    press.allowed = true -- from now on a hovered card counts as a drop
  elseif press.returned then
    press.returned = nil -- left again after coming back, the button is still held
  else
    press.released = event.tick -- may be the only sign of a release over empty space
  end
end

function drag.on_hover(event)
  local index, element = event.player_index, event.element
  local state = state_of(index)
  if not state or not element.valid then return end
  state.hover = state.handles[element.index] and element or nil

  local press = state.press
  if not (press and press.allowed) then return end
  if element == press.handle.element then
    press.returned = true -- the mouse is back over the picked up technology
    press.released = nil
    return
  end
  -- Anything but one single card cancels; two cards in one tick are ambiguous
  local target = state.targets[element.index]
  if not target or target.element ~= element or (press.pending and press.pending ~= target.card) then
    drag.cancel(index)
    return
  end
  press.pending = target.card
  if press.overlay.valid then press.overlay.destroy() end
end

---------------------------------------------------------------------------
-- Tick
---------------------------------------------------------------------------

-- A new (invisible) element every tick makes the game re-evaluate what is hovered.
local function refresh_hover(player, press)
  if press.refresh and press.refresh.valid then press.refresh.destroy() end
  local widget = player.gui.screen.add{type = 'empty-widget', ignored_by_interaction = true}
  widget.location = {-100, -100}
  widget.style.size = {1, 1}
  press.refresh = widget
end

-- The dragged technology takes the position of the card it is dropped on.
local function drop_of(index, from_card, to_card)
  if from_card.position == to_card.position then return nil end
  return {player_index = index, id = from_card.id, from = from_card.position, to = to_card.position}
end

-- Applies finished drags through on_drop and handles timeouts.
function drag.on_tick(event, on_drop)
  if not storage.drag then return end
  local drops = {}
  for index in pairs(storage.drag) do
    local state = state_of(index) or {root = {valid = false}}
    local press = state.press
    if state.flash and event.tick >= state.flash.expires then clear_flash(state) end
    if not state.root.valid then
      drag.detach(index)
    elseif press then
      if not is_usable(press.handle.element) or event.tick - press.tick > TIMEOUT_TICKS then
        drag.cancel(index)
      elseif press.pending then
        local card = press.pending
        drag.cancel(index)
        if is_usable(card.frame) then
          drops[#drops + 1] = drop_of(index, press.handle.card, card)
        end
      elseif press.released then
        drag.cancel(index)
      elseif press.allowed then
        refresh_hover(game.get_player(index), press)
      end
    end
  end
  -- Applied after the loop, because a drop rebuilds the queue and this state
  for _, drop in ipairs(drops) do
    on_drop(drop)
  end
end

-- Flashes the card at its new place after the queue has been rebuilt.
function drag.confirm(index, id, to)
  local state = state_of(index)
  if not state or state.press then return end
  clear_flash(state)
  local card = state.cards[to]
  if card and card.id == id then
    paint(card, 'confirmed')
    state.flash = {card = card, expires = game.tick + FLASH_TICKS}
  end
end

return drag
