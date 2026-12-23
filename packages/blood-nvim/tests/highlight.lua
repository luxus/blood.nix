-- Checks that the current buffer, a .blood file, is highlighted as Blood.
local function captures(row, col)
  local names = {}
  for _, c in ipairs(vim.treesitter.get_captures_at_pos(0, row, col)) do
    table.insert(names, c.capture)
  end
  return table.concat(names, " ")
end

local ok, err = pcall(function()
  assert(vim.bo.filetype == "blood", "filetype is " .. vim.bo.filetype)
  assert(vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()], "no Tree-sitter highlighting")
  assert(captures(0, 0) == "keyword", "fn: " .. captures(0, 0))
  assert(captures(1, 17) == "number", "42: " .. captures(1, 17))
end)
if not ok then
  io.stderr:write(tostring(err) .. "\n")
  vim.cmd.cquit()
end
vim.cmd.quit()
