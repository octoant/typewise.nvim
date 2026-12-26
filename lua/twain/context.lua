--- The context of a key press: everything rules and handlers look at to
--- decide. The character typed and its partner, the text on each side of the
--- cursor, the identifier right before it and, on demand, the syntax there
--- and the lines around.
---
--- A context is built for every key press, so it must be cheap. The plain
--- fields come from the cursor line alone. The expensive ones (asking
--- treesitter for the node at the cursor, reading 200 lines for brace
--- matching) are lazy: a metatable computes them on first access and
--- stores them with `rawset`, so a decision that never looks at the syntax
--- never pays for it, and one that does pays once.
local treesitter = require("twain.treesitter")

local M = {}

--- What a rule or handler sees. Fields marked lazy are computed the first
--- time they are read. All columns and texts are bytes, as Neovim gives
--- them: `prev` and `next` are single bytes, which is enough for the ASCII
--- characters twain pairs.
---@class twain.Context
---@field open string the character typed (`(`, `"`), "" for a key such as <CR> or <BS>
---@field close string its closing partner (`)`, `"`), "" for a key
---@field kind "bracket"|"quote"|"key" a bracket has a different partner, a quote is its own partner, a key has none
---@field before string text of the line before the cursor
---@field after string text of the line after the cursor
---@field prev string the byte before the cursor, "" at the start of the line
---@field next string the byte after the cursor, "" at the end of the line
---@field word string the identifier (`[%w_]+`) that ends right at the cursor, "" if none
---@field filetype string the filetype at the cursor: the buffer's
---@field syntax "string"|"comment"|false lazy: whether the cursor is in a string or a comment according to treesitter; false in code and without a parser
---@field has_parser boolean lazy: whether the buffer has a treesitter parser
---@field lines_above string lazy: up to 100 lines above the cursor line, joined with "\n"
---@field lines_below string lazy: up to 100 lines below the cursor line, joined with "\n"

-- Treesitter node types differ from grammar to grammar (`string`,
-- `string_literal`, `raw_string_literal`, `template_string`, `char_literal`,
-- `line_comment`, ...), so they are matched by substring rather than by
-- name: one list then covers every language without knowing any of them.

--- Substrings of node types that are string literals.
local STRING_TYPES = { "string", "char", "template", "heredoc", "raw_" }
--- Substrings of node types that are comments.
local COMMENT_TYPES = { "comment" }
--- Substrings of node types that are code inside a string: `{x}` in an
--- f-string, `${x}` in a template literal. Found before the string around
--- them, they make the cursor count as code.
local CODE_TYPES = { "interpolation", "substitution", "template_substitution", "format_expression" }
--- How many ancestors of the node at the cursor are looked at. A string or
--- comment is always close to the leaves; going further up would only find
--- statements and blocks, and cost time.
local MAX_DEPTH = 6

--- Whether a node type contains one of the substrings (plain find, no
--- patterns).
---@param node_type string
---@param patterns string[] plain substrings
---@return boolean
local function type_matches(node_type, patterns)
  for _, pattern in ipairs(patterns) do
    if node_type:find(pattern, 1, true) then
      return true
    end
  end
  return false
end

---@return ("string"|"comment")?, boolean has_parser, TSNode? string_node
local function syntax_at_cursor()
  if not treesitter.fresh_parser() then
    return nil, false
  end
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local ok, node = pcall(vim.treesitter.get_node, {
    pos = { row - 1, math.max(col - 1, 0) },
    ignore_injections = false,
  })
  if not ok then
    return nil, true
  end
  local depth = 0
  while node and depth < MAX_DEPTH do
    local node_type = node:type()
    if type_matches(node_type, CODE_TYPES) then
      return nil, true  -- `{...}` inside an f-string or a template is code again
    elseif type_matches(node_type, COMMENT_TYPES) then
      return "comment", true
    elseif type_matches(node_type, STRING_TYPES) then
      -- `string_content` sits inside `string`: the quotes belong to the outer
      -- node, so climb to the last ancestor that is still a string
      local parent = node:parent()
      while parent and type_matches(parent:type(), STRING_TYPES) do
        node, parent = parent, parent:parent()
      end
      return "string", true, node
    end
    node, depth = node:parent(), depth + 1
  end
  return nil, true
end

--- Fills the lazy syntax fields at once (`syntax`, `has_parser`): they come
--- from the same treesitter lookup.
---@param ctx twain.Context
local function compute_syntax(ctx)
  local syntax, has_parser, _ = syntax_at_cursor()
  rawset(ctx, "syntax", syntax or false)
  rawset(ctx, "has_parser", has_parser)
end

--- Lines read on each side of the cursor line for brace matching. Balanced
--- code cancels out, so the window only bounds the cost; treesitter is not
--- used here because a stray bracket is exactly what breaks its tree.
local BLOCK_LINES = 100

local function compute_block(ctx)
  local row = vim.api.nvim_win_get_cursor(0)[1] - 1
  local above = vim.api.nvim_buf_get_lines(0, math.max(row - BLOCK_LINES, 0), row, false)
  local below = vim.api.nvim_buf_get_lines(0, row + 1, row + 1 + BLOCK_LINES, false)
  rawset(ctx, "lines_above", table.concat(above, "\n"))
  rawset(ctx, "lines_below", table.concat(below, "\n"))
end

--- How to compute each lazy field. Each function fills the field (and its
--- siblings) on the context with `rawset`, then reads it back: from then on
--- the field is a plain value and the metatable is no longer asked.
local LAZY = {
  syntax = function(ctx)
    compute_syntax(ctx)
    return ctx.syntax
  end,
  has_parser = function(ctx)
    compute_syntax(ctx)
    return ctx.has_parser
  end,
  lines_above = function(ctx)
    compute_block(ctx)
    return ctx.lines_above
  end,
  lines_below = function(ctx)
    compute_block(ctx)
    return ctx.lines_below
  end,
}

--- A context for the text of a line and the cursor in it, wherever the line
--- comes from.
---
--- `kind` follows from the pair: no pair is a key, the same character twice
--- is a quote, two different ones a bracket. Reading a field that is not
--- set falls through to `LAZY`, which computes it, or gives nil for an
--- unknown field.
---@param pair string two characters, e.g. "()", or "" for a key such as <CR>
---@param filetype string at the cursor
---@param line string
---@param col integer 0-based byte column of the cursor
---@return twain.Context
local function new(pair, filetype, line, col)
  local open, close = pair:sub(1, 1), pair:sub(2, 2)
  local before, after = line:sub(1, col), line:sub(col + 1)
  local ctx = {
    open     = open,
    close    = close,
    kind     = pair == "" and "key" or open == close and "quote" or "bracket",
    before   = before,
    after    = after,
    prev     = before:sub(-1),
    next     = after:sub(1, 1),
    word     = before:match("[%w_]+$") or "",
    filetype = filetype,
  }
  return setmetatable(ctx, {
    __index = function(t, key)
      local compute = LAZY[key]
      return compute and compute(t)
    end,
  })
end

--- Context at the cursor in the current window and buffer.
---@param pair string two characters, e.g. "()", or "" for a key such as <CR>
---@param filetype string at the cursor
---@return twain.Context
function M.new(pair, filetype)
  local col = vim.api.nvim_win_get_cursor(0)[2]
  return new(pair, filetype, vim.api.nvim_get_current_line(), col)
end

return M
