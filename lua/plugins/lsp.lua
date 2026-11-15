return {
  -- DEVELOPMENT & TESTING --
  {
    "ThePrimeagen/refactoring.nvim",
    config = true,
    cmd = "Refactor",
  },
  {
    -- "willothy/lazydev.nvim",
    "folke/lazydev.nvim",
    -- enabled = false,
    dependencies = {
      "Bilal2453/luvit-meta", -- type defs for vim.uv
    },
    ft = "lua",
    config = function()
      require("lazydev").setup({
        -- exclude = {
        --   "~/projects/lua",
        -- },
        integrations = {
          lspconfig = true,
        },
        library = {
          "luvit-meta/library",
          vim.env.VIMRUNTIME,
          "~/projects/lua/llm-nvim/",
          -- unpack(vim.api.nvim_get_runtime_file("lua/llm/*", true)),
        },
      })
    end,
  },
  {
    "davidmh/mdx.nvim",
    event = { "BufRead *.mdx", "BufEnter *.mdx" },
  },
  {
    "nvim-neotest/neotest",
    config = function()
      require("willothy.testing")
    end,
    dependencies = {
      "rouge8/neotest-rust",
    },
    cmd = "Neotest",
  },
  -- LSP UI --
  {
    "j-hui/fidget.nvim",
    opts = {
      progress = {
        display = {
          overrides = {
            rust_analyzer = { name = "rust-analyzer" },
            lua_ls = { name = "lua-ls" },
          },
        },
      },
    },
    event = "LspAttach",
  },
  {
    "smjonas/inc-rename.nvim",
    config = function()
      require("inc_rename").setup({
        show_message = false,
        post_hook = function(opts)
          local nrenames, nfiles = unpack(vim
            .iter(opts)
            :map(function(_, renames)
              return vim.tbl_count(renames)
            end)
            :fold({ 0, 0 }, function(acc, val)
              acc[1] = acc[1] + val
              acc[2] = acc[2] + 1
              return acc
            end))
          vim.notify(
            string.format(
              "%d instance%s in %d files",
              nrenames,
              nrenames == 1 and "" or "s",
              nfiles
            ),
            vim.log.levels.INFO,
            {
              title = "RENAMED",
            }
          )
        end,
      })
    end,
    cmd = "IncRename",
  },
  -- LANGUAGE SERVERS & RELATED TOOLS --
  {
    "williamboman/mason.nvim",
    cmd = "Mason",
    config = true,
  },
  {
    "neovim/nvim-lspconfig",
    config = function()
      require("willothy.lsp")
    end,
    event = "VeryLazy",
  },
  -- {
  --   "Zeioth/garbage-day.nvim",
  --   config = true,
  --   event = "LspAttach",
  -- },
  -- {
  --   "p00f/clangd_extensions.nvim",
  --   config = true,
  --   event = "LspAttach",
  -- },
  -- DIAGNOSTICS & FORMATTING --
  {
    "stevearc/conform.nvim",
    config = function()
      require("willothy.formatting")
    end,
    event = "BufWritePre",
  },
  {
    "mfussenegger/nvim-lint",
    config = function()
      require("willothy.linting")
    end,
    event = "VeryLazy",
  },
  {
    "dgagn/diagflow.nvim",
    config = function()
      require("willothy.diagnostics")
    end,
    event = "DiagnosticChanged",
  },
  {
    "boltlessengineer/sense.nvim",
    -- enabled = false,
    init = function()
      vim.g.sense_nvim = {
        -- show hint in statuscolumn, but not in the window itself
        presets = {
          virtualtext = {
            enabled = false,
          },
          statuscolumn = {
            enabled = true,
          },
        },
      }
    end,
    event = "DiagnosticChanged",
  },
  {
    "windwp/nvim-ts-autotag",
    opts = {},
    event = { "BufReadPre", "BufNewFile" },
  },
  -- COMPLETION --
  {
    "Saghen/blink.cmp",
    dependencies = {
      "Saghen/blink.compat",
      "Saghen/blink.lib",
      -- "giuxtaposition/blink-cmp-copilot",
      "fang2hou/blink-copilot",
      -- "copilotlsp-nvim/copilot-lsp",

      -- "Kaiser-Yang/blink-cmp-avante",

      -- "rafamadriz/friendly-snippets",
      "Saecki/crates.nvim",
    },
    version = "*",
    event = { "InsertEnter", "CmdlineEnter" },
    -- build = function()
    --   local blink = require("blink.cmp")
    --
    --   blink
    --     .download()
    --     :catch(function(err)
    --       vim.notify(
    --         string.format("Failed to download blink.cmp: %s", err),
    --         vim.log.levels.WARN
    --       )
    --
    --       return blink.build()
    --     end)
    --     :pwait()
    -- end,
    config = function()
      require("willothy.completion")
    end,
  },
  {
    "windwp/nvim-autopairs",
    opts = {
      disable_filetype = { "snacks_picker_input" },
    },
    event = "InsertEnter",
  },
  -- AI
  {
    "copilotlsp-nvim/copilot-lsp",
    enabled = false,
    dependencies = {
      "fang2hou/blink-copilot",
    },
    -- dir = "~/projects/lua/copilot-lsp",
    init = function()
      vim.g.copilot_nes_debounce = 250
      vim.lsp.enable("copilot_ls")
    end,
  },
  {
    "folke/sidekick.nvim",
    event = "VeryLazy",
    config = function()
      require("sidekick").setup({
        nes = {
          -- togglable via vim.g.sidekick_nes / vim.b[buf].sidekick_nes
          enabled = function(buf)
            return vim.g.sidekick_nes ~= false
              and vim.b[buf].sidekick_nes ~= false
          end,
        },
      })

      vim.api.nvim_create_user_command("Sidekick", function(args)
        local cli = require("sidekick.cli")

        local actions = {
          -- start/attach a CLI tool and show its window. cli.toggle() only
          -- shows an already-running tool, so select() is what opens one.
          select = function()
            cli.select()
          end,
          -- show/hide the window of a running tool
          toggle = function()
            cli.toggle({ focus = true })
          end,
          -- toggle focus between the editor and the CLI window
          focus = function()
            cli.focus()
          end,
          -- pick a prompt to send
          prompt = function()
            cli.prompt()
          end,
          close = function()
            cli.close()
          end,
        }

        local fn = actions[args.fargs[1] or "select"]
        if not fn then
          vim.notify(
            string.format("Sidekick: no such subcommand %q", args.fargs[1]),
            vim.log.levels.WARN
          )
          return
        end
        fn()
      end, {
        nargs = "*",
        complete = function()
          return { "select", "toggle", "focus", "prompt", "close" }
        end,
      })
    end,
  },
  -- SURROUNDS --
  {
    "kylechui/nvim-surround",
    config = true,
    event = "VeryLazy",
  },
  -- DEBUGGING --
  {
    "mfussenegger/nvim-dap",
    dependencies = {
      "theHamsta/nvim-dap-virtual-text",
    },
  },
  {
    "rcarriga/nvim-dap-ui",
    dependencies = {
      "mfussenegger/nvim-dap",
    },
    config = function()
      require("willothy.debugging")
    end,
    cmd = {
      "DapContinue",
      "DapNew",
      "DapToggleBreakpoint",
      "DapClearBreakpoints",
      "DapTerminate",
    },
    keys = {
      {
        "<leader>dc",
        function()
          require("dap").continue()
        end,
        desc = "continue",
      },
      {
        "<leader>db",
        function()
          require("dap").toggle_breakpoint()
        end,
        desc = "breakpoint",
      },
      {
        "<leader>do",
        function()
          require("dap").step_over()
        end,
        desc = "step over",
      },
      {
        "<leader>di",
        function()
          require("dap").step_into()
        end,
        desc = "step into",
      },
      {
        "<leader>dO",
        function()
          require("dap").step_out()
        end,
        desc = "step out",
      },
      {
        "<leader>du",
        function()
          require("dapui").toggle()
        end,
        desc = "ui",
      },
      {
        "<leader>dt",
        function()
          require("dap").terminate()
        end,
        desc = "terminate",
      },
    },
  },
  -- Individual debugger plugins
  "jbyuki/one-small-step-for-vimkind",
}
