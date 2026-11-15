local dropbar = require("dropbar")
local icons = require("willothy.ui.icons")

local enable = function(buf, win, _)
  buf = vim._resolve_bufnr(buf)
  if
    not vim.api.nvim_buf_is_valid(buf)
    or not vim.api.nvim_win_is_valid(win)
  then
    return false
  end

  if
    not vim.api.nvim_buf_is_valid(buf)
    or not vim.api.nvim_win_is_valid(win)
    or vim.fn.win_gettype(win) ~= ""
    or vim.wo[win].winbar ~= ""
    or vim.bo[buf].ft == "help"
  then
    return false
  end

  local stat = vim.uv.fs_stat(vim.api.nvim_buf_get_name(buf))
  if stat and stat.size > 1024 * 1024 then
    return false
  end

  local filetype = vim.bo[buf].filetype
  local disabled = {
    ["oil"] = true,
    ["trouble"] = true,
    ["qf"] = true,
    ["noice"] = true,
    ["dapui_scopes"] = true,
    ["dapui_breakpoints"] = true,
    ["dapui_stacks"] = true,
    ["dapui_watches"] = true,
    ["dapui_console"] = true,
    ["dap-repl"] = true,
    ["neocomposer-menu"] = true,
  }
  if disabled[filetype] then
    return false
  end

  -- if
  --   vim.bo[buf].buftype == "terminal" and vim.bo[buf].filetype ~= "terminal"
  -- then
  --   return false
  -- end

  return vim.bo[buf].ft == "markdown"
    or pcall(vim.treesitter.get_parser, buf)
    or not vim.tbl_isempty(vim.lsp.get_clients({
      bufnr = buf,
      method = "textDocument/documentSymbol",
    }))
end

local close = function()
  local menu = require("dropbar.utils").menu.get_current()
  if not menu then
    return
  end
  menu:close()
end

-- dropbar's terminal source, with each terminal's program status
-- (willothy.ui.term_status) as its icon, in the state's color, and after its
-- name. The menu lists every terminal through the same buf_info, so all of
-- them show their status there too.
local terminal_source = {}

---@param buf integer
---@return dropbar_symbol_opts_t
local function terminal_info(buf)
  local configs = require("dropbar.configs")
  local ts = require("willothy.ui.term_status")
  local info = {
    icon = configs.eval(configs.opts.sources.terminal.icon, buf),
    name = configs.eval(configs.opts.sources.terminal.name, buf),
    icon_hl = "DropBarIconKindTerminal",
    name_hl = "DropBarKindTerminal",
    -- menu entries are merged copies of these symbols and keep this field,
    -- so a status change can find and update them in place
    term_buf = buf,
  }
  local record = ts.get(buf)
  if record then
    local display = ts.display[record.state]
    local label = ts.label(buf, record)
    info.icon = display.icon .. " "
    info.icon_hl = display.hl
    if label ~= "" then
      info.name = info.name .. " · " .. label
    end
  end
  return info
end

---@param buf integer
---@return dropbar_symbol_t[]
function terminal_source.get_symbols(buf)
  local bar = require("dropbar.bar")
  local configs = require("dropbar.configs")
  buf = vim._resolve_bufnr(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return {}
  end

  local current = terminal_info(buf)
  current.siblings = vim
    .iter(vim.api.nvim_list_bufs())
    :filter(function(b)
      return vim.bo[b].buftype == "terminal"
    end)
    :enumerate()
    :map(function(i, b)
      local is_current = b == buf
      local entry = is_current and current or terminal_info(b)
      entry.jump = function()
        vim.api.nvim_win_set_buf(current.bar.win, b)
      end
      entry.sibling_idx = i
      if is_current and not configs.opts.sources.terminal.show_current then
        return
      end
      return bar.dropbar_symbol_t:new(entry)
    end)
    :totable()

  return { bar.dropbar_symbol_t:new(current) }
end

-- On a status change, update that terminal's symbols in place, in its bars
-- and in any open menu. Updating the bar instead would delete its symbols,
-- which closes their menus.
vim.api.nvim_create_autocmd("User", {
  group = vim.api.nvim_create_augroup("willothy.dropbar.term_status", {
    clear = true,
  }),
  pattern = "TermStatusChanged",
  callback = function(ev)
    local buf = ev.data.buf
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    local info = terminal_info(buf)
    local function refresh(sym)
      if sym.term_buf ~= buf or sym.icon_hl == "dropbarIconUIIndicator" then
        return false
      end
      sym.icon = info.icon
      sym.icon_hl = info.icon_hl
      sym.name = info.name
      return true
    end

    for _, bars in pairs(_G.dropbar and _G.dropbar.bars or {}) do
      for _, b in pairs(bars) do
        local hit = false
        for _, sym in ipairs(b.components or {}) do
          hit = refresh(sym) or hit
          -- the list a menu opened from this symbol will show
          for _, sibling in ipairs(sym.siblings or {}) do
            refresh(sibling)
          end
        end
        if hit then
          b:redraw()
        end
      end
    end

    for _, menu in pairs(_G.dropbar and _G.dropbar.menus or {}) do
      -- fuzzy finding swaps the entries out; leave those menus alone
      if not menu.fzf_state then
        local hit = false
        for _, entry in ipairs(menu.entries or {}) do
          for _, sym in ipairs(entry.components or {}) do
            hit = refresh(sym) or hit
          end
        end
        if hit and menu.buf and vim.api.nvim_buf_is_valid(menu.buf) then
          -- as dropbar's make_buf does: fill while writable, then lock
          vim.bo[menu.buf].modifiable = true
          menu:fill_buf()
          vim.bo[menu.buf].modifiable = false
          if menu.win and vim.api.nvim_win_is_valid(menu.win) then
            menu:update_current_context_hl(
              vim.api.nvim_win_get_cursor(menu.win)[1]
            )
          end
        end
      end
    end
  end,
})

-- dropbar's default sources, with terminal_source for terminals
local function bar_sources(buf, _)
  local sources = require("dropbar.sources")
  if vim.bo[buf].ft == "markdown" then
    return { sources.path, sources.markdown }
  end
  if vim.bo[buf].buftype == "terminal" then
    return { terminal_source }
  end
  return {
    sources.path,
    require("dropbar.utils").source.fallback({
      sources.lsp,
      sources.treesitter,
    }),
  }
end

-- vim.api.nvim_set_hl(0, "DropBarHover", {
--   link = "Visual",
--   -- italic = true,
--   -- underline = true,
-- })

dropbar.setup({
  sources = {
    terminal = {
      name = function(buf)
        local term = require("toggleterm.terminal").find(function(term)
          return term.bufnr == buf
        end)
        local name
        if term then
          name = term.display_name or term.cmd or term.name
        else
          name = vim.api.nvim_buf_get_name(buf)
        end
        return " " .. name
      end,
      name_hl = "Normal",
    },
    lsp = {
      valid_symbols = {
        "File",
        "Module",
        "Namespace",
        -- "Package",
        "Class",
        "Method",
        "Property",
        "Field",
        "Constructor",
        "Enum",
        "Interface",
        "Function",
        "Variable",
        "Constant",
        "String",
        "Number",
        "Boolean",
        "Array",
        "Object",
        "Keyword",
        "Null",
        "EnumMember",
        "Struct",
        "Event",
        "Operator",
        "TypeParameter",
      },
      max_depth = 6,
    },
    treesitter = {
      valid_types = {
        -- "array",
        -- "boolean",
        -- "break_statement",
        "call",
        -- "case_statement",
        "class",
        "constant",
        -- "constructor",
        -- "continue_statement",
        -- "delete",
        -- "do_statement",
        "element",
        "enum",
        "enum_member",
        -- "event",
        -- "for_statement",
        "function",
        -- "h1_marker",
        -- "h2_marker",
        -- "h3_marker",
        -- "h4_marker",
        -- "h5_marker",
        -- "h6_marker",
        -- "if_statement",
        "interface",
        -- "keyword",
        -- "macro",
        "method",
        "module",
        "namespace",
        -- "null",
        -- "number",
        -- "operator",
        "package",
        -- "pair",
        "property",
        "reference",
        -- "repeat",
        -- "rule_set",
        -- "scope",
        -- "specifier",
        "struct",
        -- "switch_statement",
        -- "type",
        -- "type_parameter",
        -- "unit",
        -- "value",
        -- "variable",
        -- "while_statement",
        -- "declaration",
        "field",
        -- "identifier",
        -- "object",
        -- "statement",
      },
      max_depth = 6,
    },
    path = {
      preview = "previous",
    },
  },
  icons = {
    kinds = {
      symbols = icons.kinds,
    },
    ui = {
      bar = {
        separator = string.format(" %s ", icons.separators.angle_quote.right),
        extends = icons.misc.ellipse,
      },
    },
  },
  bar = {
    enable = enable,
    sources = bar_sources,
    attach_events = {
      -- "OptionSet",
      "BufWinEnter",
      "BufWritePost",
      -- "FileType",
      "BufEnter",
      -- "TermEnter",
    },
    padding = {
      left = 0,
      right = 1,
    },
  },
  menu = {
    keymaps = {
      q = close,
      ["<Esc>"] = close,
    },
    quick_navigation = true,
    scrollbar = {
      background = false,
    },
  },
  fzf = {
    prompt = "%#GitSignsAdd# ",
    keymaps = {
      ["<C-j>"] = function()
        require("dropbar.api").fuzzy_find_navigate("down")
      end,
      ["<C-k>"] = function()
        require("dropbar.api").fuzzy_find_navigate("up")
      end,
    },
  },
})

---@diagnostic disable-next-line: duplicate-set-field
vim.ui.select = function(items, opts, on_choice)
  local title = opts.prompt
  if title then -- add padding
    if not vim.startswith(title, " ") then
      title = string.format(" %s", title)
    end
    if not vim.endswith(title, " ") then
      title = string.format("%s ", title)
    end
  end
  return require("dropbar.utils.menu").select(
    items,
    vim.tbl_deep_extend("force", opts, {
      prompt = title,
    }),
    on_choice
  )
end

-- vim.go.winbar = "%{%v:lua.dropbar()%}"
