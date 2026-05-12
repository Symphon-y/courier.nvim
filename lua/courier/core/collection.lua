local M = {}

local function courier_dir(root)
  return root .. "/.courier"
end

local function collections_path(root)
  return courier_dir(root) .. "/collections.json"
end

function M.generate_id()
  local t = os.time()
  local r = math.random(100000, 999999)
  return string.format("%x-%x", t, r)
end

local function empty_data()
  return {
    version = "1",
    environments = {},
    active_environment = nil,
    collections = {},
  }
end

function M.load(root)
  local path = collections_path(root)
  if vim.fn.filereadable(path) == 0 then
    return empty_data()
  end
  local lines = vim.fn.readfile(path)
  local raw = table.concat(lines, "\n")
  local ok, data = pcall(vim.json.decode, raw)
  if not ok or type(data) ~= "table" then
    return empty_data()
  end
  data.version = data.version or "1"
  data.environments = data.environments or {}
  data.collections = data.collections or {}
  return data
end

function M.save(root, data)
  local dir = courier_dir(root)
  if vim.fn.isdirectory(dir) == 0 then
    vim.fn.mkdir(dir, "p")
  end
  local path = collections_path(root)
  local ok, encoded = pcall(vim.json.encode, data)
  if not ok then
    vim.notify("courier: failed to encode collections", vim.log.levels.ERROR)
    return
  end
  vim.fn.writefile({ encoded }, path)
end

function M.find_request(data, collection_idx, request_idx)
  local col = data.collections[collection_idx]
  if not col then return nil end
  return col.requests[request_idx]
end

return M
