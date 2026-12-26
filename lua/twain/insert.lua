--- Maps the Insert-mode keys to what `twain.insert.actions` does with
--- them. Runs once, on the first `InsertEnter` or `CmdlineEnter` after
--- `setup()`.
---
--- What gets mapped, and where:
---   * brackets and quotes, globally, always;
---   * <BS>, <CR> and <Space>, globally, when `keys` asks for them and
---     nothing else maps them;
--- Every mapping is an expression mapping: the action returns the keys to
--- type, and decides on every press whether twain is on there, so turning
--- twain off never needs to unmap anything.
local actions = require("twain.insert.actions")
local closers = require("twain.closers")
local config = require("twain.config")
local delimiters = require("twain.delimiters")

local M = {}

--- Description of the mapping of an opening character.
---@param open string
---@param close string
---@return string
function M.pair_description(open, close) return "Auto-pair " .. open .. close end

--- An Insert-mode expression mapping. `replace_keycodes = false`: the
--- actions return keys already converted by `twain.keycodes`, which must
--- not be converted twice.
---@param lhs string
---@param rhs fun(): string
---@param desc string
---@param buffer? integer a buffer-local mapping in this buffer; nil: global
local function map(lhs, rhs, desc, buffer)
  vim.keymap.set("i", lhs, rhs, { buffer = buffer, expr = true, replace_keycodes = false, desc = desc })
end

--- Maps a key globally, only when nothing else (a completion plugin, the
--- user) maps it in Insert mode at that moment. A mapping made later by
--- someone else simply replaces twain's.
---@param lhs string
---@param rhs fun(): string
---@param desc string
local function map_if_free(lhs, rhs, desc)
  if vim.fn.maparg(lhs, "i") == "" then
    map(lhs, rhs, desc)
  end
end

--- Maps each opening character to `actions.open` and each closing one to
--- `actions.close`.
---@param brackets table<string, string> opening -> closing
---@param buffer? integer a buffer-local mapping in this buffer; nil: global
local function map_brackets(brackets, buffer)
  for open, close in pairs(brackets) do
    map(open, function() return actions.open(open, close) end, M.pair_description(open, close), buffer)
    map(close, function() return actions.close(close) end, "Step over " .. close, buffer)
  end
end

--- Maps the keys. `config.keys` says which optional keys to map. Also sets
--- up the tracking of inserted closers.
function M.setup()
  map_brackets(delimiters.BRACKETS)
  for quote in pairs(delimiters.QUOTES) do
    map(quote, function() return actions.open(quote, quote) end, M.pair_description(quote, quote))
  end
  if config.keys.bs then
    map_if_free("<BS>", actions.backspace, "Delete auto-pair")
  end
  if config.keys.cr then
    map_if_free("<CR>", actions.enter, "Split auto-pair")
  end
  if config.keys.space then
    map_if_free("<Space>", actions.space, "Pad auto-pair")
  end
  closers.setup()
end

return M
