--- Runs the specs, each in a fresh Neovim:
---   nvim --headless --clean -u NONE -l tests/run.lua [pattern]
--- `pattern` picks the spec files whose path contains it ("rust", "core/").
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local pattern = _G.arg[1]
local nvim = vim.v.progpath
local specs = vim.fn.globpath(root .. "/tests", "**/*_spec.lua", false, true)
table.sort(specs)

local totals = { passed = 0, failed = 0, skipped = 0 }
for _, spec in ipairs(specs) do
  local name = spec:sub(#root + 2)
  if not pattern or name:find(pattern, 1, true) then
    local result = vim
      .system({ nvim, "--headless", "--clean", "-u", "NONE", "-l", root .. "/tests/harness.lua", spec }, { text = true })
      :wait()
    local out = (result.stdout or "") .. (result.stderr or "")
    local passed, failed, skipped = out:match("RESULT (%d+) (%d+) (%d+)")
    passed, failed, skipped = tonumber(passed) or 0, tonumber(failed) or 1, tonumber(skipped) or 0
    totals.passed, totals.failed, totals.skipped =
      totals.passed + passed, totals.failed + failed, totals.skipped + skipped
    io.stdout:write(
      ("%-4s %-38s %3d passed%s%s\n"):format(
        failed > 0 and "FAIL" or "ok",
        name,
        passed,
        failed > 0 and (", " .. failed .. " failed") or "",
        skipped > 0 and (", " .. skipped .. " skipped") or ""
      )
    )
    if failed > 0 then
      for line in out:gmatch("[^\n]+") do
        if line:match("^FAIL") or not line:match("^%a+ ") then
          io.stdout:write("     " .. line .. "\n")
        end
      end
    end
  end
end
io.stdout:write(("\n%d passed, %d failed, %d skipped\n"):format(totals.passed, totals.failed, totals.skipped))
os.exit(totals.failed > 0 and 1 or 0)
