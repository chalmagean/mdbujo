import Foundation

let markdownBlockTests: [TestCase] = [
    TestCase(name: "numbered list items are recognised") {
        expectEqual(MarkdownBlocks.numbered("1. First"), NumberedLine(indent: "", number: 1, delimiter: ".", text: "First"))
        expectEqual(MarkdownBlocks.numbered("  12) Twelfth"), NumberedLine(indent: "  ", number: 12, delimiter: ")", text: "Twelfth"))
        expectEqual(MarkdownBlocks.numbered("3. "), NumberedLine(indent: "", number: 3, delimiter: ".", text: ""))
        expectEqual(MarkdownBlocks.numbered("1.5 kg of flour"), nil)
        expectEqual(MarkdownBlocks.numbered("2026 was a year"), nil)
        expectEqual(MarkdownBlocks.numbered("06 Sun Dentist"), nil)
    },
    TestCase(name: "a quote has no space after its >, so a migrated task isn't one") {
        expect(MarkdownBlocks.quote(">To be or not")! == (indent: "", text: "To be or not"))
        expect(MarkdownBlocks.quote("  >Nested")! == (indent: "  ", text: "Nested"))
        expect(MarkdownBlocks.quote(">")! == (indent: "", text: ""))
        expect(MarkdownBlocks.quote("> Call the bank") == nil)
        expect(MarkdownBlocks.quote("• Call") == nil)
        expectEqual(BulletLine.parse(">To be")?.bullet, nil)
        expectEqual(Migration.openTaskCount(in: ">• not a task\n• a task"), 1)
    },
    TestCase(name: "dividers and table rows") {
        expect(MarkdownBlocks.isDivider("---"))
        expect(MarkdownBlocks.isDivider("  *****  "))
        expect(MarkdownBlocks.isDivider("___"))
        expect(!MarkdownBlocks.isDivider("--"))
        expect(!MarkdownBlocks.isDivider("--- text"))
        expect(MarkdownBlocks.isTableRow("| a | b |"))
        expect(MarkdownBlocks.isTableSeparator("| --- | :---: |"))
        expect(!MarkdownBlocks.isTableSeparator("| a | b |"))
        expectEqual(MarkdownBlocks.tableTemplate(), "| Column | Column |\n| --- | --- |\n|  |  |")
    },
    TestCase(name: "Return continues numbered lists and quotes, and ends them on an empty item") {
        expectEqual(LineEditing.continuation(after: "1. First"), .prefix("2. "))
        expectEqual(LineEditing.continuation(after: "  9) Ninth"), .prefix("  10) "))
        expectEqual(LineEditing.continuation(after: "4. "), .endList)
        expectEqual(LineEditing.continuation(after: ">A quote"), .prefix(">"))
        expectEqual(LineEditing.continuation(after: ">"), .endList)
        expectEqual(LineEditing.continuation(after: "> Migrated"), .prefix("• "))
    },
    TestCase(name: "Tab nests a numbered item in a list of its own") {
        expectEqual(LineEditing.indentListItem("3. Third"), "  1. Third")
        expectEqual(LineEditing.indentListItem("• Task"), "  • Task")
    },
    TestCase(name: "Tab in a table moves to the next cell, then the next row, then a new row") {
        let table = "| Name | Age |\n| --- | --- |\n| Ana | 30 |"
        // From the start of the header: "Name" is selected
        expectEqual(MarkdownBlocks.nextCell(in: table, at: 0)?.selection, NSRange(location: 2, length: 4))
        // From inside "Name": "Age"
        expectEqual(MarkdownBlocks.nextCell(in: table, at: 3)?.selection, NSRange(location: 9, length: 3))
        // From "Age": past the separator, "Ana"
        let ana = (table as NSString).range(of: "Ana")
        expectEqual(MarkdownBlocks.nextCell(in: table, at: 10)?.selection, ana)
        // From "30", the last cell: a new empty row
        let last = (table as NSString).range(of: "30").location
        let edit = MarkdownBlocks.nextCell(in: table, at: last)!
        expectEqual(edit.text, "\n|  |  |")
        expectEqual(edit.range, NSRange(location: (table as NSString).length, length: 0))
        expectEqual(edit.selection, NSRange(location: (table as NSString).length + 3, length: 0))
        // An empty cell gets the caret after its first space
        let empty = "|  |  |"
        expectEqual(MarkdownBlocks.nextCell(in: empty, at: 0)?.selection, NSRange(location: 2, length: 0))
        expectEqual(MarkdownBlocks.nextCell(in: "• Not a table", at: 0), nil)
    },
    TestCase(name: "Tab after /table and from one selected cell to the next") {
        let picked = SlashCommand.table.apply(to: "/ta", removing: NSRange(location: 0, length: 3))
        let table = picked.text as NSString
        // /table leaves the first "Column" selected; the editor asks from the end of the selection
        let first = NSRange(location: picked.caret, length: picked.selectionLength)
        let second = MarkdownBlocks.nextCell(in: picked.text, at: NSMaxRange(first))!.selection
        expectEqual(table.substring(with: second), "Column")
        expectEqual(second.location, 11)
        // From the second header cell: past the separator, the first empty cell of the row
        let third = MarkdownBlocks.nextCell(in: picked.text, at: NSMaxRange(second))!.selection
        expectEqual(third, NSRange(location: table.range(of: "|  |").location + 2, length: 0))
    },
    TestCase(name: "Return before a list item's text opens a line above instead of a new item") {
        expectEqual(PageEditing.newline(in: "1. First", at: 0), nil)
        expectEqual(PageEditing.newline(in: "1. First", at: 2), nil)
        expectEqual(PageEditing.newline(in: ">Quoted", at: 0), nil)
        expectEqual(PageEditing.newline(in: "1. First", at: 8)?.text, "\n2. ")
        expectEqual(PageEditing.newline(in: ">Quoted", at: 7)?.text, "\n>")
        expectEqual(LineEditing.listTextStart(of: "  3. Third"), 5)
        expectEqual(LineEditing.listTextStart(of: ">Quoted"), 1)
        expectEqual(LineEditing.listTextStart(of: "• Task"), 2)
        expectEqual(LineEditing.listTextStart(of: "1. "), nil)
        expectEqual(LineEditing.listTextStart(of: ">"), nil)
    },
    TestCase(name: "monthly migration leaves quotes and numbered items where they are") {
        let source = ">• Not a task, a quote\n1. Not a task\n• Open task"
        let result = Migration.extractOpenTasks(from: source)
        expectEqual(result.carried, ["• Open task"])
        expect(result.updated.contains(">• Not a task, a quote"))
        expect(result.updated.contains("1. Not a task"))
    },
]
