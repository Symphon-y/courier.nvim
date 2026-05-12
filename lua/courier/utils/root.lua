local M = {}

function M.find()
  local path = vim.fn.getcwd()
  local check = path
  while true do
    if vim.fn.isdirectory(check .. "/.git") == 1 then
      return check
    end
    local parent = vim.fn.fnamemodify(check, ":h")
    if parent == check then
      break
    end
    check = parent
  end
  return path
end

return M
