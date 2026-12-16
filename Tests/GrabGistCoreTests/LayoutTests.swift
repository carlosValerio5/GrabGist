import CoreGraphics
import Testing
@testable import GrabGistCore

@Suite("Layout")
struct LayoutTests {
    @Test func ordersLinesTopToBottom() {
        let rows = LayoutAnalyzer.rows(from: [
            line("second", x: 0.1, top: 0.15),
            line("first", x: 0.1, top: 0.10),
        ])
        #expect(rows.map(\.cells) == [["first"], ["second"]])
    }

    @Test func mergesCloseFragmentsOnOneRow() {
        let rows = LayoutAnalyzer.rows(from: [
            line("world", x: 0.235, top: 0.10),
            line("Hello", x: 0.1, top: 0.10),
        ])
        #expect(rows.map(\.cells) == [["Hello world"]])
    }

    @Test func splitsDistantFragmentsIntoColumns() {
        let rows = LayoutAnalyzer.rows(from: [
            line("Name", x: 0.1, top: 0.10),
            line("Price", x: 0.6, top: 0.10),
        ])
        #expect(rows.map(\.cells) == [["Name", "Price"]])
    }

    @Test func marksParagraphGaps() {
        let rows = LayoutAnalyzer.rows(from: [
            line("Para one", x: 0.1, top: 0.10),
            line("still one", x: 0.1, top: 0.15),
            line("Para two", x: 0.1, top: 0.30),
        ])
        #expect(rows.map(\.startsParagraph) == [false, false, true])
    }

    @Test func measuresIndentationInCharacters() {
        // Each character is 0.02 wide, so 0.08 is four characters.
        let rows = LayoutAnalyzer.rows(from: [
            line("func a() {", x: 0.1, top: 0.10),
            line("return 1", x: 0.18, top: 0.15),
            line("}", x: 0.1, top: 0.20),
        ])
        #expect(rows.map(\.indent) == [0, 4, 0])
    }

    @Test func ignoresBlankLines() {
        #expect(LayoutAnalyzer.rows(from: [line("   ", x: 0.1, top: 0.1)]).isEmpty)
    }

    @Test func plainTextUsesTabsIndentationAndBlankLines() {
        let rows = [
            LayoutRow(cells: ["Title"]),
            LayoutRow(cells: ["Item", "Qty"], startsParagraph: true),
            LayoutRow(cells: ["code"], indent: 4),
        ]
        #expect(PlainTextRenderer.render(rows) == "Title\n\nItem\tQty\n    code")
    }

    @Test func markdownBuildsTablesFromAlignedColumns() {
        let rows = [
            LayoutRow(cells: ["Item", "Qty"]),
            LayoutRow(cells: ["Widget", "2"]),
            LayoutRow(cells: ["A|B", "1"]),
        ]
        #expect(MarkdownRenderer.render(rows) == """
        | Item | Qty |
        | --- | --- |
        | Widget | 2 |
        | A\\|B | 1 |
        """)
    }

    @Test func markdownNeedsTwoRowsForATable() {
        let rows = [LayoutRow(cells: ["Total", "9.99"]), LayoutRow(cells: ["Thanks"])]
        #expect(MarkdownRenderer.render(rows) == "Total 9.99\nThanks")
    }

    @Test func markdownTurnsBulletsIntoListItems() {
        let rows = [LayoutRow(cells: ["• Milk"]), LayoutRow(cells: ["◦ Eggs"]), LayoutRow(cells: ["-5 degrees"])]
        #expect(MarkdownRenderer.render(rows) == "- Milk\n- Eggs\n-5 degrees")
    }

    @Test func markdownSeparatesParagraphs() {
        let rows = [LayoutRow(cells: ["One"]), LayoutRow(cells: ["Two"], startsParagraph: true)]
        #expect(MarkdownRenderer.render(rows) == "One\n\nTwo")
    }
}
