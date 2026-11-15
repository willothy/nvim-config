-- overseer v1's toggleterm strategy, which v2 removed (stevearc/overseer.nvim
-- 5764e36), ported to v2's strategy interface. v2 loads strategies from
-- `overseer.strategy.<name>`, so this file makes `"toggleterm"` work again.

local shell = require("overseer.shell")
local util = require("overseer.util")

local terminal = require("toggleterm.terminal")

-- Neovim sends SIGHUP to PTY processes on exit, which some programs ignore.
-- Stop and wait for every running task explicitly so none are orphaned.
local running = {}
vim.api.nvim_create_autocmd("VimLeavePre", {
  group = vim.api.nvim_create_augroup(
    "willothy.overseer.toggleterm",
    { clear = true }
  ),
  callback = function()
    local job_ids = vim.tbl_keys(running)
    for _, job_id in ipairs(job_ids) do
      vim.fn.jobstop(job_id)
    end
    vim.fn.jobwait(job_ids)
  end,
})

-- toggleterm's own autocmds often enter insert mode when a terminal opens;
-- go back to the mode we were in when the task started.
local function restore_mode(prev_mode)
  vim.defer_fn(function()
    local mode = vim.api.nvim_get_mode().mode
    if mode ~= prev_mode and mode:find("i") == 1 then
      vim.api.nvim_feedkeys(
        vim.api.nvim_replace_termcodes("<Esc>", true, true, true),
        "n",
        false
      )
      if prev_mode:find("[vV]") == 1 then
        vim.cmd.normal({ bang = true, args = { "gv" } })
      end
    end
  end, 10)
end

---@class overseer.ToggleTermStrategy : overseer.Strategy
---@field private opts overseer.ToggleTermStrategyOpts
---@field private term? Terminal
local ToggleTermStrategy = {}

---@class overseer.ToggleTermStrategyOpts
---@field use_shell? boolean load user shell before running task
---@field size? number the size of the split if direction is vertical or horizontal
---@field direction? "vertical"|"horizontal"|"tab"|"float"
---@field highlights? table map to a highlight group name and a table of it's values
---@field auto_scroll? boolean automatically scroll to the bottom on task output
---@field close_on_exit? boolean close the terminal and delete terminal buffer (if open) after task exits
---@field quit_on_exit? "never"|"always"|"success" close the terminal window (if open) after task exits
---@field open_on_start? boolean toggle open the terminal automatically when task starts
---@field hidden? boolean cannot be toggled with normal ToggleTerm commands
---@field on_create? fun(term: table) function to execute on terminal creation

---@param opts? overseer.ToggleTermStrategyOpts
---@return overseer.Strategy
function ToggleTermStrategy.new(opts)
  opts = vim.tbl_extend("keep", opts or {}, {
    use_shell = false,
    close_on_exit = false,
    quit_on_exit = "never",
    open_on_start = true,
    hidden = false,
  })
  return setmetatable({ opts = opts }, { __index = ToggleTermStrategy })
end

function ToggleTermStrategy:reset()
  if self.term then
    self.term:shutdown()
    self.term = nil
  end
end

function ToggleTermStrategy:get_bufnr()
  return self.term and self.term.bufnr
end

---@param task overseer.Task
function ToggleTermStrategy:start(task)
  local mode = vim.api.nvim_get_mode().mode
  local stdout_iter = util.get_stdout_line_iter()

  local function on_stdout(data)
    task:dispatch("on_output", data)
    local lines = stdout_iter(data)
    if not vim.tbl_isempty(lines) then
      task:dispatch("on_output_lines", lines)
    end
  end

  local cmd = task.cmd
  if type(cmd) == "table" then
    cmd = shell.escape_cmd(cmd, "strong")
  end

  self.term = terminal.Terminal:new({
    cmd = not self.opts.use_shell and cmd or nil,
    env = task.env,
    highlights = self.opts.highlights,
    dir = task.cwd,
    direction = self.opts.direction,
    auto_scroll = self.opts.auto_scroll,
    close_on_exit = self.opts.close_on_exit,
    hidden = self.opts.hidden,
    on_create = function(t)
      running[t.job_id] = true

      if self.opts.on_create then
        self.opts.on_create(t)
      end

      if self.opts.use_shell then
        t:send(cmd)
        t:send("exit " .. (vim.o.shell:find("fish") and "$status" or "$?"))
      end
    end,
    on_stdout = function(t, _, data)
      if t == self.term then
        on_stdout(data)
      end
    end,
    on_exit = function(t, job_id, code)
      running[job_id] = nil
      if t ~= self.term then
        return
      end
      -- flush the last line
      on_stdout({ "" })
      if vim.v.exiting == vim.NIL then
        ---@diagnostic disable-next-line: invisible
        task:on_exit(code)
      end

      if
        self.opts.quit_on_exit == "always"
        or (self.opts.quit_on_exit == "success" and code == 0)
      then
        t:close()
      end
    end,
  })

  if self.opts.open_on_start then
    self.term:toggle(self.opts.size)
  else
    self.term:spawn()
  end

  -- v2 sets the output buffer's filetype to OverseerOutput right after start;
  -- put toggleterm's back so the terminal keeps its edgy panel and winbar.
  local bufnr = self.term.bufnr
  vim.schedule(function()
    if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
      vim.bo[bufnr].filetype = require("toggleterm.constants").FILETYPE
    end
  end)

  restore_mode(mode)
end

function ToggleTermStrategy:stop()
  if self.term and self.term.job_id then
    vim.fn.jobstop(self.term.job_id)
  end
end

function ToggleTermStrategy:dispose()
  self:reset()
end

return ToggleTermStrategy
