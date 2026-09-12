-- lsp.lua — LSP（Language Server Protocol）の共通設定
--
-- このファイルは言語に共通の設定だけを置く。
-- nimlangserver の起動設定など、言語・プロジェクトに依存するものは
-- プロジェクトローカルの .nvim.lua 側に置く。
--
-- cmp.lua のジェネリック補完は、nimlangserver の hover / detail に頼らず
-- 名前の一覧で判定する方式になっている。そのため、このファイルに
-- hover のタイムアウトや didChange の調整を追加する必要はない。

return {
  "neovim/nvim-lspconfig",
  config = function()
    -- Neovim 0.11系以降の vim.lsp.config がある場合、すべてのLSPへ
    -- nvim-cmp用の補完 capability を共通適用する。
    if vim.lsp and vim.lsp.config then
      local capabilities = vim.lsp.protocol.make_client_capabilities()
      local ok_cmp, cmp_nvim_lsp = pcall(require, "cmp_nvim_lsp")

      if ok_cmp then
        capabilities = cmp_nvim_lsp.default_capabilities(capabilities)
      end

      vim.lsp.config("*", {
        capabilities = capabilities,
      })
    end

    -- 診断（エラー・警告）表示の共通設定。
    vim.diagnostic.config({
      virtual_text = {
        -- 複数の診断ソースがある場合だけソース名を表示する。
        source = "if_many",
        spacing = 1,
      },
      underline = true,
      signs = {
        text = {
          [vim.diagnostic.severity.ERROR] = "E",
          [vim.diagnostic.severity.WARN] = "W",
          [vim.diagnostic.severity.INFO] = "I",
          [vim.diagnostic.severity.HINT] = "H",
        },
      },
      -- 入力中も診断を更新する。競技プログラミングでは型エラーをすぐ見られる。
      update_in_insert = true,
      severity_sort = true,
      float = {
        border = "rounded",
        source = "if_many",
        scope = "cursor",
        focus = false,
      },
    })

    -- LSPがバッファへ接続した時だけ有効にするbuffer-localキーマップ。
    vim.api.nvim_create_autocmd("LspAttach", {
      group = vim.api.nvim_create_augroup("UserLspKeymaps", { clear = true }),
      callback = function(ev)
        local opts = { buffer = ev.buf, silent = true }

        -- カーソル位置の型情報・説明を表示する。
        vim.keymap.set("n", "K", vim.lsp.buf.hover, opts)

        -- 定義・宣言・参照・実装へ移動する。
        vim.keymap.set("n", "gd", vim.lsp.buf.definition, opts)
        vim.keymap.set("n", "gD", vim.lsp.buf.declaration, opts)
        vim.keymap.set("n", "gr", vim.lsp.buf.references, opts)
        vim.keymap.set("n", "gi", vim.lsp.buf.implementation, opts)

        -- リネーム、コードアクション。
        vim.keymap.set("n", "<Leader>rn", vim.lsp.buf.rename, opts)
        vim.keymap.set("n", "<Leader>ca", vim.lsp.buf.code_action, opts)

        -- 前後の診断へ移動する。
        vim.keymap.set("n", "[d", vim.diagnostic.goto_prev, opts)
        vim.keymap.set("n", "]d", vim.diagnostic.goto_next, opts)
      end,
    })
  end,
}
