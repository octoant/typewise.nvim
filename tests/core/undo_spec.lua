-- Cursor moves use <C-g>U: undo and `.` take the whole insertion.
local function run(lines, keys)
  vim.cmd("enew!")
  vim.bo.filetype = "lua"
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  vim.api.nvim_feedkeys(vim.keycode(keys), "mtx", false)
  return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local got = run({ "" }, "if(x)<Esc>u")
check("undo removes the whole insertion", vim.deep_equal(got, { "" }), got)
got = run({ "", "" }, "if(x)<Esc>j0.")
check(". repeats it", vim.deep_equal(got, { "f(x)", "f(x)" }), got)
got = run({ "" }, 'i"""<Esc>u')
check("undo after a block typed at once", vim.deep_equal(got, { "" }), got)
