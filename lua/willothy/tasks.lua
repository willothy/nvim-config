-- lua/overseer/strategy/toggleterm.lua; v2 has no default-strategy option,
-- so it's set on every task that doesn't pick its own (see below)
local strategy = {
  "toggleterm",
  use_shell = false,
  direction = "horizontal",
  open_on_start = false,
  close_on_exit = false,
  quit_on_exit = "success",
}

local opts = {
  form = {
    border = "solid",
    win_opts = {
      winblend = 0,
      winhl = "FloatBorder:NormalFloat",
    },
  },
  task_win = {
    border = "solid",
    win_opts = {
      winblend = 0,
      winhl = "FloatBorder:NormalFloat",
    },
  },
  task_list = {
    direction = "right",
  },
}

local overseer = require("overseer")

overseer.setup(opts)

-- Every task (templates, :OverseerShell, overseer.new_task) is built by
-- overseer.task's Task.new, which callers look up at call time
local Task = require("overseer.task")
local task_new = Task.new
function Task.new(task_opts)
  if task_opts and task_opts.strategy == nil then
    task_opts.strategy = vim.deepcopy(strategy)
  end
  return task_new(task_opts)
end

vim.api.nvim_create_user_command("OverseerFloatLast", function()
  local tasks = overseer.list_tasks({
    sort = require("overseer.task_list").sort_newest_first,
  })
  if vim.tbl_isempty(tasks) then
    vim.notify("No tasks found", vim.log.levels.WARN)
  else
    overseer.run_action(tasks[1], "open float")
  end
end, {})

local float = require("snacks").win.new({
  border = "solid",
  relative = "editor",
  width = 30,
  height = function(self)
    if self:buf_valid() then
      local buf_height = vim.api.nvim_buf_line_count(self.buf)
      return math.min(buf_height, 30)
    end
    return 0
  end,
  row = 2,
  col = function()
    return vim.o.columns - 30 - 3
  end,

  show = false,
  backdrop = false,

  title_pos = "center",
  title = { { "  Tasks ", "OverseerTitle" } },
  fixbuf = true,

  on_buf = function(self)
    overseer.list_tasks()
    local buf = require("overseer.task_list").get_or_create_bufnr()
    vim.bo[buf].filetype = "OverseerList"
    self.buf = buf

    vim.api.nvim_create_autocmd("User", {
      pattern = "OverseerListUpdate",
      -- a clearing augroup so reopening the window replaces this handler rather
      -- than stacking another
      group = vim.api.nvim_create_augroup(
        "willothy.tasks.list_update",
        { clear = true }
      ),
      callback = vim.schedule_wrap(function()
        if self.buf and vim.api.nvim_buf_is_valid(self.buf) then
          self:update()
        end
      end),
    })
  end,

  on_win = function(self)
    self:on(
      "VimResized",
      vim.schedule_wrap(function()
        self:update()
      end),
      {
        buffer = self.buf,
      }
    )

    local error = vim.api.nvim_get_hl(0, {
      name = "DiagnosticInfo",
      link = false,
    })
    local title = vim.api.nvim_get_hl(0, {
      name = "Normal",
      link = false,
    })
    vim.api.nvim_set_hl(0, "OverseerTitle", {
      bg = error.fg,
      fg = title.bg,
    })
  end,
})

local toggle = require("snacks").toggle.new({
  name = "Overseer Menu",
  notify = false,
  get = function()
    return float:valid()
      and float.win == require("overseer.window").get_win_id()
  end,
  set = vim.schedule_wrap(function(open)
    if open == false then
      float:hide()
    else
      float:show()
    end
  end),
})

toggle:map("<leader>uo")

return toggle
