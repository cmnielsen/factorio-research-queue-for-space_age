-- Keyboard shortcuts
data:extend{
  {
    type = 'custom-input',
    name = 'rq-toggle-main-window',
    key_sequence = 'SHIFT + T',
    order = 'a',
  },
  {
    type = 'custom-input',
    name = 'rq-focus-search',
    key_sequence = 'CONTROL + F',
    order = 'b',
  },
  -- Mouse buttons used to drag queue rows; the click still reaches the game
  {type = 'custom-input', name = 'rq-drag-start', key_sequence = 'mouse-button-1', consuming = 'none', order = 'c'},
  {type = 'custom-input', name = 'rq-drag-cancel', key_sequence = 'mouse-button-2', consuming = 'none', order = 'd'},
}
