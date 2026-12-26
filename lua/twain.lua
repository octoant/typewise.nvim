--- This is the public entry point. It holds the functions a user calls from
--- their config (`setup`, `is_enabled`, `enable`, `disable`, `toggle`)
--- and nothing else: the work is done by the modules it delegates to.
---
--- ```lua
--- require("twain").setup({
---   disable = { "balance" },
--- })
--- ```
---
--- Loading is lazy on purpose. `setup()` only validates and stores the
--- options; the keys are mapped on the first `InsertEnter` or `CmdlineEnter`,
--- so a session that never types pays nothing beyond reading this file.
local M = {}

--- Augroup of the one-shot autocmd that maps the keys. Recreated with
--- `clear = true` on every `setup()`, so calling `setup()` twice never maps
--- the keys twice.
local AUGROUP = "twain.load"

--- Stores the options and arranges for the keys to be mapped on first use.
---
--- Safe to call more than once: each call replaces the options as a whole
--- (they are not merged with the previous call's) and forgets every cached
--- decision.
---@param opts? twain.Config|{} see `twain.config` for every option
function M.setup(opts)
  require("twain.config").setup(opts)
  require("twain.engine").reset()

  vim.api.nvim_create_autocmd({ "InsertEnter", "CmdlineEnter" }, {
    group = vim.api.nvim_create_augroup(AUGROUP, { clear = true }),
    callback = function()
      -- Not `once = true`: it holds per event, so the first `:` after the
      -- first InsertEnter would map the keys again, over the user's own.
      -- Clearing the group removes the autocmd for both events.
      vim.api.nvim_create_augroup(AUGROUP, { clear = true })
      require("twain.insert").setup()
    end,
  })
end

--- Whether twain works in the current buffer: the buffer's switch when
--- it is set, else the global one. Fits a statusline:
---
--- ```lua
--- require("twain").is_enabled() and "()" or ""
--- ```
---@return boolean
function M.is_enabled() return require("twain.switch").is_on() end

--- Turns twain on, everywhere or in the current buffer.
---@param buffer? boolean true: the current buffer only
function M.enable(buffer) require("twain.switch").set(true, buffer) end

--- Turns twain off, everywhere or in the current buffer. Every key then types
--- itself, as if twain were not installed.
---@param buffer? boolean true: the current buffer only
function M.disable(buffer) require("twain.switch").set(false, buffer) end

--- Toggles twain, everywhere or in the current buffer. In the buffer it
--- flips what is in effect there: with twain off everywhere, the first
--- `toggle(true)` turns the buffer on.
---@param buffer? boolean true: the current buffer only
function M.toggle(buffer) require("twain.switch").toggle(buffer) end

return M
