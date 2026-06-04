# KOReader ↔ Anki Integration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A KOReader plugin (`anki.koplugin`) that creates Anki cards while reading (queued offline when needed) and reviews due cards on the e-reader, talking to desktop Anki via the AnkiConnect addon over the LAN.

**Architecture:** Pure-Lua koplugin, outbound HTTP only. Pure modules (`config`, `anki_connect`, `card_builder`, `queue`, `review`) return Lua tables and take JSON codec / HTTP transport / filesystem as injected dependencies, so they unit-test under busted without rapidjson or KOReader globals. KOReader-coupled code (dialogs, `main.lua`, dict/highlight hooks) is smoke-tested on device. Mirrors the proven `koremote.koplugin` layout.

**Tech Stack:** Lua 5.1 (LuaJIT), KOReader plugin API, AnkiConnect HTTP API (`version=6`), luasocket (`socket.http` + `ltn12`), rapidjson (device only), busted 2.3 for tests.

---

## Reference: AnkiConnect API shapes used

All requests: `POST http://host:port` body `{"action": <str>, "version": 6, "params": {...}}`.
All responses: `{"result": <any>, "error": <null|string>}`.

- `version` → number (used for reachability ping).
- `findCards` params `{query="deck:\"X\" is:due"}` → array of cardId numbers.
- `cardsInfo` params `{cards=[id,...]}` → array of `{cardId, question, answer, ...}` (question/answer are rendered HTML).
- `addNote` params `{note={deckName,modelName,fields={...},tags=[...],options={allowDuplicate=bool}}}` → noteId or error.
- `addNotes` params `{notes=[note,...]}` → array of noteId-or-null (null = duplicate/failed).
- `answerCards` params `{answers=[{cardId, ease}]}` → array of bools. ease: 1=Again, 2=Hard, 3=Good, 4=Easy.

**rapidjson null trap:** `rapidjson.decode` turns JSON `null` into the sentinel `rapidjson.null`, which is **truthy** in Lua. Pure code never inspects it: `parse_response` only treats `error` as set when it is a non-empty string, and `queue.flush` takes an injected `is_null` predicate (real caller checks `rapidjson.null`, tests use a plain nil check).

---

## File structure

```
anki.koplugin/
  _meta.lua                 -- plugin metadata
  main.lua                  -- entry: menu, hooks, lifecycle, init flush  [smoke]
  config.lua                -- defaults merge + serialize (pure) + load/save
  anki_connect.lua          -- request_table/parse_response/invoke/is_reachable
  card_builder.lua          -- build note payload from lookup/highlight (pure)
  queue.lua                 -- note_key/dedup/flush (pure) + file append/load/save
  review.lua                -- due_query/html_to_text/due_cards/display_for/grade
  ui/add_dialog.lua         -- confirm/edit a card before sending  [smoke]
  ui/review_dialog.lua      -- review screen widget  [smoke]
  anki_settings.sample.lua  -- documented sample config
  README.md
  .busted                   -- busted config
  .gitignore
  spec/
    scaffold_spec.lua
    config_spec.lua
    anki_connect_spec.lua
    card_builder_spec.lua
    queue_spec.lua
    review_spec.lua
```

Run all tests from the repo root with: `busted`

---

## Task 1: Scaffold

**Files:**
- Create: `_meta.lua`
- Create: `.busted`
- Create: `.gitignore`
- Create: `spec/scaffold_spec.lua`

- [ ] **Step 1: Write the failing sanity test**

`spec/scaffold_spec.lua`:
```lua
describe("scaffold", function()
    it("runs busted", function()
        assert.are.equal(2, 1 + 1)
    end)

    it("loads plugin metadata", function()
        local meta = require("_meta")
        assert.are.equal("anki", meta.name)
        assert.is_string(meta.version)
    end)
end)
```

- [ ] **Step 2: Run it to verify it fails**

Run: `busted spec/scaffold_spec.lua`
Expected: FAIL — `module '_meta' not found`.

- [ ] **Step 3: Create the scaffold files**

`.busted`:
```lua
return {
    default = {
        lpath = "./?.lua;./?/init.lua",
        pattern = "_spec",
    },
}
```

`.gitignore`:
```
*.swp
.DS_Store
```

`_meta.lua`:
```lua
return {
    name = "anki",
    fullname = "Anki",
    description = "Create Anki cards while reading and review due cards via AnkiConnect over the LAN.",
    version = "v0.1.0",
}
```

- [ ] **Step 4: Run it to verify it passes**

Run: `busted`
Expected: PASS — `2 successes / 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add _meta.lua .busted .gitignore spec/scaffold_spec.lua
git commit -m "chore: scaffold anki.koplugin with busted"
```

---

## Task 2: config.lua — defaults, merge, serialize, load/save

**Files:**
- Create: `config.lua`
- Test: `spec/config_spec.lua`

- [ ] **Step 1: Write the failing tests**

`spec/config_spec.lua`:
```lua
local Config = require("config")

describe("Config.merge", function()
    it("fills missing keys from defaults", function()
        local out = Config.merge({ host = "127.0.0.1", port = 8765 }, { host = "192.168.1.5" })
        assert.are.equal("192.168.1.5", out.host)
        assert.are.equal(8765, out.port)
    end)

    it("returns a copy of defaults when user is nil", function()
        local defaults = { host = "127.0.0.1", port = 8765 }
        local out = Config.merge(defaults, nil)
        out.host = "changed"
        assert.are.equal("127.0.0.1", defaults.host) -- original untouched
    end)
end)

describe("Config.defaults", function()
    it("ships sane defaults", function()
        local d = Config.defaults()
        assert.are.equal(8765, d.port)
        assert.are.equal("Basic", d.note_type)
        assert.are.equal("Front", d.fields.front)
        assert.are.equal("Back", d.fields.back)
        assert.are.same({ "koreader" }, d.tags)
        assert.is_false(d.allow_duplicate)
    end)
end)

describe("Config.serialize", function()
    it("round-trips through load()", function()
        local cfg = {
            host = "192.168.31.50", port = 8765,
            deck = "Spanish", note_type = "Basic",
            fields = { front = "Front", back = "Back" },
            tags = { "koreader", "vocab" }, allow_duplicate = false,
        }
        local src = Config.serialize(cfg)
        local fn = assert(load(src))
        assert.are.same(cfg, fn())
    end)
end)
```

- [ ] **Step 2: Run to verify it fails**

Run: `busted spec/config_spec.lua`
Expected: FAIL — `module 'config' not found`.

- [ ] **Step 3: Implement config.lua**

`config.lua`:
```lua
local Config = {}

function Config.defaults()
    return {
        host = "127.0.0.1", port = 8765,
        deck = "Default", note_type = "Basic",
        fields = { front = "Front", back = "Back" },
        tags = { "koreader" }, allow_duplicate = false,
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
```

- [ ] **Step 4: Run to verify it passes**

Run: `busted spec/config_spec.lua`
Expected: PASS — `4 successes / 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add config.lua spec/config_spec.lua
git commit -m "feat: config defaults, merge, and serialize round-trip"
```

---

## Task 3: anki_connect.lua — request/response + invoke

**Files:**
- Create: `anki_connect.lua`
- Test: `spec/anki_connect_spec.lua`

- [ ] **Step 1: Write the failing tests**

`spec/anki_connect_spec.lua`:
```lua
local AnkiConnect = require("anki_connect")

describe("AnkiConnect.request_table", function()
    it("wraps action with version 6 and params", function()
        local r = AnkiConnect.request_table("findCards", { query = "is:due" })
        assert.are.same({ action = "findCards", version = 6, params = { query = "is:due" } }, r)
    end)

    it("defaults params to empty table", function()
        local r = AnkiConnect.request_table("version")
        assert.are.same({ action = "version", version = 6, params = {} }, r)
    end)
end)

describe("AnkiConnect.parse_response", function()
    it("returns result when error is null/absent", function()
        local res, err = AnkiConnect.parse_response({ result = { 1, 2 }, error = nil })
        assert.are.same({ 1, 2 }, res)
        assert.is_nil(err)
    end)

    it("returns error when error is a non-empty string", function()
        local res, err = AnkiConnect.parse_response({ result = nil, error = "deck not found" })
        assert.is_nil(res)
        assert.are.equal("deck not found", err)
    end)

    it("ignores empty-string errors", function()
        local res, err = AnkiConnect.parse_response({ result = 5, error = "" })
        assert.are.equal(5, res)
        assert.is_nil(err)
    end)

    it("rejects non-table responses", function()
        local res, err = AnkiConnect.parse_response("nope")
        assert.is_nil(res)
        assert.is_string(err)
    end)
end)

describe("AnkiConnect.invoke", function()
    local cfg = { host = "h", port = 1, timeout = 2 }

    it("encodes, transports, decodes, and parses a success", function()
        local seen = {}
        local deps = {
            encode = function(t) seen.encoded = t; return "ENCODED" end,
            transport = function(host, port, body) seen.host, seen.port, seen.body = host, port, body; return "RAW" end,
            decode = function(raw) seen.decoded = raw; return { result = { 7 }, error = nil } end,
        }
        local res, err = AnkiConnect.invoke(cfg, "findCards", { query = "q" }, deps)
        assert.are.same({ 7 }, res)
        assert.is_nil(err)
        assert.are.equal("h", seen.host)
        assert.are.equal(1, seen.port)
        assert.are.equal("ENCODED", seen.body)
        assert.are.same({ action = "findCards", version = 6, params = { query = "q" } }, seen.encoded)
    end)

    it("surfaces a transport failure as err", function()
        local deps = {
            encode = function() return "x" end,
            transport = function() return nil, "timeout" end,
            decode = function() error("should not decode") end,
        }
        local res, err = AnkiConnect.invoke(cfg, "version", nil, deps)
        assert.is_nil(res)
        assert.are.equal("timeout", err)
    end)

    it("surfaces an AnkiConnect error from the body", function()
        local deps = {
            encode = function() return "x" end,
            transport = function() return "RAW" end,
            decode = function() return { result = nil, error = "model not found" } end,
        }
        local res, err = AnkiConnect.invoke(cfg, "addNote", {}, deps)
        assert.is_nil(res)
        assert.are.equal("model not found", err)
    end)
end)

describe("AnkiConnect.is_reachable", function()
    it("is true when version invoke returns a result", function()
        local deps = {
            encode = function() return "x" end,
            transport = function() return "RAW" end,
            decode = function() return { result = 6, error = nil } end,
        }
        assert.is_true(AnkiConnect.is_reachable({ host = "h", port = 1 }, deps))
    end)

    it("is false when unreachable", function()
        local deps = {
            encode = function() return "x" end,
            transport = function() return nil, "conn refused" end,
            decode = function() return {} end,
        }
        assert.is_false(AnkiConnect.is_reachable({ host = "h", port = 1 }, deps))
    end)
end)
```

- [ ] **Step 2: Run to verify it fails**

Run: `busted spec/anki_connect_spec.lua`
Expected: FAIL — `module 'anki_connect' not found`.

- [ ] **Step 3: Implement anki_connect.lua**

`anki_connect.lua`:
```lua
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
```

- [ ] **Step 4: Run to verify it passes**

Run: `busted spec/anki_connect_spec.lua`
Expected: PASS — `9 successes / 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add anki_connect.lua spec/anki_connect_spec.lua
git commit -m "feat: AnkiConnect client with injectable codec and transport"
```

---

## Task 4: card_builder.lua — build note payload

**Files:**
- Create: `card_builder.lua`
- Test: `spec/card_builder_spec.lua`

- [ ] **Step 1: Write the failing tests**

`spec/card_builder_spec.lua`:
```lua
local CardBuilder = require("card_builder")

local function cfg(extra)
    local c = {
        deck = "Spanish", note_type = "Basic",
        fields = { front = "Front", back = "Back" },
        tags = { "koreader" }, allow_duplicate = false,
    }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end

describe("CardBuilder.build", function()
    it("maps a dictionary lookup with context appended to the back", function()
        local note = CardBuilder.build(
            { kind = "lookup", text = "perro", definition = "dog", context = "El perro corre." },
            cfg())
        assert.are.equal("Spanish", note.deckName)
        assert.are.equal("Basic", note.modelName)
        assert.are.equal("perro", note.fields.Front)
        assert.are.equal("dog\n\n— El perro corre.", note.fields.Back)
        assert.are.same({ "koreader" }, note.tags)
        assert.is_false(note.options.allowDuplicate)
    end)

    it("writes context to a dedicated field when configured", function()
        local note = CardBuilder.build(
            { kind = "lookup", text = "perro", definition = "dog", context = "El perro corre." },
            cfg({ note_type = "WithContext",
                  fields = { front = "Front", back = "Back", context = "Context" } }))
        assert.are.equal("dog", note.fields.Back)
        assert.are.equal("El perro corre.", note.fields.Context)
    end)

    it("handles a raw highlight with no definition (front only)", function()
        local note = CardBuilder.build(
            { kind = "highlight", text = "to be fond of" },
            cfg())
        assert.are.equal("to be fond of", note.fields.Front)
        assert.is_nil(note.fields.Back)
    end)

    it("omits an empty context", function()
        local note = CardBuilder.build(
            { kind = "lookup", text = "perro", definition = "dog", context = "" },
            cfg())
        assert.are.equal("dog", note.fields.Back)
    end)

    it("honours allow_duplicate = true", function()
        local note = CardBuilder.build(
            { kind = "highlight", text = "x" },
            cfg({ allow_duplicate = true }))
        assert.is_true(note.options.allowDuplicate)
    end)
end)
```

- [ ] **Step 2: Run to verify it fails**

Run: `busted spec/card_builder_spec.lua`
Expected: FAIL — `module 'card_builder' not found`.

- [ ] **Step 3: Implement card_builder.lua**

`card_builder.lua`:
```lua
local CardBuilder = {}

-- input: { kind = "lookup"|"highlight", text, definition?, context? }
-- cfg:   { deck, note_type, fields = { front, back, context? }, tags, allow_duplicate }
function CardBuilder.build(input, cfg)
    local fields = {}
    fields[cfg.fields.front] = input.text or ""

    local back = input.definition or ""
    local has_context = type(input.context) == "string" and input.context ~= ""

    if has_context and cfg.fields.context then
        fields[cfg.fields.context] = input.context
    elseif has_context then
        back = (back ~= "" and (back .. "\n\n") or "") .. "— " .. input.context
    end

    if back ~= "" then
        fields[cfg.fields.back] = back
    end

    return {
        deckName = cfg.deck,
        modelName = cfg.note_type,
        fields = fields,
        tags = cfg.tags,
        options = { allowDuplicate = cfg.allow_duplicate and true or false },
    }
end

return CardBuilder
```

- [ ] **Step 4: Run to verify it passes**

Run: `busted spec/card_builder_spec.lua`
Expected: PASS — `5 successes / 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add card_builder.lua spec/card_builder_spec.lua
git commit -m "feat: build Anki note payloads from lookups and highlights"
```

---

## Task 5: queue.lua — offline queue

**Files:**
- Create: `queue.lua`
- Test: `spec/queue_spec.lua`

- [ ] **Step 1: Write the failing tests**

`spec/queue_spec.lua`:
```lua
local Queue = require("queue")

local function note(front, back)
    return { deckName = "D", modelName = "Basic",
             fields = { Front = front, Back = back }, tags = { "koreader" },
             options = { allowDuplicate = false } }
end

describe("Queue.note_key", function()
    it("is stable regardless of field insertion order", function()
        local a = { fields = { Front = "x", Back = "y" } }
        local b = { fields = { Back = "y", Front = "x" } }
        assert.are.equal(Queue.note_key(a), Queue.note_key(b))
    end)

    it("differs for different content", function()
        assert.are_not.equal(
            Queue.note_key({ fields = { Front = "x" } }),
            Queue.note_key({ fields = { Front = "z" } }))
    end)
end)

describe("Queue.dedup", function()
    it("keeps the first occurrence of each key", function()
        local out = Queue.dedup({ note("a", "1"), note("a", "1"), note("b", "2") })
        assert.are.equal(2, #out)
        assert.are.equal("a", out[1].fields.Front)
        assert.are.equal("b", out[2].fields.Front)
    end)
end)

describe("Queue.flush", function()
    local function is_nil(v) return v == nil end

    it("keeps all notes when addNotes is unreachable", function()
        local notes = { note("a", "1"), note("b", "2") }
        local res = Queue.flush(notes, function() return nil, "down" end, is_nil)
        assert.are.equal(0, #res.added)
        assert.are.equal(2, #res.kept)
    end)

    it("separates added (id) from kept (null)", function()
        local notes = { note("a", "1"), note("b", "2"), note("c", "3") }
        local addNotes = function() return { 111, nil, 333 } end
        local res = Queue.flush(notes, addNotes, is_nil)
        assert.are.equal(2, #res.added)
        assert.are.equal(1, #res.kept)
        assert.are.equal("b", res.kept[1].fields.Front)
    end)

    it("returns empty result for an empty queue", function()
        local res = Queue.flush({}, function() error("no call") end, is_nil)
        assert.are.equal(0, #res.added)
        assert.are.equal(0, #res.kept)
    end)
end)

describe("Queue file IO", function()
    -- in-memory fs + identity-ish codec
    local function mem_fs(initial)
        local store = { content = initial }
        return store, {
            read = function() return store.content end,
            write = function(_, c) store.content = c; return true end,
            append = function(_, c) store.content = (store.content or "") .. c; return true end,
        }
    end
    local codec = {
        encode = function(t) return "F=" .. t.fields.Front end,
        decode = function(line) return { fields = { Front = line:match("^F=(.*)$") } } end,
    }

    it("appends an encoded line", function()
        local store, fs = mem_fs(nil)
        Queue.append(note("hi", "x"), codec, fs, "p")
        assert.are.equal("F=hi\n", store.content)
    end)

    it("loads notes line by line", function()
        local _, fs = mem_fs("F=a\nF=b\n")
        local notes = Queue.load(codec, fs, "p")
        assert.are.equal(2, #notes)
        assert.are.equal("a", notes[1].fields.Front)
        assert.are.equal("b", notes[2].fields.Front)
    end)

    it("saves remaining notes, overwriting the file", function()
        local store, fs = mem_fs("F=old\n")
        Queue.save({ note("keep", "x") }, codec, fs, "p")
        assert.are.equal("F=keep\n", store.content)
    end)
end)
```

- [ ] **Step 2: Run to verify it fails**

Run: `busted spec/queue_spec.lua`
Expected: FAIL — `module 'queue' not found`.

- [ ] **Step 3: Implement queue.lua**

`queue.lua`:
```lua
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
```

- [ ] **Step 4: Run to verify it passes**

Run: `busted spec/queue_spec.lua`
Expected: PASS — `9 successes / 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add queue.lua spec/queue_spec.lua
git commit -m "feat: offline note queue with dedup and batch flush"
```

---

## Task 6: review.lua — due cards, render, grade

**Files:**
- Create: `review.lua`
- Test: `spec/review_spec.lua`

- [ ] **Step 1: Write the failing tests**

`spec/review_spec.lua`:
```lua
local Review = require("review")

describe("Review.due_query", function()
    it("scopes to a deck and due cards", function()
        assert.are.equal('deck:"Spanish" is:due', Review.due_query("Spanish"))
    end)
end)

describe("Review.html_to_text", function()
    it("strips tags and decodes entities", function()
        assert.are.equal("hello world",
            Review.html_to_text("<div>hello&nbsp;<b>world</b></div>"))
    end)

    it("turns <br> into newlines", function()
        assert.are.equal("a\nb", Review.html_to_text("a<br>b"))
    end)

    it("returns empty string for non-strings", function()
        assert.are.equal("", Review.html_to_text(nil))
    end)
end)

describe("Review.EASE", function()
    it("maps the four grades", function()
        assert.are.equal(1, Review.EASE.again)
        assert.are.equal(2, Review.EASE.hard)
        assert.are.equal(3, Review.EASE.good)
        assert.are.equal(4, Review.EASE.easy)
    end)
end)

describe("Review.due_cards", function()
    it("calls findCards with the due query", function()
        local seen = {}
        local invoke = function(action, params)
            seen.action, seen.params = action, params
            return { 10, 20 }
        end
        local ids = Review.due_cards("Spanish", invoke)
        assert.are.same({ 10, 20 }, ids)
        assert.are.equal("findCards", seen.action)
        assert.are.equal('deck:"Spanish" is:due', seen.params.query)
    end)
end)

describe("Review.display_for", function()
    it("returns empty for no cards without calling invoke", function()
        local out = Review.display_for({}, function() error("no call") end)
        assert.are.same({}, out)
    end)

    it("pairs cardId with plain-text question/answer", function()
        local invoke = function(action, params)
            assert.are.equal("cardsInfo", action)
            assert.are.same({ 1 }, params.cards)
            return { { cardId = 1, question = "<b>Q</b>", answer = "A&amp;B" } }
        end
        local out = Review.display_for({ 1 }, invoke)
        assert.are.equal(1, #out)
        assert.are.equal(1, out[1].cardId)
        assert.are.equal("Q", out[1].question)
        assert.are.equal("A&B", out[1].answer)
    end)
end)

describe("Review.grade", function()
    it("calls answerCards with cardId and ease", function()
        local seen = {}
        local invoke = function(action, params) seen.action, seen.params = action, params; return { true } end
        Review.grade(42, Review.EASE.good, invoke)
        assert.are.equal("answerCards", seen.action)
        assert.are.same({ answers = { { cardId = 42, ease = 3 } } }, seen.params)
    end)
end)
```

- [ ] **Step 2: Run to verify it fails**

Run: `busted spec/review_spec.lua`
Expected: FAIL — `module 'review' not found`.

- [ ] **Step 3: Implement review.lua**

`review.lua`:
```lua
local Review = {}

Review.EASE = { again = 1, hard = 2, good = 3, easy = 4 }

-- Pure.
function Review.due_query(deck)
    return string.format('deck:"%s" is:due', deck)
end

-- Pure: reduce AnkiConnect's rendered HTML to plain text for e-ink.
function Review.html_to_text(html)
    if type(html) ~= "string" then return "" end
    local t = html
    t = t:gsub("<br%s*/?>", "\n")
    t = t:gsub("</p>", "\n")
    t = t:gsub("<[^>]*>", "")
    t = t:gsub("&nbsp;", " ")
    t = t:gsub("&amp;", "&")
    t = t:gsub("&lt;", "<")
    t = t:gsub("&gt;", ">")
    t = t:gsub("&#39;", "'")
    t = t:gsub("&quot;", '"')
    t = t:gsub("[ \t]+", " ")
    t = t:gsub("%s*\n%s*", "\n")
    t = t:gsub("^%s+", ""):gsub("%s+$", "")
    return t
end

-- invoke(action, params) -> result, err   (injected; from main.lua)
function Review.due_cards(deck, invoke)
    return invoke("findCards", { query = Review.due_query(deck) })
end

function Review.display_for(cardIds, invoke)
    if #cardIds == 0 then return {}, nil end
    local info, err = invoke("cardsInfo", { cards = cardIds })
    if not info then return nil, err end
    local out = {}
    for _, c in ipairs(info) do
        out[#out + 1] = {
            cardId = c.cardId,
            question = Review.html_to_text(c.question),
            answer = Review.html_to_text(c.answer),
        }
    end
    return out, nil
end

function Review.grade(cardId, ease, invoke)
    return invoke("answerCards", { answers = { { cardId = cardId, ease = ease } } })
end

return Review
```

- [ ] **Step 4: Run to verify it passes**

Run: `busted spec/review_spec.lua`
Expected: PASS — `8 successes / 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add review.lua spec/review_spec.lua
git commit -m "feat: review query, HTML-to-text, due fetch, and grading"
```

---

## Task 7: ui/add_dialog.lua — confirm/edit card (on-device smoke)

**Files:**
- Create: `ui/add_dialog.lua`

This module is KOReader-coupled (`MultiInputDialog`, `UIManager`) and is verified
on device, not under busted.

- [ ] **Step 1: Implement ui/add_dialog.lua**

`ui/add_dialog.lua`:
```lua
local MultiInputDialog = require("ui/widget/multiinputdialog")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local AddDialog = {}

-- Shows front/back fields for confirmation/editing.
-- note: card_builder output. cfg: current config. on_confirm(edited_fields_table).
-- on_confirm receives { front = <str>, back = <str> } (already field-name-resolved
-- back into the note by the caller).
function AddDialog.show(note, cfg, on_confirm)
    local front_name, back_name = cfg.fields.front, cfg.fields.back
    local dialog
    dialog = MultiInputDialog:new{
        title = _("Add to Anki"),
        fields = {
            { description = _("Front"), text = note.fields[front_name] or "" },
            { description = _("Back"), text = note.fields[back_name] or "" },
        },
        buttons = {
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function() UIManager:close(dialog) end,
                },
                {
                    text = _("Add"),
                    is_enter_default = true,
                    callback = function()
                        local values = dialog:getFields()
                        UIManager:close(dialog)
                        on_confirm({ front = values[1], back = values[2] })
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
    return dialog
end

return AddDialog
```

- [ ] **Step 2: Smoke-test on device**

Defer device testing to Task 12 (combined end-to-end run). For now confirm the file
loads syntactically:

Run: `luajit -e 'assert(loadfile("ui/add_dialog.lua"))' && echo OK`
Expected: `OK` (parses; KOReader requires are not resolved here, only syntax).

> If `luajit` is unavailable, use `lua5.1 -e ...` or `lua -e ...`.

- [ ] **Step 3: Commit**

```bash
git add ui/add_dialog.lua
git commit -m "feat: add-to-Anki confirmation dialog"
```

---

## Task 8: ui/review_dialog.lua — review screen (on-device smoke)

**Files:**
- Create: `ui/review_dialog.lua`

- [ ] **Step 1: Implement ui/review_dialog.lua**

`ui/review_dialog.lua`:
```lua
local ButtonDialog = require("ui/widget/buttondialog")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local Review = require("review")
local _ = require("gettext")

local ReviewDialog = {}

-- cards: list of { cardId, question, answer } from Review.display_for.
-- grade_fn(cardId, ease) performs the answer (wraps Review.grade with invoke).
function ReviewDialog.start(cards, grade_fn)
    if not cards or #cards == 0 then
        UIManager:show(InfoMessage:new{ text = _("Nothing to review.") })
        return
    end

    local index = 1
    local current

    local show_question, show_answer

    local function remaining_text()
        return string.format("(%d/%d)", index, #cards)
    end

    local function advance()
        index = index + 1
        if index > #cards then
            UIManager:show(InfoMessage:new{ text = _("Review complete.") })
            return
        end
        show_question()
    end

    local function grade_and_advance(ease)
        local card = cards[index]
        UIManager:close(current)
        local ok, err = grade_fn(card.cardId, ease)
        if not ok then
            UIManager:show(InfoMessage:new{ text = _("Grade failed: ") .. tostring(err) })
        end
        advance()
    end

    show_answer = function()
        UIManager:close(current)
        local card = cards[index]
        current = ButtonDialog:new{
            title = card.answer .. "\n\n" .. remaining_text(),
            title_align = "center",
            buttons = {
                {
                    { text = _("Again"), callback = function() grade_and_advance(Review.EASE.again) end },
                    { text = _("Hard"), callback = function() grade_and_advance(Review.EASE.hard) end },
                },
                {
                    { text = _("Good"), callback = function() grade_and_advance(Review.EASE.good) end },
                    { text = _("Easy"), callback = function() grade_and_advance(Review.EASE.easy) end },
                },
            },
        }
        UIManager:show(current)
    end

    show_question = function()
        local card = cards[index]
        current = ButtonDialog:new{
            title = card.question .. "\n\n" .. remaining_text(),
            title_align = "center",
            buttons = {
                {
                    { text = _("Show answer"), callback = show_answer },
                    { text = _("Stop"), callback = function() UIManager:close(current) end },
                },
            },
        }
        UIManager:show(current)
    end

    show_question()
end

return ReviewDialog
```

- [ ] **Step 2: Syntax check**

Run: `luajit -e 'assert(loadfile("ui/review_dialog.lua"))' && echo OK`
Expected: `OK`.

- [ ] **Step 3: Commit**

```bash
git add ui/review_dialog.lua
git commit -m "feat: e-ink review dialog with four grade buttons"
```

---

## Task 9: main.lua — wiring, menu, highlight hook, init flush (on-device smoke)

**Files:**
- Create: `main.lua`

This is the KOReader plugin entry. It wires the pure modules together, registers the
highlight-menu trigger (the dictionary-popup trigger is added in Task 10), exposes a
menu, and flushes the queue on init.

- [ ] **Step 1: Implement main.lua**

`main.lua`:
```lua
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local Config = require("config")
local AnkiConnect = require("anki_connect")
local CardBuilder = require("card_builder")
local Queue = require("queue")
local Review = require("review")
local AddDialog = require("ui/add_dialog")
local ReviewDialog = require("ui/review_dialog")

local Anki = WidgetContainer:extend{
    name = "anki",
    is_doc_only = false,
}

-- Real codec/transport deps for AnkiConnect (rapidjson only required on device).
local function rj_null()
    return require("rapidjson").null
end

function Anki:init()
    self.cfg = Config.load()
    self.deps = {} -- defaults inside anki_connect use rapidjson + socket.http
    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end
    if self.ui and self.ui.highlight then
        self.ui.highlight:addToHighlightDialog("anki_add", function(_inst)
            return {
                text = _("Add to Anki"),
                callback = function()
                    local text = _inst.selected_text and _inst.selected_text.text or ""
                    self:addCard({ kind = "highlight", text = text })
                    _inst:onClose()
                end,
            }
        end)
    end
    -- Flush any queued notes if Anki is reachable.
    self:flushQueue(true)
end

-- invoke closure bound to current config/deps.
function Anki:invoke(action, params)
    return AnkiConnect.invoke(self.cfg, action, params, self.deps)
end

function Anki:addCard(input)
    local note = CardBuilder.build(input, self.cfg)
    AddDialog.show(note, self.cfg, function(edited)
        note.fields[self.cfg.fields.front] = edited.front
        if edited.back ~= "" then
            note.fields[self.cfg.fields.back] = edited.back
        end
        self:commitNote(note)
    end)
end

function Anki:commitNote(note)
    if AnkiConnect.is_reachable(self.cfg, self.deps) then
        local id, err = self:invoke("addNote", { note = note })
        if id then
            UIManager:show(InfoMessage:new{ text = _("Added to Anki.") })
        else
            UIManager:show(InfoMessage:new{ text = _("Anki error: ") .. tostring(err) })
        end
    else
        Queue.append(note)
        UIManager:show(InfoMessage:new{ text = _("Anki offline — card queued.") })
    end
end

function Anki:flushQueue(silent)
    if not AnkiConnect.is_reachable(self.cfg, self.deps) then
        if not silent then
            UIManager:show(InfoMessage:new{ text = _("Anki not reachable.") })
        end
        return
    end
    local notes = Queue.dedup(Queue.load())
    if #notes == 0 then
        if not silent then UIManager:show(InfoMessage:new{ text = _("Queue empty.") }) end
        return
    end
    local null = rj_null()
    local addNotes = function(ns) return self:invoke("addNotes", { notes = ns }) end
    local res = Queue.flush(notes, addNotes, function(v) return v == nil or v == null end)
    Queue.save(res.kept)
    UIManager:show(InfoMessage:new{
        text = string.format(_("Flushed %d, kept %d."), #res.added, #res.kept) })
end

function Anki:startReview()
    if not AnkiConnect.is_reachable(self.cfg, self.deps) then
        UIManager:show(InfoMessage:new{ text = _("Anki not reachable for review.") })
        return
    end
    local ids, err = Review.due_cards(self.cfg.deck, function(a, p) return self:invoke(a, p) end)
    if not ids then
        UIManager:show(InfoMessage:new{ text = _("Find due failed: ") .. tostring(err) })
        return
    end
    local cards = Review.display_for(ids, function(a, p) return self:invoke(a, p) end)
    ReviewDialog.start(cards or {}, function(cardId, ease)
        return Review.grade(cardId, ease, function(a, p) return self:invoke(a, p) end)
    end)
end

function Anki:addToMainMenu(menu_items)
    menu_items.anki = {
        text = _("Anki"),
        sub_item_table = {
            { text = _("Review due cards"), callback = function() self:startReview() end },
            { text = _("Sync queue now"), callback = function() self:flushQueue(false) end },
            { text = _("Deck: ") .. self.cfg.deck, keep_menu_open = true,
              callback = function() self:editDeck() end },
            { text = _("Host: ") .. self.cfg.host .. ":" .. self.cfg.port, keep_menu_open = true,
              callback = function() self:editHost() end },
        },
    }
end

function Anki:editDeck()
    local InputDialog = require("ui/widget/inputdialog")
    local dialog
    dialog = InputDialog:new{
        title = _("Anki deck"),
        input = self.cfg.deck,
        buttons = {{
            { text = _("Cancel"), callback = function() UIManager:close(dialog) end },
            { text = _("Save"), is_enter_default = true, callback = function()
                self.cfg.deck = dialog:getInputText()
                Config.save(self.cfg)
                UIManager:close(dialog)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Anki:editHost()
    local MultiInputDialog = require("ui/widget/multiinputdialog")
    local dialog
    dialog = MultiInputDialog:new{
        title = _("AnkiConnect host"),
        fields = {
            { description = _("Host/IP"), text = self.cfg.host },
            { description = _("Port"), text = tostring(self.cfg.port) },
        },
        buttons = {{
            { text = _("Cancel"), callback = function() UIManager:close(dialog) end },
            { text = _("Save"), is_enter_default = true, callback = function()
                local v = dialog:getFields()
                self.cfg.host = v[1]
                self.cfg.port = tonumber(v[2]) or self.cfg.port
                Config.save(self.cfg)
                UIManager:close(dialog)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

return Anki
```

- [ ] **Step 2: Syntax check**

Run: `luajit -e 'assert(loadfile("main.lua"))' && echo OK`
Expected: `OK`.

- [ ] **Step 3: Run the full unit suite (no regressions)**

Run: `busted`
Expected: PASS — all pure-module specs green (Tasks 1–6).

- [ ] **Step 4: Commit**

```bash
git add main.lua
git commit -m "feat: plugin entry — menu, highlight trigger, queue flush, review"
```

---

## Task 10: Dictionary-popup trigger (on-device smoke + verification)

**Files:**
- Modify: `main.lua` (add dict-popup button registration in `init`)

The highlight-menu API (`addToHighlightDialog`) is stable. The dictionary popup
(`DictQuickLookup`) has no equally stable "add button" hook across KOReader versions,
so this trigger is added separately and must be verified against the installed
version (the device runs KOReader v2026.03). The approach: extend the dictionary
button table via the reader's dictionary module.

- [ ] **Step 1: Add the dict-popup registration to `Anki:init`**

In `main.lua`, inside `Anki:init`, after the highlight hook block, add:
```lua
    -- Dictionary popup "Add to Anki" button. The dict popup exposes its extra
    -- buttons through ReaderDictionary; we append one that builds a lookup card.
    if self.ui and self.ui.dictionary then
        local rd = self.ui.dictionary
        if not rd._anki_patched then
            rd._anki_patched = true
            local orig = rd.genHighlightDictionaryButtons or rd.genDictionaryButtons
            -- Fallback path: wrap showDict to inject a button row.
            local orig_show = rd.onShowDictionaryLookup or rd.showDict
            if orig_show then
                local plugin = self
                rd.showDict = function(rd_self, word, results, ...)
                    plugin._last_lookup_word = word
                    plugin._last_lookup_def = results and results[1] and results[1].definition or ""
                    return orig_show(rd_self, word, results, ...)
                end
            end
        end
    end
```

> **Verification note for the implementer:** KOReader's dict-popup button API varies.
> Confirm on device which of these is present and wire the button accordingly:
> 1. `DictQuickLookup` accepts a `buttons_table`/`tweak_buttons_table` callback —
>    preferred: inject a row `{ text = _("Add to Anki"), callback = ... }`.
> 2. Otherwise capture the looked-up word/definition (as above) and add a single
>    "Add last lookup to Anki" entry under the Anki menu as a fallback.
> Pick the cleanest path the installed version supports; do not leave both stubs.

- [ ] **Step 2: Add the menu fallback entry (used only if no in-popup button)**

In `Anki:addToMainMenu`, add to `sub_item_table` (before the Deck entry):
```lua
            { text = _("Add last lookup to Anki"), callback = function()
                if self._last_lookup_word then
                    self:addCard({ kind = "lookup",
                                   text = self._last_lookup_word,
                                   definition = self._last_lookup_def })
                else
                    UIManager:show(InfoMessage:new{ text = _("No recent lookup.") })
                end
            end },
```

- [ ] **Step 3: Syntax check**

Run: `luajit -e 'assert(loadfile("main.lua"))' && echo OK`
Expected: `OK`.

- [ ] **Step 4: Commit**

```bash
git add main.lua
git commit -m "feat: dictionary-lookup trigger with version-safe fallback"
```

---

## Task 11: anki_settings.sample.lua + README

**Files:**
- Create: `anki_settings.sample.lua`
- Create: `README.md`

- [ ] **Step 1: Create the sample config**

`anki_settings.sample.lua`:
```lua
-- Copy to your KOReader settings dir as `anki_settings.lua` and edit.
-- (Find it via KOReader: this is DataStorage:getSettingsDir().)
return {
    host = "192.168.31.50",   -- IP of the desktop running Anki + AnkiConnect
    port = 8765,
    deck = "Default",         -- target deck for new cards and review
    note_type = "Basic",      -- Anki note type (must exist)
    fields = { front = "Front", back = "Back" },
    -- Add context = "<FieldName>" ONLY if your note type has that field;
    -- otherwise reading context is appended to the back field automatically.
    tags = { "koreader" },
    allow_duplicate = false,
}
```

- [ ] **Step 2: Create the README**

`README.md`:
```markdown
# anki.koplugin

Create Anki cards while reading in KOReader and review due cards on your
e-reader, via the [AnkiConnect](https://foosoft.net/projects/anki-connect/)
addon on your desktop Anki.

## How it works

- The plugin makes outbound HTTP calls to AnkiConnect (`http://host:8765`) on
  your LAN. There is no cloud login — Anki has no official cloud API.
- **Create:** "Add to Anki" appears in the highlight menu and the dictionary
  lookup popup. If Anki is unreachable the card is queued locally and flushed
  next time Anki is reachable (on plugin start or via "Sync queue now").
- **Review:** the Anki menu offers "Review due cards" — it pulls `is:due` cards
  for your configured deck, shows question → answer, and you grade with
  Again / Hard / Good / Easy. Review requires Anki to be reachable.

## Setup

1. Install the AnkiConnect addon in desktop Anki.
2. In Anki: Tools → Add-ons → AnkiConnect → Config, set:
   ```json
   { "webBindAddress": "0.0.0.0" }
   ```
   so it accepts LAN connections (default is localhost-only). Restart Anki.
3. Allow port `8765` through the desktop firewall if needed.
4. Copy `anki_settings.sample.lua` to your KOReader settings dir as
   `anki_settings.lua` and set `host` to your desktop's LAN IP.
5. Copy this plugin folder to `koreader/plugins/anki.koplugin/` and restart
   KOReader.

## Known limitations

- Review bypasses Anki's daily new/review limits (cards are graded directly);
  all `is:due` cards for the deck are shown.
- Cards render as plain text reduced from Anki's HTML — no card CSS, images,
  or audio on the e-reader.
- Lua HTTP is synchronous; calls briefly block the UI (short timeouts mitigate).
- Review is online-only; card creation works offline via the queue.

## Development

Pure modules are unit-tested with [busted](https://lunarmodules.github.io/busted/):

```
busted
```

KOReader-coupled code (`main.lua`, `ui/*`) is smoke-tested on device.
```

- [ ] **Step 3: Commit**

```bash
git add anki_settings.sample.lua README.md
git commit -m "docs: sample config and README"
```

---

## Task 12: On-device end-to-end validation (Kindle Oasis)

**Files:** none (validation only)

The device is a jailbroken Kindle Oasis running KOReader v2026.03; desktop Anki with
AnkiConnect is on the same LAN. SSH to the Kindle is dropbear on port 2222 (empty
password) per existing notes.

- [ ] **Step 1: Deploy the plugin to the Kindle**

```bash
scp -P 2222 -r /Users/hudsonbrendon/Github/anki.koplugin \
    root@<kindle-ip>:/mnt/us/koreader/plugins/anki.koplugin
```
Then create `anki_settings.lua` in the KOReader settings dir with the desktop IP.

- [ ] **Step 2: Verify the plugin loads**

Restart KOReader on the Kindle. Open the menu and confirm an "Anki" entry exists
with "Review due cards", "Sync queue now", "Deck", and "Host" items.
Expected: menu present, no crash dialog.

- [ ] **Step 3: Create a card online**

With Anki open on the desktop, highlight a word in a book → "Add to Anki" →
edit if needed → Add.
Expected: "Added to Anki." toast; the note appears in the desktop deck.

- [ ] **Step 4: Create a card offline (queue)**

Close Anki (or turn off the desktop). Highlight a word → "Add to Anki" → Add.
Expected: "Anki offline — card queued." Re-open Anki, choose "Sync queue now".
Expected: "Flushed 1, kept 0." and the note appears in Anki.

- [ ] **Step 5: Review due cards**

Ensure the configured deck has due cards. Anki menu → "Review due cards".
Expected: question shows → "Show answer" reveals it → grading with Good advances
to the next card; "Review complete." at the end. Verify in Anki that the cards'
due dates advanced.

- [ ] **Step 6: Record the result**

If all steps pass, the plugin is validated. Note any version-specific dict-popup
behaviour discovered in Task 10 in the README.

- [ ] **Step 7: Commit any device-driven fixes**

```bash
git add -A
git commit -m "fix: on-device adjustments from Kindle validation"
```

---

## Self-review notes (already applied)

- **Spec coverage:** create (both triggers) → Tasks 4, 9, 10; offline queue → Task 5,
  9; review online-only → Tasks 6, 8, 9; config → Task 2; AnkiConnect client → Task 3;
  error handling → `parse_response`/`commitNote`/`flushQueue`; network gotchas →
  README (Task 11); context-field rule → Task 4 tests; daily-limit limitation → README.
- **Type consistency:** `invoke(action, params)` closure shape is identical across
  `review.lua`, `queue` flush wrapper, and `main.lua`; `Review.EASE` used in both
  `review.lua` and `review_dialog.lua`; note payload keys (`deckName`, `modelName`,
  `fields`, `tags`, `options.allowDuplicate`) match between `card_builder` and the
  AnkiConnect `addNote`/`addNotes` params.
- **rapidjson null trap** handled in two places (`parse_response`, `flush` is_null).
