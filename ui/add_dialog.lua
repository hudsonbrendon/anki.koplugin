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
