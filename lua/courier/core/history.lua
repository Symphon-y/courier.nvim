local M = {}

function M.add(request, response, limit)
  limit = limit or 20
  request.history = request.history or {}
  table.insert(request.history, 1, {
    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    status = response.status,
    duration_ms = response.duration_ms,
    response_body = response.body,
    response_headers = response.headers,
  })
  while #request.history > limit do
    table.remove(request.history)
  end
end

return M
