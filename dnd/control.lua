-- Host owns the model, the screen frame and script.on_event registrations.
local M = {}
local E = defines.events
local prefix = script.mod_name .. "-dnd-"
local BAND_HEIGHT = 7

local function state(index)
  return storage.dnd and storage.dnd[index]
end

local function available(el)
  if not el.valid then return false end
  while el do
    if not el.visible or not el.enabled then return false end
    el = el.parent
  end
  return true
end

local function paint(target, mode)
  if not target.ink then return end
  -- Swap only sprites. The full-width rule and arrow keep their layout slots.
  local rule = target.rule
  if rule and rule.valid then
    if mode then rule.sprite=nil else rule.sprite=prefix.."idle" end
  end
  for i,pixel in ipairs(target.ink) do
    if pixel.valid then
      if mode then pixel.sprite = prefix..mode
      elseif not rule and i==7 then pixel.sprite = prefix.."idle" -- existing 0.2.1 GUI
      else pixel.sprite = nil end
    end
  end
end

-- A dedicated decorative sprite can tint the row without changing its layout.
local function accent(item, name)
  if item and item.highlight and item.highlight.valid then
    item.highlight.sprite = name and prefix..name or nil
  end
end

local function clear_confirmation(s)
  local flash = s.flash
  if not flash then return end
  paint(flash.target, nil)
  accent(flash.item, nil)
  s.flash = nil
end

function M.cancel(index)
  local s = state(index)
  if not s then return end
  clear_confirmation(s)
  if not s.press then return end
  local press = s.press
  s.press = nil
  local handle = press.source.element
  if press.was_toggled ~= nil and handle.valid then handle.toggled = press.was_toggled end
  accent(press.source, nil)
  if press.outside.valid then press.outside.destroy() end
  if press.refresh and press.refresh.valid then press.refresh.destroy() end
  for _,target in pairs(press.allowed or press.preview or {}) do paint(target, nil) end
end

function M.detach(index)
  M.cancel(index)
  if storage.dnd then storage.dnd[index] = nil end
end

function M.attach(root)
  local index = root.player_index
  assert(root.type=="frame" and root.parent==game.get_player(index).gui.screen,
         "expected a screen frame")
  M.detach(index)
  storage.dnd = storage.dnd or {}
  storage.dnd[index] = {root=root, handles={}, targets={}}
end

local function register(el, options, key)
  local s = assert(state(el.player_index), "call attach before registration")
  assert(options.id and options.group and options.index, "missing id, group or index")
  el.raise_hover_events = true
  local entry = {element=el, id=options.id, group=options.group, index=options.index,
                 highlight=options.highlight,
                 payload=options.payload, list=options.list or options.id}
  s[key][el.index] = entry
  return entry
end

function M.draggable(handle, options)
  return register(handle, options, "handles")
end

function M.droppable(zone, options)
  return register(zone, options, "targets")
end

-- Factorio truncates a 1-unit sprite to zero pixels below 100% UI scale.
local function layout(target, scale)
  local ink = target.ink
  local unit = math.ceil(1/scale)
  for i=2,6 do
    ink[i].style.size = {unit,math.min(BAND_HEIGHT,math.max(unit,13-2*i))}
  end
  ink[7].style.height = unit
  if target.rule then target.rule.style.height = unit end
end

function M.backdrop(parent, width, height)
  local back = parent.add{type="sprite",ignored_by_interaction=true,resize_to_sprite=false}
  back.style.size = {width,height}
  back.style.right_margin = -width
  back.style.stretch_image_to_widget_size = true
  return back
end

-- An empty widget covers the entire drawing. The frame itself can miss hover.
local function band(list)
  local zone = list.parent.add{type="frame",direction="horizontal",style=prefix.."band"}
  zone.style.size = {list.width,BAND_HEIGHT}
  zone.style.vertical_align = "center"
  local hit = zone.add{type="empty-widget",raise_hover_events=true}
  hit.style.size = {list.width,BAND_HEIGHT}
  hit.style.right_margin = -list.width
  local target = M.droppable(hit, {id=list.id,group=list.group,index=list.count+1})
  target.rule = M.backdrop(zone, list.width, 1)
  target.rule.sprite = prefix.."idle"
  local ink = {}
  for i=1,7 do
    ink[i] = zone.add{type="sprite",ignored_by_interaction=true,
                      resize_to_sprite=false}
    ink[i].style.stretch_image_to_widget_size = true
  end
  ink[1].style.size = {6,3}
  ink[1].style.left_margin = 2
  ink[7].style.left_margin = 3
  ink[7].style.horizontally_stretchable = true
  target.ink = ink
  layout(target, game.get_player(zone.player_index).display_scale)
end

function M.sortable(parent, options)
  local list = {parent=parent, id=options.id, group=options.group or options.id,
                width=options.width or 356, count=0}
  assert(list.width >= 24, "band width must be at least 24")
  band(list)
  return list
end

function M.item(list, options)
  list.count = list.count+1
  M.draggable(options.handle, {id=options.id, list=list.id, group=list.group,
              payload=options.payload, highlight=options.highlight, index=list.count})
  band(list)
end

-- Called by the host after it has applied the move and rebuilt its controls.
function M.confirm(e)
  local s = state(e.player_index)
  if not s or s.press then return end
  clear_confirmation(s)
  local gap = e.toIndex
  if e.source==e.target and e.fromIndex<e.toIndex then gap=gap+1 end
  local item
  for _,h in pairs(s.handles) do
    if h.list==e.target and h.id==e.id and h.index==e.toIndex then item=h break end
  end
  if not item then return end
  for _,t in pairs(s.targets) do
    if t.list==e.target and t.index==gap and t.ink then
      paint(t, "confirmed")
      accent(item, "arrival")
      s.flash = {target=t, item=item, expires=game.tick+42}
      return
    end
  end
end

-- Gap indices are 1..N+1 before removal. toIndex is after removal.
local function move(index, source, target)
  local from,to = source.index,target.index
  if source.list == target.list then
    if to > from then to = to-1 end
    if to == from then return end
  end
  return {player_index=index, source=source.list, target=target.list, group=source.group,
          id=source.id, payload=source.payload, fromIndex=from, toIndex=to}
end

local function watch(el)
  if el.ignored_by_interaction then return end
  el.raise_hover_events = true
  for _,child in pairs(el.children) do watch(child) end
end

local function down(e)
  local i,el = e.player_index,e.element
  local s = state(i)
  if not s then return end
  M.cancel(i)
  if not (el and el.valid and s.root.valid) then return end
  local source = s.handles[el.index]
  if not (source and source.element==el and s.hover==el and available(el)) then return end
  -- Cover gaps outside the host without moving any of its children.
  watch(s.root)
  local p = game.get_player(i)
  local outside = p.gui.screen.add{type="empty-widget",raise_hover_events=true}
  outside.location = {0,0}
  outside.style.size = {math.ceil(p.display_resolution.width/p.display_scale),
                        math.ceil(p.display_resolution.height/p.display_scale)}
  s.root.bring_to_front()
  s.press = {source=source, outside=outside, tick=e.tick}
  -- Factorio releases the visual pressed state when leaving a button.
  if el.type=="button" or el.type=="sprite-button" then
    s.press.was_toggled = el.toggled
    el.toggled = true
  end
end

local function light_targets(s, press)
  local lit = {}
  for key,target in pairs(s.targets) do
    if target.group == press.source.group and available(target.element) then
      lit[key] = target
      paint(target, "active")
    end
  end
  return lit
end

local function leave(e)
  local s = state(e.player_index)
  if not s then return end
  if s.hover == e.element then s.hover=nil end
  local press = s.press
  if not press or press.source.element ~= e.element then return end
  if press.allowed then
    -- A second leave can be the only signal over a non-interactive gap.
    press.released = e.tick
    return
  end
  press.allowed = light_targets(s, press)
  for key,target in pairs(press.preview or {}) do
    if not press.allowed[key] then paint(target, nil) end
  end
  press.preview = nil
  accent(press.source, "source")
end

local function hover(e)
  local i,el = e.player_index,e.element
  local s = state(i)
  if not s or not el.valid then return end
  s.hover = s.handles[el.index] and el or nil
  local press = s.press
  if not (press and press.allowed) then return end
  -- A second motion can report two destinations in the same tick before
  -- release. Discard ambiguous input instead of committing the first hit.
  local target = press.allowed[el.index]
  if not target or target.element~=el or (press.pending and press.pending~=target) then
    M.cancel(i)
    return
  end
  press.pending = target
  if press.outside.valid then press.outside.destroy() end
end

local function tick(e, pulse, onMove)
  for i,s in pairs(storage.dnd or {}) do
    local press = s.press
    if s.flash and e.tick>=s.flash.expires then clear_confirmation(s) end
    if not s.root.valid then
      M.detach(i)
    elseif press then
      if not available(press.source.element) or e.tick-press.tick > 1800 then
        M.cancel(i)
      elseif press.pending then
        local target = press.pending
        -- Clear first. The callback may destroy and rebuild the entire list.
        M.cancel(i)
        if available(target.element) then
          local event = move(i, press.source, target)
          if event then onMove(event) end
        end
      elseif press.released then
        M.cancel(i)
      elseif not press.allowed and not press.preview and e.tick-press.tick>=8 then
        -- Visual feedback if capture delays leave. Only leave can enable drops.
        press.preview = light_targets(s, press)
      elseif pulse and press.allowed then
        if press.refresh and press.refresh.valid then press.refresh.destroy() end
        local r = game.get_player(i).gui.screen.add{type="empty-widget",ignored_by_interaction=true}
        r.location = {-100,-100}
        r.style.size = {1,1}
        press.refresh = r
      end
    end
  end
end

function M.handlers(onMove, options)
  local function cancel(e) M.cancel(e.player_index) end
  return {
    [prefix.."down"]=down, [prefix.."cancel"]=cancel,
    [E.on_gui_hover]=hover,
    [E.on_gui_leave]=leave, [E.on_gui_click]=cancel,
    [E.on_gui_closed]=cancel, [E.on_player_left_game]=cancel,
    [E.on_player_removed]=function(e) M.detach(e.player_index) end,
    [E.on_player_display_resolution_changed]=cancel,
    [E.on_player_display_scale_changed]=function(e)
      cancel(e)
      local s = state(e.player_index)
      if not s then return end
      local scale = game.get_player(e.player_index).display_scale
      for _,target in pairs(s.targets) do
        if target.ink and target.element.valid then layout(target,scale) end
      end
    end,
    [E.on_tick]=function(e) tick(e,options and options.pulse,onMove) end
  }
end

return M
