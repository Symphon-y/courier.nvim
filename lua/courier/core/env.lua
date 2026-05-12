local M = {}

function M.get_active(data)
  if not data.active_environment then return {} end
  return data.environments[data.active_environment] or {}
end

function M.substitute(str, env_vars)
  if not str then return str end
  return (str:gsub("{{(%w+)}}", function(key)
    return env_vars[key] or ("{{" .. key .. "}}")
  end))
end

function M.substitute_headers(headers, env_vars)
  local result = {}
  for k, v in pairs(headers or {}) do
    result[M.substitute(k, env_vars)] = M.substitute(v, env_vars)
  end
  return result
end

return M
