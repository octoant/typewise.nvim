--- Closing characters inserted by the auto-pairs, and only those.
---
--- Each one is tracked with an extmark in the gap right before it, with right
--- gravity: text typed inside the pair pushes the mark along, so the mark
--- always sits where the closing character is, across edits and line breaks.
--- Only tracked characters are stepped over or jumped to, so a closing
--- character the user typed (or that was there before) is never swallowed:
--- typing `)` in front of an existing `)` types a second one, as the user
--- asked.
---
--- Tracking lasts until the user leaves Insert mode. After that, the user
--- has seen the text and a later `)` is meant as typed.

local M = {}

--- Extmark namespace of the tracked closers; nothing is drawn with it.
local NAMESPACE = vim.api.nvim_create_namespace("twain.closers")
--- Augroup of the InsertLeave autocmd that forgets them.
local AUGROUP = "twain.closers"

--- The cursor of the current window, as extmark positions want it.
---@return integer row 0-based
---@return integer col 0-based
local function cursor()
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  return row - 1, col
end

--- Tracks the closing character right after the cursor. Runs through `<Cmd>`
--- after the pair was inserted: an expression mapping may not touch the
--- buffer, and the closer only exists once its keys are typed.
function M.track()
  local row, col = cursor()
  vim.api.nvim_buf_set_extmark(0, NAMESPACE, row, col, { right_gravity = true })
end

--- Keys that track the closing character after the cursor, to append after
--- the keys inserting a pair.
---@return string
function M.track_keys()
  return require("twain.keycodes").lua("require('twain.closers').track()")
end

--- The mark of the tracked `close` at (row, col), if there is one: the
--- character there must be `close` and a mark must sit right before it. A
--- mark whose character was deleted or replaced does not count.
---@param row integer 0-based
---@param col integer 0-based
---@param close string
---@return integer? mark
function M.at(row, col, close)
  local line = vim.api.nvim_buf_get_lines(0, row, row + 1, false)[1] or ""
  if line:sub(col + 1, col + 1) ~= close then
    return nil
  end
  local marks = vim.api.nvim_buf_get_extmarks(0, NAMESPACE, { row, col }, { row, col }, { limit = 1 })
  return marks[1] and marks[1][1]
end

--- The mark of the tracked `close` right after the cursor, if there is one.
---@param close string
---@return integer? mark
function M.after_cursor(close)
  local row, col = cursor()
  return M.at(row, col, close)
end

--- Stops tracking a closing character: it was stepped over, so it now
--- counts as typed.
---@param mark integer
function M.forget(mark) vim.api.nvim_buf_del_extmark(0, NAMESPACE, mark) end

--- Forgets every tracked character of a buffer when Insert mode ends.
function M.setup()
  vim.api.nvim_create_autocmd("InsertLeave", {
    group = vim.api.nvim_create_augroup(AUGROUP, { clear = true }),
    callback = function(event)
      vim.api.nvim_buf_clear_namespace(event.buf, NAMESPACE, 0, -1)
    end,
  })
end

return M
