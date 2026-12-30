@testable import Runestone
import TestTreeSitterLanguages
import XCTest

// Tree-sitter only counts line feeds as line breaks. The text view also breaks lines at the separators below, so the two number the
// lines of a text containing any of them differently.
final class TreeSitterLineBreakTests: XCTestCase {
    private let separators = ["\u{2028}", "\u{2029}", "\u{85}", "\r"]

    func testDeletingBackwardInTextWithOtherLineBreaks() {
        for separator in separators {
            let textView = makeTextView(text: separator + "a:r i n def")
            // UIKit selects the character before the caret and then deletes backward.
            textView.selectedRange = NSRange(location: 4, length: 1)
            textView.deleteBackward()
            XCTAssertEqual(textView.text, separator + "a:ri n def")
        }
    }

    func testLinesTurnedIntoStringAreMarkedEdited() {
        for separator in separators + ["\n", "\r\n"] {
            // Opens a string that runs to the quotes on the fourth line. Tree-sitter reports the change up to the start of the fifth.
            let rows = editedRows(inserting: "\"\"\"", separator: separator)
            XCTAssertEqual(rows, [1, 2, 3, 4], "Separated by \(separator.debugDescription)")
        }
    }

    func testOnlyTheLineWithTheEditIsMarkedEdited() {
        for separator in separators + ["\n", "\r\n"] {
            let rows = editedRows(inserting: " ", separator: separator)
            XCTAssertTrue(rows.allSatisfy { $0 == 1 }, "Separated by \(separator.debugDescription): \(rows)")
        }
    }
}

private final class TextProvider: TreeSitterLanguageModeDelegate {
    private let stringView: StringView

    init(stringView: StringView) {
        self.stringView = stringView
    }

    func treeSitterLanguageMode(_ languageMode: TreeSitterInternalLanguageMode, bytesAt byteIndex: ByteCount) -> TreeSitterTextProviderResult? {
        guard byteIndex < stringView.string.byteCount,
              let result = stringView.bytes(in: ByteRange(from: byteIndex, to: stringView.string.byteCount)) else {
            return nil
        }
        return TreeSitterTextProviderResult(bytes: result.bytes, length: UInt32(result.length.value))
    }
}

private extension TreeSitterLineBreakTests {
    /// The rows the highlighter marks edited when `insertedText` is typed at the start of the second line.
    private func editedRows(inserting insertedText: String, separator: String) -> [Int] {
        let text = "a = 1" + separator + "b = 2" + separator + "c = 3\nd = 4\"\"\"\ne = 5"
        let stringView = StringView(string: text)
        let lineManager = LineManager(stringView: stringView)
        lineManager.rebuild()
        let language = TreeSitterLanguage(tree_sitter_python())
        let languageMode = TreeSitterInternalLanguageMode(
            language: language.internalLanguage,
            languageProvider: nil,
            stringView: stringView,
            lineManager: lineManager)
        // The language mode keeps its delegate weakly and reads the edited text through it.
        let textProvider = TextProvider(stringView: stringView)
        languageMode.delegate = textProvider
        languageMode.parse(text as NSString)
        let editHelper = TextEditHelper(stringView: stringView, lineManager: lineManager, lineEndings: .lf)
        let range = NSRange(location: 5 + separator.utf16.count, length: 0)
        let result = editHelper.replaceText(in: range, with: insertedText)
        return withExtendedLifetime(textProvider) {
            languageMode.textDidChange(result.textChange).editedLines.map(\.index).sorted()
        }
    }

    private func makeTextView(text: String) -> TextView {
        let query = TreeSitterLanguage.Query(string: "(string) @string")
        let language = TreeSitterLanguage(tree_sitter_python(), highlightsQuery: query)
        let textView = TextView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        textView.setState(TextViewState(text: text, theme: MockTheme(), language: language))
        return textView
    }
}
