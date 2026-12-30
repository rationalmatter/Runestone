@testable import Runestone
import XCTest

final class LineManagerTests: XCTestCase {
    func testLineLength() {
        let tree = DocumentLineTree(minimumValue: 0, rootValue: 0, rootData: .init(lineHeight: 0))
        let firstLine = tree.node(containingLocation: 0)
        firstLine?.data.totalLength = 6
        firstLine?.data.delimiterLength = 1
        XCTAssertEqual(firstLine?.data.length, 5)
        firstLine?.data.delimiterLength = 2
        XCTAssertEqual(firstLine?.data.length, 4)
    }

    // A line feed typed after a carriage return joins it into one line break, which removes the line in between.
    func testInsertingLineFeedAfterCarriageReturnJoinsThemIntoOneLineBreak() {
        let text = "a\r\rb"
        for location in 0 ... text.utf16.count {
            let textView = TextView()
            textView.setState(TextViewState(text: text, theme: MockTheme()))
            textView.selectedRange = NSRange(location: location, length: 0)
            textView.insertText("\n")
            assertLinesMatchText(in: textView, "Inserting a line feed at \(location)")
        }
    }

    func testInsertingTextStartingWithLineFeedAfterCarriageReturn() {
        let textView = TextView()
        textView.setState(TextViewState(text: "a\rb\rc", theme: MockTheme()))
        textView.replace(NSRange(location: 2, length: 0), withText: "\nx\ny")
        assertLinesMatchText(in: textView)
    }

    func testInsertingTextBeforeOtherLineBreaks() {
        for separator in ["\u{2028}", "\u{2029}", "\u{85}"] {
            for insertedText in ["x", "\n"] {
                let textView = TextView()
                textView.setState(TextViewState(text: "a\rb" + separator + "c", theme: MockTheme()))
                textView.replace(NSRange(location: 2, length: 0), withText: insertedText)
                assertLinesMatchText(in: textView, "Inserting \(insertedText.debugDescription) before \(separator.debugDescription)")
            }
        }
    }
}

private extension LineManagerTests {
    private func createLineManager(containing string: String) -> LineManager {
        let stringView = StringView(string: string)
        let lineManager = LineManager(stringView: stringView)
        lineManager.insert(string as NSString, at: 0)
        return lineManager
    }

    /// Compares the lines kept while editing with the lines of the same text read from scratch.
    private func assertLinesMatchText(in textView: TextView, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        guard let lineManager = textView.subviews.compactMap({ $0 as? TextInputView }).first?.lineManager else {
            return XCTFail("The text view has no line manager", file: file, line: line)
        }
        let expectedLineManager = LineManager(stringView: StringView(string: textView.text))
        expectedLineManager.rebuild()
        XCTAssertEqual(lineLengths(in: lineManager), lineLengths(in: expectedLineManager), message, file: file, line: line)
    }

    private func lineLengths(in lineManager: LineManager) -> [[Int]] {
        (0 ..< lineManager.lineCount).map { row in
            let data = lineManager.line(atRow: row).data
            return [data.totalLength, data.delimiterLength]
        }
    }
}
