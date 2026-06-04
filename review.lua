local Review = {}

Review.EASE = { again = 1, hard = 2, good = 3, easy = 4 }

-- Pure.
function Review.due_query(deck)
    return string.format('deck:"%s" (is:due OR is:new)', deck)
end

-- Pure: reduce AnkiConnect's rendered HTML to plain text for e-ink.
function Review.html_to_text(html)
    if type(html) ~= "string" then return "" end
    local t = html
    t = t:gsub("<style.-</style>", "")
    t = t:gsub("<script.-</script>", "")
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
