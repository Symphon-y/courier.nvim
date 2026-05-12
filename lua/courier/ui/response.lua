local M = {}

local function nmap(buf, key, fn, desc)
  vim.keymap.set("n", key, fn, { buffer = buf, noremap = true, silent = true, desc = desc })
end

local status_text = {
  [200] = "200 OK",          [201] = "201 Created",
  [204] = "204 No Content",  [301] = "301 Moved",
  [302] = "302 Found",       [304] = "304 Not Modified",
  [400] = "400 Bad Request", [401] = "401 Unauthorized",
  [403] = "403 Forbidden",   [404] = "404 Not Found",
  [405] = "405 Not Allowed", [422] = "422 Unprocessable",
  [429] = "429 Too Many",    [500] = "500 Server Error",
  [502] = "502 Bad Gateway", [503] = "503 Unavailable",
}

local function fmt_size(n)
  if not n then return "?" end
  if n < 1024 then return n .. " B" end
  return string.format("%.1f KB", n / 1024)
end

function M.render(state, config)
  local ui = require("courier.ui")
  local lines = {}
  local resp = state.pending_response

  if not resp then
    table.insert(lines, "")
    table.insert(lines, "  No response yet.")
    table.insert(lines, "")
    table.insert(lines, "  Select a request and press <CR> to send.")
    ui.set_buf_lines(state.bufs.response, lines)
    return
  end

  -- Status line
  local label = status_text[resp.status] or tostring(resp.status)
  local dot = (resp.status >= 200 and resp.status < 300) and "●" or
              (resp.status >= 400) and "○" or "◐"
  table.insert(lines, string.format("  %s %s   %dms   %s",
    dot, label, resp.duration_ms or 0, fmt_size(resp.size)))
  table.insert(lines, "  " .. string.rep("─", 58))

  -- Tab bar
  local response_tabs = { { id = "body", label = "BODY" }, { id = "headers", label = "HEADERS" }, { id = "history", label = "HISTORY" } }
  local tab_line = " "
  for _, t in ipairs(response_tabs) do
    if state.active_tab.response == t.id then
      tab_line = tab_line .. " [" .. t.label .. "] "
    else
      tab_line = tab_line .. "  " .. t.label .. "  "
    end
  end
  table.insert(lines, tab_line)
  table.insert(lines, "  " .. string.rep("─", 58))

  if state.active_tab.response == "body" then
    local body = resp.body or ""
    if body == "" then
      table.insert(lines, "  (empty body)")
    else
      for _, bl in ipairs(vim.split(body, "\n")) do
        table.insert(lines, bl)
      end
    end

  elseif state.active_tab.response == "headers" then
    local pairs_list = {}
    for k, v in pairs(resp.headers or {}) do
      table.insert(pairs_list, { k, v })
    end
    table.sort(pairs_list, function(a, b) return a[1]:lower() < b[1]:lower() end)
    if #pairs_list == 0 then
      table.insert(lines, "  (no headers)")
    else
      for _, pair in ipairs(pairs_list) do
        table.insert(lines, "  " .. pair[1] .. ": " .. pair[2])
      end
    end

  elseif state.active_tab.response == "history" then
    local ci = state.selected.collection_idx
    local ri = state.selected.request_idx
    if not ci or not ri then
      table.insert(lines, "  (no request selected)")
    else
      local req = require("courier.core.collection").find_request(state.data, ci, ri)
      local hist = req and req.history or {}
      if #hist == 0 then
        table.insert(lines, "  (no history for this request)")
      else
        for i, h in ipairs(hist) do
          local hlabel = status_text[h.status] or tostring(h.status)
          table.insert(lines, string.format("  %2d.  %s   %dms   %s",
            i, hlabel, h.duration_ms or 0, h.timestamp or ""))
        end
        table.insert(lines, "")
        table.insert(lines, "  [<CR>] Restore selected entry")
      end
    end
  end

  ui.set_buf_lines(state.bufs.response, lines)
end

function M.setup(state, config)
  local buf = state.bufs.response
  local ui = require("courier.ui")
  local collection = require("courier.core.collection")

  nmap(buf, "B", function()
    state.active_tab.response = "body"
    M.render(state, config)
  end, "Body tab")

  nmap(buf, "H", function()
    state.active_tab.response = "headers"
    M.render(state, config)
  end, "Headers tab")

  nmap(buf, "R", function()
    state.active_tab.response = "history"
    M.render(state, config)
  end, "History tab")

  nmap(buf, "y", function()
    local resp = state.pending_response
    if not resp or not resp.body or resp.body == "" then
      vim.notify("courier: no response body to yank", vim.log.levels.WARN)
      return
    end
    vim.fn.setreg("+", resp.body)
    vim.fn.setreg('"', resp.body)
    vim.notify("courier: yanked " .. fmt_size(#resp.body) .. " to clipboard", vim.log.levels.INFO)
  end, "Yank response body")

  nmap(buf, "p", function()
    local resp = state.pending_response
    if not resp or not resp.body or resp.body == "" then return end

    -- Try jq first, then python3
    local pretty = vim.fn.system("jq . <<'EOF'\n" .. resp.body .. "\nEOF")
    if vim.v.shell_error == 0 and pretty ~= "" then
      state.pending_response.body = pretty:gsub("\n$", "")
      M.render(state, config)
      return
    end

    local py_pretty = vim.fn.system(
      'python3 -c "import sys,json; print(json.dumps(json.load(sys.stdin), indent=2))"',
      resp.body
    )
    if vim.v.shell_error == 0 and py_pretty ~= "" then
      state.pending_response.body = py_pretty:gsub("\n$", "")
      M.render(state, config)
      return
    end

    vim.notify("courier: install jq or python3 to pretty-print JSON", vim.log.levels.WARN)
  end, "Pretty-print JSON")

  nmap(buf, "<CR>", function()
    if state.active_tab.response ~= "history" then return end
    -- Content starts at line 5 (status + divider + tabs + divider)
    local lnum = vim.api.nvim_win_get_cursor(state.wins.response)[1]
    local hist_idx = lnum - 4
    if hist_idx < 1 then return end

    local ci = state.selected.collection_idx
    local ri = state.selected.request_idx
    if not ci or not ri then return end

    local req = collection.find_request(state.data, ci, ri)
    local hist = req and req.history or {}
    local entry = hist[hist_idx]
    if not entry then return end

    state.pending_response = {
      status = entry.status,
      duration_ms = entry.duration_ms,
      body = entry.response_body or "",
      headers = entry.response_headers or {},
      size = entry.response_body and #entry.response_body or 0,
    }
    state.active_tab.response = "body"
    M.render(state, config)
  end, "Restore history entry")

  nmap(buf, "q", function() ui.close() end, "Close courier")
  nmap(buf, "<Esc>", function() ui.close() end, "Close courier")
end

return M
