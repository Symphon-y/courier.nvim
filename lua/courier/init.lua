local M = {}

local _config = nil

local function get_config()
  if not _config then
    _config = require("courier.config").setup({})
  end
  return _config
end

function M.setup(opts)
  _config = require("courier.config").setup(opts)
end

function M.open()
  require("courier.ui").open(get_config())
end

function M.close()
  require("courier.ui").close()
end

return M
