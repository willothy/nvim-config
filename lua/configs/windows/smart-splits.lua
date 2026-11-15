local smart_splits = require("smart-splits")

smart_splits.setup({
  move = {
    at_edge = "stop",
    same_row = false,
    float = "previous",
  },
  resize = {
    amount = 3,
    ignored_events = {
      "WinResized",
      "BufWinEnter",
      "BufEnter",
      "WinEnter",
    },
  },
})
