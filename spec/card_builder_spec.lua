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
