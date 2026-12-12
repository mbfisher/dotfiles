-- Format the code inside fenced blocks in markdown files.
--
-- Prettier formats the markdown itself but skips code blocks in languages it
-- doesn't know, such as Go. conform's "injected" formatter fills that gap: it
-- finds each fenced block and runs that language's formatter on it.
return {
  "stevearc/conform.nvim",
  opts = function(_, opts)
    -- Add "injected" after the markdown formatters the LazyVim markdown extra
    -- already sets (prettier, markdownlint-cli2, markdown-toc), keeping them.
    opts.formatters_by_ft = opts.formatters_by_ft or {}
    local md = opts.formatters_by_ft.markdown or { "prettier" }
    if not vim.tbl_contains(md, "injected") then
      table.insert(md, "injected")
    end
    opts.formatters_by_ft.markdown = md

    -- Use gofmt for Go blocks. Without this, injected uses the formatters set
    -- for Go files (goimports), which scans the whole module to resolve
    -- imports. It starts one goimports per block, all at once, and in a large
    -- repo that pins the CPU and freezes the editor.
    opts.formatters = opts.formatters or {}
    opts.formatters.injected = {
      options = { lang_to_formatters = { go = { "gofmt" } } },
    }
  end,
}
