--- Everything twain asks treesitter, in one place:
---   * the buffer's parser, with a short memory of buffers that have none;
---   * keeping its tree fresh around the cursor while typing;
---
--- Treesitter is optional. Without a parser every function here gives nil,
--- and the rules fall back on reading text.
local M = {}

--- How long "this buffer has no parser" is trusted: looking a parser up on
--- every key press costs more than the rest of the rules, but a parser may be
--- installed while the buffer is open.
local NO_PARSER_TTL_MS = 5000

---@type table<integer, { filetype: string, until_ms: number }> per buffer
local without_parser = {}

--- The buffer's parser, or nil without one.
---
--- A missing parser is remembered for `NO_PARSER_TTL_MS` per buffer and
--- filetype: `get_parser` on a buffer without one searches the runtime path
--- every time, which would be the slowest part of a key press. Changing the
--- filetype, or waiting out the delay, asks again.
---@param bufnr integer
---@return vim.treesitter.LanguageTree?
function M.parser(bufnr)
  local filetype, now = vim.bo[bufnr].filetype, vim.uv.now()
  local known = without_parser[bufnr]
  if known and known.filetype == filetype and now < known.until_ms then
    return nil
  end
  local ok, parser = pcall(vim.treesitter.get_parser, bufnr, nil, { error = false })
  if ok and parser then
    without_parser[bufnr] = nil
    return parser
  end
  without_parser[bufnr] = {
    filetype = filetype,
    until_ms = now + NO_PARSER_TTL_MS,
  }
  return nil
end

--- Where the tree was last brought up to date: buffer, change tick and
--- cursor. One entry is enough, since typing happens at one cursor at a time.
---@type { bufnr: integer, tick: integer, row: integer, col: integer }?
local parsed_at

--- Brings the tree, and the injected trees, up to date around the cursor
--- line.
---
--- While typing the tree is stale: highlighting parses on redraw, if at all,
--- and a key press comes before the redraw. Parsing only the cursor line's
--- range is incremental and cheap, and it is skipped when neither the text
--- (change tick) nor the cursor moved since the last time. Errors are
--- swallowed: a broken tree is still a tree, and typing must never fail.
---@param parser vim.treesitter.LanguageTree
---@param bufnr integer
---@param row integer 1-based
---@param col integer 0-based
local function refresh(parser, bufnr, row, col)
  local tick = vim.api.nvim_buf_get_changedtick(bufnr)
  local last = parsed_at
  if last and last.bufnr == bufnr and last.tick == tick and last.row == row and last.col == col then
    return
  end
  pcall(parser.parse, parser, { row - 1, row })
  parsed_at = { bufnr = bufnr, tick = tick, row = row, col = col }
end

--- The current buffer's parser, up to date at the cursor, or nil without
--- one. Use this rather than `M.parser` before asking about nodes at the
--- cursor.
---@return vim.treesitter.LanguageTree?
function M.fresh_parser()
  local bufnr = vim.api.nvim_get_current_buf()
  local parser = M.parser(bufnr)
  if parser then
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    refresh(parser, bufnr, row, col)
  end
  return parser
end

return M
