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
        assert.are.equal(2, d.timeout)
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
        -- (loadstring or load): loadstring on Lua 5.1/LuaJIT, load(string) on 5.2+.
        local fn = assert((loadstring or load)(src))
        assert.are.same(cfg, fn())
    end)
end)
