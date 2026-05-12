local M = {}

local methods = { "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS" }

local function nmap(buf, key, fn, desc)
  vim.keymap.set("n", key, fn, { buffer = buf, noremap = true, silent = true, desc = desc })
end

function M.render(state, config)
  local ui = require("courier.ui")
  local req = state.current_request
  local lines = {}

  -- Method + URL bar
  local method = req.method or "GET"
  local url = req.url ~= "" and req.url or "<no URL — press u to set>"
  table.insert(lines, "  " .. method .. "   " .. url)
  table.insert(lines, "  " .. string.rep("─", 60))

  -- Tab bar
  local request_tabs = { { id = "headers", label = "HEADERS" }, { id = "body", label = "BODY" }, { id = "auth", label = "AUTH" } }
  local tab_line = " "
  for _, t in ipairs(request_tabs) do
    if state.active_tab.request == t.id then
      tab_line = tab_line .. " [" .. t.label .. "] "
    else
      tab_line = tab_line .. "  " .. t.label .. "  "
    end
  end
  table.insert(lines, tab_line)
  table.insert(lines, "  " .. string.rep("─", 60))

  -- Tab content
  if state.active_tab.request == "headers" then
    local header_pairs = {}
    for k, v in pairs(req.headers or {}) do
      table.insert(header_pairs, { k, v })
    end
    table.sort(header_pairs, function(a, b) return a[1] < b[1] end)

    if #header_pairs == 0 then
      table.insert(lines, "  (no headers)")
    else
      for _, pair in ipairs(header_pairs) do
        table.insert(lines, "  " .. pair[1] .. ": " .. pair[2])
      end
    end
    table.insert(lines, "")
    table.insert(lines, "  [+h] Add header   [-h] Remove header")

  elseif state.active_tab.request == "body" then
    local body_type = req.body_type or "none"
    table.insert(lines, "  Type: " .. body_type .. "   [bt] Change type")
    table.insert(lines, "  " .. string.rep("─", 60))
    local body = req.body or ""
    if body == "" then
      table.insert(lines, "  (empty body)")
    else
      for _, bl in ipairs(vim.split(body, "\n")) do
        table.insert(lines, "  " .. bl)
      end
    end
    table.insert(lines, "")
    table.insert(lines, "  [eb] Edit body in floating window")

  elseif state.active_tab.request == "auth" then
    local auth = req.auth or { type = "none" }
    table.insert(lines, "  Type: " .. (auth.type or "none") .. "   [at] Change type")
    table.insert(lines, "  " .. string.rep("─", 60))
    if auth.type == "bearer" then
      table.insert(lines, "  Token: " .. (auth.token or "(not set)"))
      table.insert(lines, "")
      table.insert(lines, "  [et] Edit token")
    elseif auth.type == "basic" then
      table.insert(lines, "  Username: " .. (auth.username or "(not set)"))
      table.insert(lines, "  Password: " .. (auth.password and "***" or "(not set)"))
      table.insert(lines, "")
      table.insert(lines, "  [eu] Edit credentials")
    elseif auth.type == "apikey" then
      table.insert(lines, "  Header: " .. (auth.header or "X-API-Key"))
      table.insert(lines, "  Value:  " .. (auth.value or "(not set)"))
      table.insert(lines, "")
      table.insert(lines, "  [ek] Edit API key")
    else
      table.insert(lines, "  (no authentication)")
    end
  end

  table.insert(lines, "")
  table.insert(lines, "  " .. string.rep("─", 60))
  table.insert(lines, "  [<CR>/<C-r>] Send   [m] Method   [u] URL   [s] Save")
  table.insert(lines, "  [H] Headers  [B] Body  [A] Auth")

  ui.set_buf_lines(state.bufs.request, lines)
end

function M.setup(state, config)
  local buf = state.bufs.request
  local ui = require("courier.ui")
  local collection = require("courier.core.collection")
  local http = require("courier.core.http")
  local env_mod = require("courier.core.env")
  local history = require("courier.core.history")

  nmap(buf, "m", function()
    vim.ui.select(methods, { prompt = "Select method:" }, function(choice)
      if choice then
        state.current_request.method = choice
        M.render(state, config)
      end
    end)
  end, "Change method")

  nmap(buf, "u", function()
    vim.ui.input({ prompt = "URL: ", default = state.current_request.url }, function(url)
      if url ~= nil then
        state.current_request.url = url
        M.render(state, config)
      end
    end)
  end, "Edit URL")

  local function send()
    if not state.current_request.url or state.current_request.url == "" then
      vim.notify("courier: no URL set — press [u] to set one", vim.log.levels.WARN)
      return
    end
    local env_vars = env_mod.get_active(state.data)
    vim.notify("courier: sending " .. state.current_request.method .. " " .. state.current_request.url, vim.log.levels.INFO)
    http.send(state.current_request, env_vars, config, function(response, err)
      if err then
        vim.notify("courier: " .. err, vim.log.levels.ERROR)
        return
      end
      state.pending_response = response
      state.active_tab.response = "body"

      local ci = state.selected.collection_idx
      local ri = state.selected.request_idx
      if ci and ri then
        local saved_req = collection.find_request(state.data, ci, ri)
        if saved_req then
          history.add(saved_req, response, config.history_limit)
          collection.save(state.root, state.data)
        end
      end
      ui.render_all(config)
    end)
  end

  nmap(buf, "<CR>", send, "Send request")
  nmap(buf, "<C-r>", send, "Send request")

  nmap(buf, "H", function()
    state.active_tab.request = "headers"
    M.render(state, config)
  end, "Headers tab")

  nmap(buf, "B", function()
    state.active_tab.request = "body"
    M.render(state, config)
  end, "Body tab")

  nmap(buf, "A", function()
    state.active_tab.request = "auth"
    M.render(state, config)
  end, "Auth tab")

  nmap(buf, "s", function()
    local ci = state.selected.collection_idx
    local ri = state.selected.request_idx
    if not ci or not ri then
      vim.notify("courier: select a request in the sidebar first", vim.log.levels.WARN)
      return
    end
    local req = collection.find_request(state.data, ci, ri)
    if req then
      req.method = state.current_request.method
      req.url = state.current_request.url
      req.headers = vim.deepcopy(state.current_request.headers)
      req.body = state.current_request.body ~= "" and state.current_request.body or nil
      req.body_type = state.current_request.body_type
      req.auth = vim.deepcopy(state.current_request.auth)
      collection.save(state.root, state.data)
      vim.notify("courier: request saved", vim.log.levels.INFO)
    end
  end, "Save request")

  nmap(buf, "+h", function()
    vim.ui.input({ prompt = "Header name: " }, function(name)
      if not name or name == "" then return end
      vim.ui.input({ prompt = name .. ": " }, function(val)
        if val == nil then return end
        state.current_request.headers = state.current_request.headers or {}
        state.current_request.headers[name] = val
        state.active_tab.request = "headers"
        M.render(state, config)
      end)
    end)
  end, "Add header")

  nmap(buf, "-h", function()
    local keys = vim.tbl_keys(state.current_request.headers or {})
    if #keys == 0 then
      vim.notify("courier: no headers to remove", vim.log.levels.WARN)
      return
    end
    table.sort(keys)
    vim.ui.select(keys, { prompt = "Remove header:" }, function(key)
      if key then
        state.current_request.headers[key] = nil
        M.render(state, config)
      end
    end)
  end, "Remove header")

  nmap(buf, "bt", function()
    vim.ui.select({ "none", "json", "form", "text", "xml" }, { prompt = "Body type:" }, function(choice)
      if choice then
        state.current_request.body_type = choice
        state.active_tab.request = "body"
        M.render(state, config)
      end
    end)
  end, "Change body type")

  nmap(buf, "eb", function()
    local width = math.floor(vim.o.columns * 0.7)
    local height = math.floor(vim.o.lines * 0.6)
    local row = math.floor((vim.o.lines - height) / 2)
    local col = math.floor((vim.o.columns - width) / 2)

    local edit_buf = vim.api.nvim_create_buf(false, true)
    local ft = state.current_request.body_type == "json" and "json" or "text"
    vim.bo[edit_buf].filetype = ft

    local body = state.current_request.body or ""
    if body ~= "" then
      vim.api.nvim_buf_set_lines(edit_buf, 0, -1, false, vim.split(body, "\n"))
    end

    local win = vim.api.nvim_open_win(edit_buf, true, {
      relative = "editor",
      width = width,
      height = height,
      row = row,
      col = col,
      style = "minimal",
      border = "rounded",
      title = " Request Body — [q] save & close ",
      title_pos = "center",
    })

    vim.keymap.set("n", "q", function()
      local body_lines = vim.api.nvim_buf_get_lines(edit_buf, 0, -1, false)
      state.current_request.body = table.concat(body_lines, "\n")
      state.active_tab.request = "body"
      vim.api.nvim_win_close(win, true)
      M.render(state, config)
    end, { buffer = edit_buf, noremap = true, silent = true })

    vim.cmd("startinsert")
  end, "Edit body")

  nmap(buf, "at", function()
    vim.ui.select({ "none", "bearer", "basic", "apikey" }, { prompt = "Auth type:" }, function(choice)
      if choice then
        state.current_request.auth = { type = choice }
        state.active_tab.request = "auth"
        M.render(state, config)
      end
    end)
  end, "Change auth type")

  nmap(buf, "et", function()
    if state.current_request.auth.type ~= "bearer" then return end
    vim.ui.input({ prompt = "Bearer token: ", default = state.current_request.auth.token or "" }, function(val)
      if val ~= nil then
        state.current_request.auth.token = val
        M.render(state, config)
      end
    end)
  end, "Edit bearer token")

  nmap(buf, "eu", function()
    if state.current_request.auth.type ~= "basic" then return end
    vim.ui.input({ prompt = "Username: ", default = state.current_request.auth.username or "" }, function(user)
      if user == nil then return end
      vim.ui.input({ prompt = "Password: " }, function(pass)
        if pass == nil then return end
        state.current_request.auth.username = user
        state.current_request.auth.password = pass
        M.render(state, config)
      end)
    end)
  end, "Edit basic auth")

  nmap(buf, "ek", function()
    if state.current_request.auth.type ~= "apikey" then return end
    vim.ui.input({ prompt = "Header name: ", default = state.current_request.auth.header or "X-API-Key" }, function(hdr)
      if hdr == nil then return end
      vim.ui.input({ prompt = "Value: ", default = state.current_request.auth.value or "" }, function(val)
        if val == nil then return end
        state.current_request.auth.header = hdr
        state.current_request.auth.value = val
        M.render(state, config)
      end)
    end)
  end, "Edit API key")

  nmap(buf, "q", function() ui.close() end, "Close courier")
  nmap(buf, "<Esc>", function() ui.close() end, "Close courier")
end

return M
