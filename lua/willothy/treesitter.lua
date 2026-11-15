-- nvim-treesitter `main` only installs parsers and queries, and maps
-- filetypes to parsers (plugin/filetypes.lua). Highlighting and indentation
-- are enabled per-buffer in the FileType autocmd in willothy/autocmds.lua;
-- textobjects live in configs/editor/textobjects.lua.

require("nvim-treesitter").install({
  "query",
  "javascript",
  "typescript",
  "tsx",
  "c",
  "go",
  "cpp",
  "lua",
  "rust",
  "bash",
  "markdown",
  "markdown_inline",
  "gitcommit",
  "gitignore",
  "git_rebase",
  "git_config",
  "json",
})
