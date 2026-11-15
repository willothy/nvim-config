require("otter").setup({
  set_filetype = true,
})

local otter = require("otter")

vim.g.markdown_fenced_languages = {
  "lua",
  "rust",
}

-- otter serves the code blocks as an LSP, so the global gd/K
-- (vim.lsp.buf.definition/hover) work in them
vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("willothy.otter", { clear = true }),
  pattern = "markdown",
  callback = function(ev)
    if vim.b[ev.buf].otter_activated then
      return
    end
    vim.b[ev.buf].otter_activated = true
    vim.api.nvim_buf_call(ev.buf, function()
      otter.activate({ "rust", "lua" }, true)
    end)
  end,
})
