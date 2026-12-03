import Foundation

/// The range of `word` in `text` (its first occurrence).
private func range(of word: String, in text: String) -> NSRange {
    (text as NSString).range(of: word)
}

let inlineCodeTests: [TestCase] = [
    // MARK: - Finding code spans

    TestCase(name: "a code span runs from backtick to backtick, both included") {
        let text = "• Run `brew upgrade` tonight"
        expectEqual(InlineCode.spans(in: text), [range(of: "`brew upgrade`", in: text)])
    },
    TestCase(name: "a line can hold several code spans") {
        let text = "– `git fetch` then `git rebase`"
        expectEqual(InlineCode.spans(in: text), [range(of: "`git fetch`", in: text),
                                                range(of: "`git rebase`", in: text)])
    },
    TestCase(name: "empty backticks and an unclosed backtick are not code") {
        expectEqual(InlineCode.spans(in: "• Type `` here"), [])
        expectEqual(InlineCode.spans(in: "• Open `config and fix it"), [])
    },
    TestCase(name: "a code span never crosses a line break") {
        expectEqual(InlineCode.spans(in: "• Start `here\n– and `end"), [])
    },

    // MARK: - Whether a range is in code

    TestCase(name: "a word inside backticks is in code") {
        let text = "• Run `brwe upgrade` tonight"
        expect(InlineCode.isInCode(range(of: "brwe", in: text), in: text))
    },
    TestCase(name: "a word outside backticks is not in code") {
        let text = "• Rnu `brew upgrade` tonihgt"
        expect(!InlineCode.isInCode(range(of: "Rnu", in: text), in: text))
        expect(!InlineCode.isInCode(range(of: "tonihgt", in: text), in: text))
    },
    TestCase(name: "code on one line doesn't cover words on the next") {
        let text = "– `teh`\n• Call teh accountant"
        let secondTeh = NSRange(location: (text as NSString).range(of: "Call ").location + 5, length: 3)
        expect(InlineCode.isInCode(range(of: "teh", in: text), in: text))
        expect(!InlineCode.isInCode(secondTeh, in: text))
    },
    TestCase(name: "a range past the end of the text is not in code") {
        expect(!InlineCode.isInCode(NSRange(location: 40, length: 3), in: "• `x`"))
    },
]
