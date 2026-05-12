local M = {}

local state = {
  tab = nil,
  wins = { sidebar = nil, request = nil, response = nil },
  bufs = { sidebar = nil, request = nil, response = nil },
  data = nil,
  root = nil,
  selected = { collection_idx = nil, request_idx = nil },
  active_tab = { request = "headers", response = "body" },
  current_request = {
    method = "GET",
    url = "",
    headers = {},
    body = "",
    body_type = "none",
    auth = { type = "none" },
  },
  pending_response = nil,
  collapsed = {},
}

function M.get_state()
  return state
end

function M.is_open()
  if not state.tab then return false end
  for _, tabnr in ipairs(vim.api.nvim_list_tabpages()) do
    if tabnr == state.tab then return true end
  end
  state.tab = nil
  return false
end

local function create_buf(name, ft)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].swapfile = false
  vim.bo[buf].buflisted = false
  vim.bo[buf].filetype = ft or "courier"
  vim.api.nvim_buf_set_name(buf, name)
  return buf
end

function M.set_buf_lines(buf, lines)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
end

function M.open(config)
  if M.is_open() then
    vim.api.nvim_set_current_tabpage(state.tab)
    return
  end

  local root = require("courier.utils.root").find()
  local collection = require("courier.core.collection")
  local data = collection.load(root)

  state.root = root
  state.data = data
  state.selected = { collection_idx = nil, request_idx = nil }
  state.pending_response = nil
  state.collapsed = {}
  state.active_tab = { request = "headers", response = "body" }
  state.current_request = {
    method = "GET",
    url = "",
    headers = {},
    body = "",
    body_type = "none",
    auth = { type = "none" },
  }

  state.bufs.sidebar = create_buf("courier://collections", "courier-sidebar")
  state.bufs.request = create_buf("courier://request", "courier-request")
  state.bufs.response = create_buf("courier://response", "courier-response")

  vim.cmd("tabnew")
  state.tab = vim.api.nvim_get_current_tabpage()

  -- Left: sidebar
  local sidebar_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(sidebar_win, state.bufs.sidebar)
  state.wins.sidebar = sidebar_win

  -- Right split: request (top) + response (bottom)
  vim.cmd("vsplit")
  local request_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(request_win, state.bufs.request)
  state.wins.request = request_win

  vim.cmd("split")
  local response_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(response_win, state.bufs.response)
  state.wins.response = response_win

  -- Size the sidebar and splits
  vim.api.nvim_win_set_width(state.wins.sidebar, config.sidebar_width)
  local total_h = vim.o.lines - 4
  local req_h = math.floor(total_h * (config.request_height_ratio or 0.55))
  vim.api.nvim_win_set_height(state.wins.request, req_h)

  -- Window options
  for _, win in pairs(state.wins) do
    vim.wo[win].number = false
    vim.wo[win].relativenumber = false
    vim.wo[win].wrap = false
    vim.wo[win].signcolumn = "no"
    vim.wo[win].cursorline = true
  end

  -- Focus sidebar
  vim.api.nvim_set_current_win(state.wins.sidebar)

  -- Wire up keymaps
  require("courier.ui.sidebar").setup(state, config)
  require("courier.ui.request").setup(state, config)
  require("courier.ui.response").setup(state, config)

  -- Close courier if the tab is closed externally
  vim.api.nvim_create_autocmd("TabClosed", {
    callback = function(ev)
      if state.tab and tostring(ev.file) == tostring(vim.api.nvim_tabpage_get_number(state.tab)) then
        state.tab = nil
      end
    end,
    once = false,
  })

  M.render_all(config)
end

function M.close()
  if not M.is_open() then return end
  pcall(function()
    vim.api.nvim_set_current_tabpage(state.tab)
    vim.cmd("tabclose")
  end)
  state.tab = nil
  state.wins = { sidebar = nil, request = nil, response = nil }
end

function M.render_all(config)
  require("courier.ui.sidebar").render(state, config)
  require("courier.ui.request").render(state, config)
  require("courier.ui.response").render(state, config)
end

function M.render_sidebar(config)
  require("courier.ui.sidebar").render(state, config)
end

function M.render_request(config)
  require("courier.ui.request").render(state, config)
end

function M.render_response(config)
  require("courier.ui.response").render(state, config)
end

return M
