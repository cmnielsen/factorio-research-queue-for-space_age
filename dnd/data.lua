-- One copy per host mod. Use the data-stage mod name supplied by the caller.
return function(prefix)
  local function pixel(suffix, tint)
    data:extend{{type="sprite", name=prefix..suffix,
      filename="__core__/graphics/white-square.png", size=10, tint=tint,
      flags={"gui-icon"}}}
  end
  -- Idle separators darken only the line itself.
  pixel("-dnd-idle", {0,0,0,0.4})
  pixel("-dnd-active", {1,0.8275,0.29})
  pixel("-dnd-confirmed", {1,1,1})
  pixel("-dnd-source", {93,70,31})
  pixel("-dnd-arrival", {48,78,86})
  local styles = data.raw["gui-style"].default
  -- draggable_space_header inherits the ribs from draggable_space.
  -- Use the game's tintable research queue grip for hover and capture.
  local function ribs(color)
    local set = table.deepcopy(styles.technology_slot.drag_handle_style.graphical_set)
    for _,part in ipairs({"top","center","bottom"}) do set.base[part].tint=color end
    return set
  end
  local pressed = ribs({255,194,67})
  styles[prefix.."-dnd-grip"] = {
    type="button_style", parent="button", padding=0, width=40, height=32,
    default_graphical_set=styles.draggable_space.graphical_set,
    hovered_graphical_set=ribs({157,150,137}),
    clicked_graphical_set=pressed,
    selected_graphical_set=pressed,
    selected_hovered_graphical_set=pressed,
    selected_clicked_graphical_set=pressed
  }
  styles[prefix.."-dnd-band"] = {
    type="frame_style", padding=0,
    horizontal_flow_style={type="horizontal_flow_style",horizontal_spacing=0,vertical_align="center"},
    graphical_set={}
  }
  for suffix,key in pairs({down="mouse-button-1",cancel="mouse-button-2"}) do
    data:extend{{type="custom-input",name=prefix.."-dnd-"..suffix,
                 key_sequence=key,consuming="none"}}
  end
end
