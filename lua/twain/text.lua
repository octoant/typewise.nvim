--- Reading code as plain text: counting brackets and quotes, with strings
--- and line comments taken out.
---
--- The rules use these where treesitter does not help: the bracket being
--- balanced is often the one that breaks the tree, and many buffers have no
--- parser at all. The functions are pure (text in, number or text out),
--- except `code_only`, which reads the buffer's 'commentstring'. They work
--- on bytes, which is fine for the ASCII brackets and quotes they count.
local M = {}

--- How many times `char` appears in `text` without a backslash before it.
--- `\\` escapes itself, so in `a\\"` the quote counts.
---@param text string
---@param char string
---@return integer
function M.count_unescaped(text, char)
  local count, escaped = 0, false
  for c in text:gmatch(".") do
    if escaped then
      escaped = false
    elseif c == "\\" then
      escaped = true
    elseif c == char then
      count = count + 1
    end
  end
  return count
end

--- Whether a character typed after `before` is escaped: `before` ends in an
--- odd number of backslashes. An even number (`\\`) escapes the backslash
--- itself.
---@param before string
---@return boolean
function M.escaped(before) return #before:match("\\*$") % 2 == 1 end

--- How many closing characters in `text` have no opening one before them in
--- `text`. Called with the text after the cursor: `a) b)` gives 2, `(a) b)`
--- gives 1.
---@param text string
---@param open string
---@param close string
---@return integer
function M.unmatched_closes(text, open, close)
  local depth, unmatched = 0, 0
  for c in text:gmatch(".") do
    if c == open then
      depth = depth + 1
    elseif c == close then
      if depth == 0 then
        unmatched = unmatched + 1
      else
        depth = depth - 1
      end
    end
  end
  return unmatched
end

--- How many opening characters in `text` are still waiting for a closing
--- one after them in `text`. Called with the text before the cursor: `f(a(`
--- gives 2, `f(a)(` gives 1. Implemented as `unmatched_closes` on the
--- reversed text with the roles swapped.
---@param text string
---@param open string
---@param close string
---@return integer
function M.unmatched_opens(text, open, close)
  return M.unmatched_closes(text:reverse(), close, open)
end

--- The line comment marker of the buffer (`--`, `//`, `#`), read from
--- 'commentstring' (`-- %s` gives `--`). Nil when 'commentstring' is empty.
--- A block comment string (`/* %s */`) does not match and gives nil too.
---@return string? prefix
local function line_comment_prefix()
  local prefix = vim.bo.commentstring:match("^(.-)%s*%%s%s*$")
  return prefix ~= "" and prefix or nil
end

--- The text with strings blanked out and line comments removed, line by
--- line: what `balance_block` counts brackets in. A comment marker inside a
--- string is safe, since strings are blanked first.
---@param text string
---@return string
function M.code_only(text)
  local prefix = line_comment_prefix()
  local pattern = prefix and "^(.-)" .. vim.pesc(prefix) .. ".*$"
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do
    line = M.without_strings(line)
    lines[#lines + 1] = pattern and line:match(pattern) or line
  end
  return table.concat(lines, "\n")
end

--- The text with the body of every complete string literal replaced by
--- spaces, so that brackets inside strings (`f(")")`) are not counted. The
--- quotes stay and the length does not change, so columns still line up.
--- Handles `"`, `'` and backticks, empty strings, and escaped quotes inside a
--- body. A quote left open is kept as is, and the search goes on after it.
---@param text string
---@return string
function M.without_strings(text)
  local parts, from = {}, 1
  local start = text:find("[\"'`]")
  while start do
    local quote = text:sub(start, start)
    -- The closing quote: the next one of the same kind that is not escaped
    local stop = start + 1
    while stop <= #text and text:sub(stop, stop) ~= quote do
      stop = stop + (text:sub(stop, stop) == "\\" and 2 or 1)
    end
    if stop <= #text then
      parts[#parts + 1] = text:sub(from, start) .. (" "):rep(stop - start - 1) .. quote
      from = stop + 1
      start = text:find("[\"'`]", from)
    else
      start = text:find("[\"'`]", start + 1)
    end
  end
  return table.concat(parts) .. text:sub(from)
end

return M
