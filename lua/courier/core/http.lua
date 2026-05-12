local M = {}

local function build_curl_args(request, env_vars, timeout)
  local env = require("courier.core.env")
  local url = env.substitute(request.url or "", env_vars)
  local method = request.method or "GET"

  local args = { "curl", "-s", "-i", "--max-time", tostring(timeout or 30), "-X", method }

  -- Merge auth headers first, then explicit headers (explicit wins)
  local auth = request.auth or {}
  if auth.type == "bearer" then
    local token = env.substitute(auth.token or "", env_vars)
    table.insert(args, "-H")
    table.insert(args, "Authorization: Bearer " .. token)
  elseif auth.type == "basic" then
    local user = env.substitute(auth.username or "", env_vars)
    local pass = env.substitute(auth.password or "", env_vars)
    table.insert(args, "-u")
    table.insert(args, user .. ":" .. pass)
  elseif auth.type == "apikey" then
    local val = env.substitute(auth.value or "", env_vars)
    local hdr = env.substitute(auth.header or "X-API-Key", env_vars)
    table.insert(args, "-H")
    table.insert(args, hdr .. ": " .. val)
  end

  local headers = env.substitute_headers(request.headers, env_vars)
  for k, v in pairs(headers) do
    table.insert(args, "-H")
    table.insert(args, k .. ": " .. v)
  end

  local body = request.body
  if body and body ~= "" then
    -- Add Content-Type for json if not set
    if request.body_type == "json" and not headers["Content-Type"] then
      table.insert(args, "-H")
      table.insert(args, "Content-Type: application/json")
    end
    table.insert(args, "-d")
    table.insert(args, body)
  end

  table.insert(args, url)
  return args
end

local function parse_response(raw)
  -- Handle HTTP redirects: find the last HTTP/ header block
  local last_start = 1
  for s in raw:gmatch("()HTTP/%S+ %d+") do
    last_start = s
  end
  raw = raw:sub(last_start)

  local header_end, body_start = raw:find("\r\n\r\n")
  if not header_end then
    header_end, body_start = raw:find("\n\n")
  end

  local header_section = header_end and raw:sub(1, header_end) or raw
  local body = body_start and raw:sub(body_start + 1) or ""

  local status = tonumber(header_section:match("^HTTP/%S+ (%d+)")) or 0

  local headers = {}
  for line in header_section:gmatch("[^\r\n]+") do
    local k, v = line:match("^([^:]+):%s*(.+)$")
    if k and v then
      headers[k] = v
    end
  end

  return { status = status, headers = headers, body = body }
end

function M.send(request, env_vars, config, callback)
  local timeout = config and config.curl_timeout or 30
  local args = build_curl_args(request, env_vars, timeout)
  local chunks = {}
  local start_time = vim.loop.now()

  vim.fn.jobstart(args, {
    on_stdout = function(_, data)
      for _, chunk in ipairs(data) do
        table.insert(chunks, chunk)
      end
    end,
    on_exit = function(_, code)
      local duration_ms = vim.loop.now() - start_time
      if code ~= 0 and #chunks == 0 then
        vim.schedule(function()
          callback(nil, "curl failed (exit " .. code .. "). Is curl installed?")
        end)
        return
      end
      local raw = table.concat(chunks, "\n")
      local response = parse_response(raw)
      response.duration_ms = duration_ms
      response.size = #response.body
      vim.schedule(function()
        callback(response, nil)
      end)
    end,
  })
end

return M
