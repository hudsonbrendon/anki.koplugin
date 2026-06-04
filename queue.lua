local Queue = {}

local function default_codec()
    local rapidjson = require("rapidjson")
    return { encode = rapidjson.encode, decode = rapidjson.decode }
end

local function real_fs()
    return {
        read = function(path)
            local f = io.open(path, "r"); if not f then return nil end
            local c = f:read("*a"); f:close(); return c
        end,
        write = function(path, content)
            local f = io.open(path, "w"); if not f then return false end
            f:write(content); f:close(); return true
        end,
        append = function(path, content)
            local f = io.open(path, "a"); if not f then return false end
            f:write(content); f:close(); return true
        end,
    }
end

function Queue.path()
    local DataStorage = require("datastorage")
    return DataStorage:getSettingsDir() .. "/anki_queue.jsonl"
end

-- Pure: stable key from a note's fields (order-independent).
function Queue.note_key(note)
    local keys = {}
    for k in pairs(note.fields or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do
        parts[#parts + 1] = k .. "=" .. tostring(note.fields[k])
    end
    return table.concat(parts, "\30")
end

-- Pure: drop later notes with a key already seen.
function Queue.dedup(notes)
    local seen, out = {}, {}
    for _, n in ipairs(notes) do
        local key = Queue.note_key(n)
        if not seen[key] then
            seen[key] = true
            out[#out + 1] = n
        end
    end
    return out
end

-- Pure-ish: addNotes(notes) -> ids-array, err. is_null(v) marks a failed/dup id.
function Queue.flush(notes, addNotes, is_null)
    is_null = is_null or function(v) return v == nil end
    if #notes == 0 then return { added = {}, kept = {} } end
    local ids, err = addNotes(notes)
    if not ids then return { added = {}, kept = notes } end -- unreachable: keep all
    local added, kept = {}, {}
    for i, n in ipairs(notes) do
        if is_null(ids[i]) then kept[#kept + 1] = n else added[#added + 1] = n end
    end
    return { added = added, kept = kept }
end

function Queue.append(note, codec, fs, path)
    codec = codec or default_codec(); fs = fs or real_fs(); path = path or Queue.path()
    return fs.append(path, codec.encode(note) .. "\n")
end

function Queue.load(codec, fs, path)
    codec = codec or default_codec(); fs = fs or real_fs(); path = path or Queue.path()
    local notes = {}
    local content = fs.read(path)
    if not content then return notes end
    for line in content:gmatch("[^\n]+") do
        local ok, n = pcall(codec.decode, line)
        if ok and type(n) == "table" then notes[#notes + 1] = n end
    end
    return notes
end

function Queue.save(notes, codec, fs, path)
    codec = codec or default_codec(); fs = fs or real_fs(); path = path or Queue.path()
    local lines = {}
    for _, n in ipairs(notes) do lines[#lines + 1] = codec.encode(n) end
    local content = #lines > 0 and (table.concat(lines, "\n") .. "\n") or ""
    return fs.write(path, content)
end

return Queue
