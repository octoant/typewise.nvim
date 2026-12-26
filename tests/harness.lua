--- Runs one spec file in a fresh Neovim: `nvim --headless --clean -u NONE -l tests/harness.lua <spec>`.
--- A spec calls these globals:
---
---   case(name, { before = ..., keys = ..., after = ..., filetype?, parser? })
---       Opens a buffer with the text `before`, `‸` marking the cursor,
---       types `keys` in Insert mode (keycode notation: "<CR>", "<BS>") and
---       expects the text `after`, `‸` where the cursor ended. A text that
---       spans lines is written as a block, indented like the code around
---       it: the indentation its lines share is taken off.
---           before = [[
---             if x then‸
---           ]],
---       `parser`: skipped when that treesitter parser is not installed.
---   filetype(ft)          default filetype of the cases that follow ("lua")
---   setup(opts?)          twain.setup();
---   check(name, ok, got?) a test of its own: passes when `ok` is true
---   skip(name, reason)    counts a test as skipped
---   has_parser(lang)      whether a treesitter parser is installed
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
vim.cmd("runtime plugin/twain.lua")
vim.cmd("filetype plugin indent on")
vim.o.expandtab  = true
vim.o.shiftwidth = 2
vim.o.autoindent = true
vim.o.showmode   = false
-- Without an InsertCharPre autocmd Neovim inserts plain characters waiting in
-- typeahead as one batch after a mapped key that follows them: feedkeys() is
-- not how a person types. Completion plugins define one anyway.
vim.api.nvim_create_autocmd("InsertCharPre", { callback = function() end })

local CURSOR = "‸"

local counts = { passed = 0, failed = 0, skipped = 0 }

local default_filetype = "lua"

local function report(status, name, detail)
  io.stdout:write(("%s %s%s\n"):format(status, name, detail and ("  " .. detail) or ""))
end

function setup(opts)
  opts = opts or {}
  require("twain").setup(opts)
  require("twain.engine").reset()
end

function filetype(ft) default_filetype = ft end

function has_parser(lang)
  return (pcall(vim.treesitter.language.add, lang)) and vim.treesitter.language.add(lang) == true
end

function check(name, ok, got)
  if ok then
    counts.passed = counts.passed + 1
    report("ok  ", name)
  else
    counts.failed = counts.failed + 1
    report("FAIL", name, got ~= nil and vim.inspect(got) or nil)
  end
end

--- Opens a scratch buffer of `filetype` with `text`; the cursor goes to `‸`.
---@return boolean at_end whether the cursor is at the end of its line
local function open(filetype, text)
  vim.cmd("enew!")
  vim.bo.filetype = filetype
  local lines = vim.split(text, "\n", { plain = true })
  local row, col
  for i, line in ipairs(lines) do
    local at = line:find(CURSOR, 1, true)
    if at then
      row, col = i, at - 1
      lines[i] = line:sub(1, at - 1) .. line:sub(at + #CURSOR)
    end
  end
  assert(row, "no cursor ‸ in " .. vim.inspect(text))
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, { row, col })
  return col == #lines[row]
end

---@type integer[]? the cursor where typing ended, while still in Insert mode
local typed_to

--- Called from the typed keys, before <Esc> moves the cursor.
function _G._harness_mark() typed_to = vim.api.nvim_win_get_cursor(0) end

--- The buffer text after typing `keys` at `‸`, with `‸` where the cursor ended.
local function typed(filetype, before, keys)
  local start = open(filetype, before) and "A" or "i"
  typed_to = nil
  vim.api.nvim_feedkeys(vim.keycode(start .. keys .. "<Cmd>lua _harness_mark()<CR><Esc>"), "mtx", false)
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  if typed_to then
    local row, col = typed_to[1], typed_to[2]
    lines[row] = lines[row]:sub(1, col) .. CURSOR .. lines[row]:sub(col + 1)
  end
  return table.concat(lines, "\n")
end

--- A text written as a block, `[[` and `]]` on lines of their own, as the
--- buffer text it stands for. Lua already drops the line break after `[[`;
--- this drops the last line, the one `]]` is on, and takes the indentation
--- the lines share off every line, so the block can be indented with the
--- code around it:
---
---   after = [[
---     if x then
---       y()‸
---     end
---   ]],                         -> "if x then\n  y()‸\nend"
---
--- Blank lines do not count and come out empty. A text on one line is
--- returned as is.
---@param text string
---@return string
local function unblock(text)
  if not text:match("\n[ \t]*$") then
    return text
  end
  local lines = vim.split(text, "\n", { plain = true })
  lines[#lines] = nil
  local margin
  for _, line in ipairs(lines) do
    local indent = line:match("^[ \t]*")
    if indent ~= line and (not margin or #indent < #margin) then
      margin = indent
    end
  end
  for i, line in ipairs(lines) do
    lines[i] = line:match("^[ \t]*$") and "" or line:sub(#(margin or "") + 1)
  end
  return table.concat(lines, "\n")
end

function skip(name, reason)
  counts.skipped = counts.skipped + 1
  report("skip", name, reason)
end

function case(name, spec)
  local ft = spec.filetype or default_filetype
  local label = ft .. ": " .. name
  if spec.parser and not has_parser(spec.parser) then
    return skip(label, "no " .. spec.parser .. " parser")
  end
  local after = unblock(spec.after)
  local got = typed(ft, unblock(spec.before), spec.keys)
  check(label, got == after, got)
end

setup()

local spec = assert(_G.arg[1], "usage: harness.lua <spec>")
local ok, err = xpcall(dofile, debug.traceback, spec)
if not ok then
  counts.failed = counts.failed + 1
  report("FAIL", spec, err)
end
io.stdout:write(("RESULT %d %d %d\n"):format(counts.passed, counts.failed, counts.skipped))
vim.cmd(counts.failed > 0 and "cquit 1" or "qall!")
