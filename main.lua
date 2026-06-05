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
        self.ui.highlight:addToHighlightDialog("13_add_to_anki", function(_inst)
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
    -- Capture the last dictionary lookup (word + first definition) so it can be
    -- sent to Anki from the menu. The in-popup button is wired on-device (the
    -- DictQuickLookup button API varies by KOReader version); this capture is
    -- guarded so it can never break normal lookups.
    if self.ui and self.ui.dictionary and type(self.ui.dictionary.showDict) == "function" then
        local rd = self.ui.dictionary
        if not rd._anki_patched then
            rd._anki_patched = true
            local plugin = self
            local orig_show = rd.showDict
            rd.showDict = function(rd_self, word, results, ...)
                pcall(function()
                    plugin._last_lookup_word = word
                    plugin._last_lookup_def = Review.html_to_text(
                        results and results[1] and results[1].definition or "")
                end)
                return orig_show(rd_self, word, results, ...)
            end
        end
    end
    -- NOTE: we deliberately do NOT flush the queue here. AnkiConnect calls are
    -- synchronous HTTP and would block the UI thread on every book open (and hang
    -- it if the desktop is slow/unreachable). The queue is flushed only on the
    -- explicit "Sync queue now" menu action and right after a successful add.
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
            -- Online and confirmed working: drain any previously-queued offline
            -- cards. Queue.load() is local file IO (no network) so the empty
            -- case (the norm) costs nothing extra.
            if #Queue.load() > 0 then self:flushQueue(true) end
            return
        end
        -- Add failed after the reachability ping (timeout/race): queue, don't drop.
        Queue.append(note)
        UIManager:show(InfoMessage:new{
            text = _("Anki add failed — card queued: ") .. tostring(err) })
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
    local cards, derr = Review.display_for(ids, function(a, p) return self:invoke(a, p) end)
    if not cards then
        UIManager:show(InfoMessage:new{ text = _("Load cards failed: ") .. tostring(derr) })
        return
    end
    ReviewDialog.start(cards, function(cardId, ease)
        return Review.grade(cardId, ease, function(a, p) return self:invoke(a, p) end)
    end)
end

function Anki:addToMainMenu(menu_items)
    menu_items.anki = {
        text = _("Anki"),
        sub_item_table = {
            { text = _("Add last lookup to Anki"), callback = function()
                if self._last_lookup_word then
                    self:addCard({ kind = "lookup",
                                   text = self._last_lookup_word,
                                   definition = self._last_lookup_def })
                else
                    UIManager:show(InfoMessage:new{ text = _("No recent lookup.") })
                end
            end },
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
