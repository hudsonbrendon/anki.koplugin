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
