--- What each key typed in Insert mode does. Every decision is made by
--- `twain.engine` and the languages; this module turns it into keys.
---
--- Each action is the right-hand side of an expression mapping: it gets no
--- arguments from Neovim, returns the keys to type, and must not change the
--- buffer itself (`textlock`). Where twain is off (`engine.at_cursor`
--- gives nil) every action returns its own key.
---
--- What each key does:
---   * opening character: pair it (or expand a block) when the rules allow;
---   * closing bracket: step over it when it is one the auto-pairs inserted
---     (see `twain.closers`);
---   * quote: step over the same quote right after the cursor;
--- Which keys are mapped, and where, is `twain.insert`'s business.
local closers = require("twain.closers")
local keycodes = require("twain.keycodes")
local engine = require("twain.engine")
local text = require("twain.text")

local M = {}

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
--- inserted and still tracks, right after the cursor: `(a‸)` + `)` gives
--- `(a)‸`. A closer the user typed is never stepped over, so typing `)`
--- before one that is not tracked always types a new one.
---@param close string
---@return string keys
function M.close(close)
  local ctx = engine.at_cursor("")
  if not ctx then
    return close
  end
  local mark = closers.after_cursor(close)
  if mark then
    closers.forget(mark)
    return keycodes.right()
  end
  return close
end

return M
