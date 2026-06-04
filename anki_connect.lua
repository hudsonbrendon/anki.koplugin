local AnkiConnect = {}

-- Default JSON codec and HTTP transport require their backing libs lazily, so
-- this module loads under busted (no rapidjson/luasocket) for pure unit tests.
local function default_encode(t) return require("rapidjson").encode(t) end
local function default_decode(s) return require("rapidjson").decode(s) end

local function default_transport(host, port, body, timeout)
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    http.TIMEOUT = timeout or 2
    local resp = {}
    local ok, code = http.request({
        url = string.format("http://%s:%d", host, port),
        method = "POST",
        headers = {
            ["content-type"] = "application/json",
            ["content-length"] = tostring(#body),
        },
        source = ltn12.source.string(body),
        sink = ltn12.sink.table(resp),
    })
    if not ok then return nil, tostring(code) end
    if code ~= 200 then return nil, "http " .. tostring(code) end
    return table.concat(resp)
end

-- Pure: build the request envelope.
function AnkiConnect.request_table(action, params)
    return { action = action, version = 6, params = params or {} }
end

-- Pure: extract (result, err). `error` counts only as a non-empty string, which
-- sidesteps the rapidjson.null-is-truthy trap.
function AnkiConnect.parse_response(decoded)
    if type(decoded) ~= "table" then return nil, "invalid response" end
    if type(decoded.error) == "string" and decoded.error ~= "" then
        return nil, decoded.error
    end
    return decoded.result, nil
end

-- deps (all optional): { encode, decode, transport } — injected in tests.
function AnkiConnect.invoke(cfg, action, params, deps)
    deps = deps or {}
    local encode = deps.encode or default_encode
    local decode = deps.decode or default_decode
    local transport = deps.transport or default_transport
    local body = encode(AnkiConnect.request_table(action, params))
    local raw, err = transport(cfg.host, cfg.port, body, cfg.timeout)
    if not raw then return nil, err end
    local ok, decoded = pcall(decode, raw)
    if not ok then return nil, "decode error" end
    return AnkiConnect.parse_response(decoded)
end

function AnkiConnect.is_reachable(cfg, deps)
    local res = AnkiConnect.invoke(cfg, "version", nil, deps)
    return res ~= nil
end

return AnkiConnect
