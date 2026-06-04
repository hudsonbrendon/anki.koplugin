local Review = require("review")

describe("Review.due_query", function()
    it("scopes to a deck and due cards", function()
        assert.are.equal('deck:"Spanish" (is:due OR is:new)', Review.due_query("Spanish"))
    end)
end)

describe("Review.html_to_text", function()
    it("strips tags and decodes entities", function()
        assert.are.equal("hello world",
            Review.html_to_text("<div>hello&nbsp;<b>world</b></div>"))
    end)

    it("turns <br> into newlines", function()
        assert.are.equal("a\nb", Review.html_to_text("a<br>b"))
    end)

    it("returns empty string for non-strings", function()
        assert.are.equal("", Review.html_to_text(nil))
    end)

    it("drops <style> CSS blocks entirely", function()
        assert.are.equal("perro",
            Review.html_to_text("<style>.card {\n font-size: 20px;\n }</style>perro"))
    end)
end)

describe("Review.EASE", function()
    it("maps the four grades", function()
        assert.are.equal(1, Review.EASE.again)
        assert.are.equal(2, Review.EASE.hard)
        assert.are.equal(3, Review.EASE.good)
        assert.are.equal(4, Review.EASE.easy)
    end)
end)

describe("Review.due_cards", function()
    it("calls findCards with the due query", function()
        local seen = {}
        local invoke = function(action, params)
            seen.action, seen.params = action, params
            return { 10, 20 }
        end
        local ids = Review.due_cards("Spanish", invoke)
        assert.are.same({ 10, 20 }, ids)
        assert.are.equal("findCards", seen.action)
        assert.are.equal('deck:"Spanish" (is:due OR is:new)', seen.params.query)
    end)
end)

describe("Review.display_for", function()
    it("returns empty for no cards without calling invoke", function()
        local out = Review.display_for({}, function() error("no call") end)
        assert.are.same({}, out)
    end)

    it("pairs cardId with plain-text question/answer", function()
        local invoke = function(action, params)
            assert.are.equal("cardsInfo", action)
            assert.are.same({ 1 }, params.cards)
            return { { cardId = 1, question = "<b>Q</b>", answer = "A&amp;B" } }
        end
        local out = Review.display_for({ 1 }, invoke)
        assert.are.equal(1, #out)
        assert.are.equal(1, out[1].cardId)
        assert.are.equal("Q", out[1].question)
        assert.are.equal("A&B", out[1].answer)
    end)
end)

describe("Review.grade", function()
    it("calls answerCards with cardId and ease", function()
        local seen = {}
        local invoke = function(action, params) seen.action, seen.params = action, params; return { true } end
        Review.grade(42, Review.EASE.good, invoke)
        assert.are.equal("answerCards", seen.action)
        assert.are.same({ answers = { { cardId = 42, ease = 3 } } }, seen.params)
    end)
end)
