-- cmp.lua — nvim-cmp（入力補完ポップアップ）の共通設定
--
-- ここに置くのは「どのプロジェクトでも使う」補完だけ。
-- 過去解答の横断検索・ライブラリのinclude/import・Snippet一覧検索は
-- Telescope 側（プロジェクトローカル設定）へ置き、cmp は LSP と
-- LuaSnip という共通で安全な二本柱だけを使う。
--
-- ジェネリック判定について
-- ------------------------
-- nimlangserver の補完結果では、HashSet のような型について
-- 「ジェネリック型である」という情報を安定して取得できなかった。
-- detail / documentation / hover を使って動的に判定する方式は採用しない。
--
-- 代わりに、AtCoder でよく使う Nim 標準ライブラリのジェネリック型・関数を
-- 下の明示的な一覧で管理する。
--
--   newSeq を確定      -> newSeq[]() （カーソルは [] の中）
--   HashSet を確定     -> HashSet[]  （カーソルは [] の中）
--   通常の関数 foo を確定 -> foo()    （カーソルは () の中）
--   通常の型 int を確定   -> int       （何も追加しない）
--
-- 一覧に無いジェネリックを使いたくなった場合だけ、対応する表に
-- 名前 = true を一行追加する。LSP への問い合わせ・待ち時間・タイムアウトは
-- 一切無いため、確定と同時に処理される。

local DEBUG = false
local DEBUG_LOG_PATH = vim.fn.stdpath("state") .. "/cmp_debug.log"

-- 関数・テンプレート用。
-- 確定時に []() を入れる名前を列挙する。
--
-- 例: newSeq[int](n)
--
-- 型推論だけでも呼べる関数をここに加えるかは好みでよい。
-- 不要なら該当行を削除すれば、通常どおり () だけが入る。
local GENERIC_CALLABLES = {
  newSeq = true,
  newSeqOfCap = true,
  newSeqUninit = true,
  newSeqWith = true,

  initHashSet = true,
  initOrderedSet = true,
  initTable = true,
  initOrderedTable = true,
  initCountTable = true,
  initDeque = true,
  initHeapQueue = true,
  initCritBitTree = true,
  initRingBuffer = true,
}

-- 型用。
-- 確定時に [] を入れる名前を列挙する。
--
-- 例: var s: HashSet[int]
--
-- seq / array / set は Nim の組み込み構文として補完候補の kind が
-- Class ではない場合もある。その場合この表にあっても本設定は介入せず、
-- 普通に自分で [] を書く。HashSet / Table / Option などの LSP 型候補が
-- この設定の主な対象。
local GENERIC_TYPES = {
  HashSet = true,
  OrderedSet = true,
  Table = true,
  OrderedTable = true,
  CountTable = true,
  Deque = true,
  HeapQueue = true,
  CritBitTree = true,
  RingBuffer = true,
  Option = true,
  Future = true,
  FlowVar = true,
  Channel = true,
  Complex = true,
  Rational = true,
  Slice = true,
  HSlice = true,
}

return {
  "hrsh7th/nvim-cmp",
  dependencies = {
    "L3MON4D3/LuaSnip",
    "saadparwaiz1/cmp_luasnip",
    "hrsh7th/cmp-nvim-lsp",
  },
  config = function()
    local cmp = require("cmp")
    local luasnip = require("luasnip")

    -- プロジェクトローカル設定では cmp.setup.buffer() を使って、
    -- 必要ならこの共通 source に追加の source を重ねられる。
    local function build_sources()
      return cmp.config.sources({
        { name = "luasnip" },
        { name = "nvim_lsp" },
      })
    end

    -- Function / Method を確定した直後に、利用可能なら lsp_signature、
    -- なければ標準の signatureHelp を開く。
    local function trigger_signature_help()
      vim.schedule(function()
        local ok, lsp_signature = pcall(require, "lsp_signature")
        if ok then
          lsp_signature.toggle_float_win()
        else
          vim.lsp.buf.signature_help()
        end
      end)
    end

    -- CompletionItemKind の数値を名前へ戻す。DEBUG 時のログ表示専用。
    local kind_names = {}
    for name, value in pairs(cmp.lsp.CompletionItemKind) do
      if type(value) == "number" then
        kind_names[value] = name
      end
    end

    -- LSP によっては label が "sets.HashSet" のようにモジュール名付きで
    -- 来る可能性もあるため、最後の識別子でも表を引けるようにする。
    local function is_listed(list, label)
      if list[label] then
        return true
      end
      local short_name = label:match("([%a_][%w_]*)$")
      return short_name ~= nil and list[short_name] == true
    end

    -- 入力した文字列の末尾から cursor_offset_from_end 文字だけ左へ移動する。
    -- []() を入れた場合は左へ3文字移動して [] の中央へ、
    -- () を入れた場合は左へ1文字移動して () の中央へ置く。
    local function insert_and_place_cursor(text, cursor_offset_from_end)
      local keys = text .. string.rep("<Left>", cursor_offset_from_end)
      local termcodes = vim.api.nvim_replace_termcodes(keys, true, false, true)
      vim.api.nvim_feedkeys(termcodes, "n", false)
    end

    -- 一覧に無い候補を後で見つけるための任意ログ。
    -- 通常は DEBUG = false のままでよい。
    local function log_debug(label, kind_name, matched)
      if not DEBUG then
        return
      end

      local file = io.open(DEBUG_LOG_PATH, "a")
      if file then
        file:write(string.format(
          "[%s] label=%s kind=%s generic_list_match=%s\n",
          os.date("%H:%M:%S"),
          label,
          kind_name or "?",
          tostring(matched)
        ))
        file:close()
      end
    end

    local function on_confirm_done(evt)
      -- 補完の commit character（例: 候補選択中に . を押す）による確定には
      -- 介入しない。手動の Enter 確定だけを対象にする。
      if evt.commit_character then
        return
      end

      local entry = evt.entry
      local item = entry:get_completion_item()
      local label = item.label or ""
      local kind = entry:get_kind()
      local kinds = cmp.lsp.CompletionItemKind

      local is_callable = kind == kinds.Function or kind == kinds.Method
      local is_type = kind == kinds.Class
        or kind == kinds.Struct
        or kind == kinds.Interface

      if is_callable then
        local generic = is_listed(GENERIC_CALLABLES, label)
        log_debug(label, kind_names[kind], generic)

        if generic then
          insert_and_place_cursor("[]()", 3)
        else
          insert_and_place_cursor("()", 1)
        end

        trigger_signature_help()
        return
      end

      if is_type then
        local generic = is_listed(GENERIC_TYPES, label)
        log_debug(label, kind_names[kind], generic)

        if generic then
          insert_and_place_cursor("[]", 1)
        end
      end
    end

    cmp.event:on("confirm_done", on_confirm_done)

    cmp.setup({
      -- 候補を表示しただけでは先頭候補を選択済みにしない。
      preselect = cmp.PreselectMode.None,
      completion = {
        completeopt = "menu,menuone,noinsert,noselect",
      },

      snippet = {
        expand = function(args)
          luasnip.lsp_expand(args.body)
        end,
      },

      mapping = cmp.mapping.preset.insert({
        -- Ctrl+Space: 手動で補完候補を出す。
        ["<C-Space>"] = cmp.mapping.complete(),

        -- Ctrl+e: 補完候補を閉じる。
        ["<C-e>"] = cmp.mapping.abort(),

        -- Ctrl+n: 候補が開いていれば次へ、閉じていれば補完を開く。
        ["<C-n>"] = cmp.mapping(function()
          if cmp.visible() then
            cmp.select_next_item({ behavior = cmp.SelectBehavior.Select })
          else
            cmp.complete()
          end
        end, { "i", "s" }),

        -- Ctrl+p: 前の候補へ。候補が無ければ元の動作に戻す。
        ["<C-p>"] = cmp.mapping(function(fallback)
          if cmp.visible() then
            cmp.select_prev_item({ behavior = cmp.SelectBehavior.Select })
          else
            fallback()
          end
        end, { "i", "s" }),

        -- Enter: 明示的に選んだ候補だけ確定する。
        -- 未選択なら通常の改行を行うため、意図しない補完確定を防げる。
        ["<CR>"] = cmp.mapping(function(fallback)
          if cmp.visible() then
            local selected = cmp.get_selected_entry()
            if selected then
              cmp.confirm({ select = false })
              return
            end
          end
          fallback()
        end, { "i", "s" }),

        -- 補完ドキュメントをスクロールする。
        ["<C-f>"] = cmp.mapping.scroll_docs(4),
        ["<C-b>"] = cmp.mapping.scroll_docs(-4),
      }),

      sources = build_sources(),
    })
  end,
}
