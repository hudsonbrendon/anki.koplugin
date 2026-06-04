local Config = {}

function Config.defaults()
    return {
        host = "127.0.0.1", port = 8765,
        deck = "Default", note_type = "Basic",
        fields = { front = "Front", back = "Back" },
        tags = { "koreader" }, allow_duplicate = false,
        timeout = 2,
    }
end

-- Shallow top-level merge; user values win. Returns a fresh table.
function Config.merge(defaults, user)
    local out = {}
    for k, v in pairs(defaults) do out[k] = v end
    if type(user) == "table" then
        for k, v in pairs(user) do out[k] = v end
    end
    return out
end

local function ser(v)
    local t = type(v)
    if t == "string" then return string.format("%q", v) end
    if t == "number" or t == "boolean" then return tostring(v) end
    if t == "table" then
        local parts = {}
        if #v > 0 then -- array
            for _, item in ipairs(v) do parts[#parts + 1] = ser(item) end
            return "{ " .. table.concat(parts, ", ") .. " }"
        end
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do
            parts[#parts + 1] = string.format("[%q] = %s", k, ser(v[k]))
        end
        return "{ " .. table.concat(parts, ", ") .. " }"
    end
    return "nil"
end

function Config.serialize(cfg)
    return "return " .. ser(cfg) .. "\n"
end

-- File IO (smoke-tested on device; uses KOReader globals lazily).
function Config.path()
    local DataStorage = require("datastorage")
    return DataStorage:getSettingsDir() .. "/anki_settings.lua"
end

function Config.load()
    local ok, user = pcall(dofile, Config.path())
    return Config.merge(Config.defaults(), ok and type(user) == "table" and user or nil)
end

function Config.save(cfg)
    local f = io.open(Config.path(), "w")
    if not f then return false end
    f:write(Config.serialize(cfg))
    f:close()
    return true
end

return Config
