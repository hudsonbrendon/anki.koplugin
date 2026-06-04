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
