local M = {}

M.defaults = {
  sidebar_width = 30,
  request_height_ratio = 0.55,
  history_limit = 20,
  curl_timeout = 30,
}

function M.setup(opts)
  return vim.tbl_deep_extend("force", M.defaults, opts or {})
end

return M
