local log = require("twain.log")

--- Which keys twain maps besides the opening and closing characters,
--- which it always maps. See `M.schema.keys`.
---@class (exact) twain.Keys
---@field cr boolean map <CR>: split a pair
---@field bs boolean map <BS>: delete a pair
---@field space boolean map <Space>: pad a pair on both sides

--- The options. Each field is described in `M.schema`.
---@class (exact) twain.Config
---@field disable string[]
---@field keys twain.Keys

--- The module: its functions, and every option readable as a field.
---@class twain.config : twain.Config
local M = {}

--- One option: what `setup()` checks and what it falls back to.
---@class (exact) twain.SchemaElement
---@field type type|type[]|fun(value: any): boolean, string what `check` checks holds the value against
---@field default any value when the option is not given
---@field deep_extend? boolean merge the given table over the default instead of replacing it
---@field fields? table<string, type|type[]|fun(value: any): boolean, string> the keys a table option may have; another key is a typo
---@field description string

--- Raises "<name>: expected <what>, got <value>" when `value` does not
--- match `expected`: a type name, a list of them, or a function that
--- returns whether the value is fine and what it should be.
---@param name string
---@param value any
---@param expected type|type[]|fun(value: any): boolean, string
local function check(name, value, expected)
  local ok, what
  if type(expected) == "function" then
    ok, what = expected(value)
  else
    local types = type(expected) == "table" and expected or { expected }
    ok, what = vim.list_contains(types, type(value)), table.concat(types, " or ")
  end
  if not ok then
    error(("twain: %s: expected %s, got %s"):format(name, what, vim.inspect(value)), 0)
  end
end

--- `{ "a", "b" }` -> `{ a = true, b = true }`
---@param list string[]
---@return table<string, true>
local function as_set(list)
  local set = {}
  for _, item in ipairs(list) do
    set[item] = true
  end
  return set
end

---@type table<string, twain.SchemaElement>
M.schema = {
  disable = {
    type = function(value)
      local is_string = function(name)
        return type(name) == "string"
      end
      return vim.islist(value) and vim.iter(value):all(is_string), "a list of names"
    end,
    default = {},
    description = [[
      Names to turn off: rules (`"generics"`), handlers (`"split_string"`)
      and behaviors (`"fly"`, `"space"`, `"fast_wrap"`, `"cmdline"`).
      `:checkhealth twain` lists every name.
    ]],
  },

  keys = {
    type = "table",
    deep_extend = true,
    default = { cr = true, bs = true, space = true },
    fields = {
      cr = "boolean",
      bs = "boolean",
      space = "boolean",
    },
    description = [[
      Keys to map besides the opening and closing characters:
        • `cr`: splits a pair, a string, closes a block, ...;
        • `bs`: deletes a pair, an empty block;
        • `space`: pads a pair on both sides.
      <CR>, <BS> and <Space> are left alone when another plugin already maps
      them in Insert mode: a completion plugin's <CR> wins.
    ]],
  },
}

--- The options in use, read through the module's `__index`. The same
--- table for the whole session: `setup()` fills it in place.
---@type twain.Config
local options = {}  ---@diagnostic disable-line: missing-fields

--- `config.disable` as a set: the engine asks it for every rule on every
--- key press.
---@type table<string, true>
local off = {}

--- Checks one option given by the user: its type, and the type of each
--- field the schema lists. An unknown field is a typo: it is reported and
--- otherwise ignored.
---@param name string
---@param value any
---@param elem twain.SchemaElement
local function validate(name, value, elem)
  check(name, value, elem.type)
  for field, field_value in pairs(elem.fields and value or {}) do
    if elem.fields[field] then
      check(name .. "." .. field, field_value, elem.fields[field])
    else
      log.warn("twain: ignoring unknown option '%s.%s'", name, field)
    end
  end
end

--- The value of one option in the config: the default when the user left
--- it out, the user's value merged over the default where the schema says so.
---@param element twain.SchemaElement
---@param value any
---@return any
local function resolve(element, value)
  if value == nil then
    value = vim.deepcopy(element.default)
  elseif element.deep_extend then
    value = vim.tbl_deep_extend("force", element.default, value)
  end
  return value
end

--- Builds the options from the user's over the defaults. Everything is
--- checked before anything is stored: a value of the wrong type is an error
--- that leaves the options as they were. An unknown option is reported and
--- ignored.
---@param opts? twain.Config|{}
function M.setup(opts)
  opts = opts or {}
  check("opts", opts, "table")
  for name, value in pairs(opts) do
    if M.schema[name] then
      validate(name, value, M.schema[name])
    else
      log.warn("twain: ignoring unknown option '%s'", name)
    end
  end

  for name, element in pairs(M.schema) do
    options[name] = resolve(element, opts[name])
  end
  off = as_set(options.disable)
end

--- Whether a rule, handler or behavior is on: true unless `disable` names
--- it. Cheap enough for every rule on every key press.
---@param name string
---@return boolean
function M.is_on(name) return not off[name] end

do M.setup() end

return setmetatable(M, {
  __index = options,
  __newindex = function(_, name)
    error(("twain.config: '%s' is read-only, change it through setup()"):format(name), 2)
  end,
})
