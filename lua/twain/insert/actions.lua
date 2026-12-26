--- What each key typed in Insert mode does. Every decision is made by
--- `twain.engine` and the languages; this module turns it into keys.
---
--- Each action is the right-hand side of an expression mapping: it gets no
--- arguments from Neovim, returns the keys to type, and must not change the
--- buffer itself (`textlock`). Moves that need to, like the "fly" jump,
--- return a `<Cmd>` that runs once the keys are typed. Where twain is
--- off (`engine.at_cursor` gives nil) every action returns its own key.
---
--- What each key does:
---   * opening character: pair it (or expand a block) when the rules allow;
---   * closing bracket: step over it when it is one the auto-pairs inserted
---     (see `twain.closers`), also from the line above it
---     ("fly" rule: `{` <CR> ... `}` jumps past the `}` already there);
---   * quote: step over the same quote right after the cursor;
---   * <Space> between brackets pads both sides: `( ‸ )`;
---   * <BS> between a pair, or between the padding, deletes both halves;
---   * <CR> between brackets puts the closing one on its own line;
--- Which keys are mapped, and where, is `twain.insert`'s business.
local closers = require("twain.closers")
local config = require("twain.config")
local delimiters = require("twain.delimiters")
local engine = require("twain.engine")
local keycodes = require("twain.keycodes")
local text = require("twain.text")

local M = {}

--- Whether the cursor sits between the two halves of a pair that <BS> deletes
--- at once: a bracket or quote pair (`(‸)`, `"‸"`). Any such pair counts, not
--- only those twain inserted, as in most editors.
---@param ctx twain.Context
---@return boolean
local function deletes_as_whole(ctx) return delimiters.is_pair(ctx.prev .. ctx.next) end

--- Whether the cursor sits inside the padding of a bracket pair: `( ‸ )`,
--- where <BS> removes both spaces.
---@param ctx twain.Context
---@return boolean
local function in_padding(ctx)
  local outer = ctx.before:sub(-2, -2) .. ctx.after:sub(2, 2)
  return ctx.prev == " " and ctx.next == " " and delimiters.is_bracket_pair(outer)
end

--- An opening character (or a quote) is typed. In order:
---   1. a quote right before the same quote steps over it (`"ab‸"` + `"`),
---      unless it is escaped;
---   2. the rules decide whether the closing partner goes in.
--- A bracket's inserted closer is tracked (`twain.closers`) so that
--- typing it later steps over it.
---@param open string
---@param close string
---@return string keys
function M.open(open, close)
  local ctx = engine.at_cursor(open .. close)
  if not ctx then
    return open
  end
  if open == close and ctx.next == close then
    -- A quote right before the same quote steps over it, unless it is
    -- escaped: an odd number of backslashes before it (`"\‸"`), not an even
    -- one (`"a\\‸"`), where the backslash escapes itself
    if text.escaped(ctx.before) then
      return open
    end
    return keycodes.right()  -- a quote right before the same quote steps over it
  end
  if not engine.decide(ctx) then
    return open
  end
  local pair_keys = open .. close .. keycodes.left()
  -- Quotes step over any same quote; bracket only over the ones tracked here
  return open == close and pair_keys or pair_keys .. closers.track_keys()
end

--- A closing character is typed. It steps over a closer that twain
--- inserted and still tracks, looking in this order:
---   1. right after the cursor: `(a‸)` + `)` gives `(a)‸`;
---   2. after one space of padding (`( a ‸)` + `)`), with "space" on;
---   3. at the start of the next line, with "fly" on: `{` <CR> `x` + `}`
---      jumps past the `}` below instead of typing a second one.
--- A closer the user typed is never stepped over, so typing `)` before one
--- that is not tracked always types a new one.
---@param close string
---@return string keys
function M.close(close)
  local ctx = engine.at_cursor("")
  if not ctx then
    return close
  end
  local mark
  mark = closers.after_cursor(close)
  if mark then
    closers.forget(mark)
    return keycodes.right()
  end
  mark = config.is_on("space") and closers.after_cursor(close, 1)
  if mark and ctx.next == " " then
    closers.forget(mark)
    return keycodes.right(2)
  end
  local row, col
  row, col, mark = closers.on_next_line(close)
  if mark and config.is_on("fly") then
    closers.forget(mark)
    return keycodes.lua(("require('twain.closers').jump_past(%d, %d)"):format(row, col))
  end
  return close
end

--- <Space> between a bracket pair pads both sides: `(‸)` gives `( ‸ )`.
--- Elsewhere it is a plain space, after expanding an Insert-mode
--- abbreviation as a typed space would (the mapping would otherwise skip
--- abbreviations).
---@return string keys
function M.space()
  local ctx = config.is_on("space") and engine.at_cursor("")
  if not ctx or not delimiters.is_bracket_pair(ctx.prev .. ctx.next) then
    return keycodes.ABBREVIATION .. keycodes.SPACE
  end
  return keycodes.SPACE .. keycodes.SPACE .. keycodes.left()
end

--- <BS>. Both halves of a pair around the cursor go, or both spaces of
--- padding, or else one character as usual.
---@return string keys
function M.backspace()
  local ctx = engine.at_cursor("")
  if not ctx then
    return keycodes.BS
  end
  if deletes_as_whole(ctx) or (config.is_on("space") and in_padding(ctx)) then
    return keycodes.BS .. keycodes.DEL
  end
  return keycodes.BS
end

--- <CR>. Left to the completion menu when it is open. Otherwise between a
--- bracket pair the closer goes on its own line with an indented empty line
--- in between; else a plain <CR>, after expanding an Insert-mode abbreviation
--- as a typed <CR> would.
---@return string keys
function M.enter()
  -- With the completion menu open, <CR> belongs to the menu
  if vim.fn.pumvisible() ~= 0 then
    return keycodes.CR
  end
  local ctx = engine.at_cursor("")
  if ctx and delimiters.is_bracket_pair(ctx.prev .. ctx.next) then
    return keycodes.SPLIT
  end
  -- A mapped <CR> skips abbreviations, so expand them here as <Space> does
  return keycodes.ABBREVIATION .. keycodes.CR
end

return M
