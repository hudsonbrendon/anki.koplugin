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
