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
