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
