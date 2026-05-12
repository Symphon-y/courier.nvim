local M = {}

local method_icons = {
  GET = "GET",
  POST = "POST",
  PUT = "PUT",
  PATCH = "PTCH",
  DELETE = "DEL",
  HEAD = "HEAD",
  OPTIONS = "OPT",
}

local function nmap(buf, key, fn, desc)
  vim.keymap.set("n", key, fn, { buffer = buf, noremap = true, silent = true, desc = desc })
end

-- Returns a table mapping line numbers to { type, ci, ri } entries
local function build_line_map(state)
  local lmap = {}
  -- Lines 1-4 are header (COURIER, divider, ENV, blank)
  local line = 5

  for ci, col in ipairs(state.data.collections or {}) do
    lmap[line] = { type = "collection", ci = ci }
    line = line + 1

    if not state.collapsed[ci] then
      for ri in ipairs(col.requests or {}) do
        lmap[line] = { type = "request", ci = ci, ri = ri }
        line = line + 1
      end
    end
  end

  return lmap
end

function M.render(state, config)
  local ui = require("courier.ui")
  local lines = {}
  local data = state.data

  table.insert(lines, " COURIER  ·  API Client")
  table.insert(lines, " " .. string.rep("─", config.sidebar_width - 2))

  local env_name = data.active_environment or "none"
  table.insert(lines, " ENV: " .. env_name .. "  [e]")
  table.insert(lines, "")

  for ci, col in ipairs(data.collections or {}) do
    local collapsed = state.collapsed[ci]
    local icon = collapsed and "▶" or "▼"
    table.insert(lines, " " .. icon .. " " .. col.name)

    if not collapsed then
      for ri, req in ipairs(col.requests or {}) do
        local selected = state.selected.collection_idx == ci and state.selected.request_idx == ri
        local prefix = selected and "  ● " or "    "
        local icon_str = method_icons[req.method] or "???"
        table.insert(lines, prefix .. icon_str .. "  " .. req.name)
      end
    end
  end

  if #(data.collections or {}) == 0 then
    table.insert(lines, "  (no collections)")
    table.insert(lines, "  Press [c] to create one")
  end

  table.insert(lines, "")
  table.insert(lines, " " .. string.rep("─", config.sidebar_width - 2))
  table.insert(lines, "  [a] New Request  [c] New Collection")
  table.insert(lines, "  [d] Delete  [r] Rename")
  table.insert(lines, "  [q] Close")

  ui.set_buf_lines(state.bufs.sidebar, lines)
end

function M.setup(state, config)
  local buf = state.bufs.sidebar
  local ui = require("courier.ui")
  local collection = require("courier.core.collection")

  nmap(buf, "j", function()
    local cur = vim.api.nvim_win_get_cursor(state.wins.sidebar)[1]
    local max = vim.api.nvim_buf_line_count(buf)
    vim.api.nvim_win_set_cursor(state.wins.sidebar, { math.min(cur + 1, max), 0 })
  end, "Move down")

  nmap(buf, "k", function()
    local cur = vim.api.nvim_win_get_cursor(state.wins.sidebar)[1]
    vim.api.nvim_win_set_cursor(state.wins.sidebar, { math.max(cur - 1, 1), 0 })
  end, "Move up")

  nmap(buf, "<CR>", function()
    local lnum = vim.api.nvim_win_get_cursor(state.wins.sidebar)[1]
    local lmap = build_line_map(state)
    local entry = lmap[lnum]
    if not entry then return end

    if entry.type == "collection" then
      state.collapsed[entry.ci] = not state.collapsed[entry.ci]
      M.render(state, config)
    elseif entry.type == "request" then
      state.selected.collection_idx = entry.ci
      state.selected.request_idx = entry.ri
      local req = collection.find_request(state.data, entry.ci, entry.ri)
      if req then
        state.current_request = {
          method = req.method or "GET",
          url = req.url or "",
          headers = vim.deepcopy(req.headers or {}),
          body = req.body or "",
          body_type = req.body_type or "none",
          auth = vim.deepcopy(req.auth or { type = "none" }),
        }
        state.pending_response = nil
        state.active_tab.request = "headers"
        state.active_tab.response = "body"
      end
      ui.render_all(config)
    end
  end, "Select item")

  nmap(buf, "<Space>", function()
    local lnum = vim.api.nvim_win_get_cursor(state.wins.sidebar)[1]
    local lmap = build_line_map(state)
    local entry = lmap[lnum]
    if entry and entry.type == "collection" then
      state.collapsed[entry.ci] = not state.collapsed[entry.ci]
      M.render(state, config)
    end
  end, "Toggle collapse")

  nmap(buf, "a", function()
    local ci = state.selected.collection_idx
    if not ci and #state.data.collections > 0 then
      ci = 1
    end
    if not ci then
      vim.notify("courier: create a collection first with [c]", vim.log.levels.WARN)
      return
    end
    vim.ui.input({ prompt = "Request name: " }, function(name)
      if not name or name == "" then return end
      local req = {
        id = collection.generate_id(),
        name = name,
        method = "GET",
        url = "",
        headers = {},
        body = nil,
        body_type = "none",
        auth = { type = "none" },
        history = {},
      }
      table.insert(state.data.collections[ci].requests, req)
      local ri = #state.data.collections[ci].requests
      state.selected.collection_idx = ci
      state.selected.request_idx = ri
      state.current_request = {
        method = "GET", url = "", headers = {},
        body = "", body_type = "none", auth = { type = "none" },
      }
      state.pending_response = nil
      state.collapsed[ci] = false
      collection.save(state.root, state.data)
      ui.render_all(config)
    end)
  end, "New request")

  nmap(buf, "c", function()
    vim.ui.input({ prompt = "Collection name: " }, function(name)
      if not name or name == "" then return end
      table.insert(state.data.collections, {
        id = collection.generate_id(),
        name = name,
        requests = {},
      })
      state.collapsed[#state.data.collections] = false
      collection.save(state.root, state.data)
      M.render(state, config)
    end)
  end, "New collection")

  nmap(buf, "d", function()
    local lnum = vim.api.nvim_win_get_cursor(state.wins.sidebar)[1]
    local lmap = build_line_map(state)
    local entry = lmap[lnum]
    if not entry then return end

    if entry.type == "request" then
      local col = state.data.collections[entry.ci]
      local req_name = col.requests[entry.ri].name
      vim.ui.input({ prompt = "Delete '" .. req_name .. "'? (y/n): " }, function(ans)
        if ans and ans:lower() == "y" then
          table.remove(col.requests, entry.ri)
          if state.selected.collection_idx == entry.ci and state.selected.request_idx == entry.ri then
            state.selected = { collection_idx = nil, request_idx = nil }
            state.current_request = { method = "GET", url = "", headers = {}, body = "", body_type = "none", auth = { type = "none" } }
            state.pending_response = nil
          end
          collection.save(state.root, state.data)
          ui.render_all(config)
        end
      end)
    elseif entry.type == "collection" then
      local col_name = state.data.collections[entry.ci].name
      vim.ui.input({ prompt = "Delete collection '" .. col_name .. "'? (y/n): " }, function(ans)
        if ans and ans:lower() == "y" then
          table.remove(state.data.collections, entry.ci)
          state.selected = { collection_idx = nil, request_idx = nil }
          collection.save(state.root, state.data)
          ui.render_all(config)
        end
      end)
    end
  end, "Delete item")

  nmap(buf, "r", function()
    local lnum = vim.api.nvim_win_get_cursor(state.wins.sidebar)[1]
    local lmap = build_line_map(state)
    local entry = lmap[lnum]
    if not entry then return end

    if entry.type == "request" then
      local req = state.data.collections[entry.ci].requests[entry.ri]
      vim.ui.input({ prompt = "Rename to: ", default = req.name }, function(name)
        if name and name ~= "" then
          req.name = name
          collection.save(state.root, state.data)
          M.render(state, config)
        end
      end)
    elseif entry.type == "collection" then
      local col = state.data.collections[entry.ci]
      vim.ui.input({ prompt = "Rename to: ", default = col.name }, function(name)
        if name and name ~= "" then
          col.name = name
          collection.save(state.root, state.data)
          M.render(state, config)
        end
      end)
    end
  end, "Rename item")

  nmap(buf, "e", function()
    local envs = vim.tbl_keys(state.data.environments or {})
    table.sort(envs)

    if #envs == 0 then
      vim.ui.input({ prompt = "New environment name: " }, function(name)
        if not name or name == "" then return end
        state.data.environments = state.data.environments or {}
        state.data.environments[name] = {}
        state.data.active_environment = name
        collection.save(state.root, state.data)
        ui.render_all(config)
      end)
      return
    end

    -- Add option to create new env
    local choices = vim.list_extend(vim.deepcopy(envs), { "[+ New environment]" })
    vim.ui.select(choices, { prompt = "Select environment:" }, function(choice)
      if not choice then return end
      if choice == "[+ New environment]" then
        vim.ui.input({ prompt = "New environment name: " }, function(name)
          if not name or name == "" then return end
          state.data.environments[name] = {}
          state.data.active_environment = name
          collection.save(state.root, state.data)
          ui.render_all(config)
        end)
      else
        state.data.active_environment = choice
        collection.save(state.root, state.data)
        ui.render_all(config)
      end
    end)
  end, "Switch environment")

  nmap(buf, "q", function() ui.close() end, "Close courier")
  nmap(buf, "<Esc>", function() ui.close() end, "Close courier")
end

return M
