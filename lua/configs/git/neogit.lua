require("neogit").setup({
  kind = "auto",
  integrations = {
    diffview = true,
  },
  log_view = {
    kind = "split",
  },
  reflog_view = {
    kind = "split",
  },
})
