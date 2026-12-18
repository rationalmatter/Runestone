import UIKit

/// Display-only indentation for the first fragment of a source line. The guides
/// share the editor's tab stops, so kerning and syntax fonts don't bend them.
/// Individual markers use the actual glyph positions in the renderer.
struct LineIndentation {
    // Bound both drawing and invalidation even in documents with thousands of newlines.
    static let maximumGap = 64

    enum Character: unichar {
        case tab = 9
        case space = 32
    }

    struct Gap {
        let rows: Range<Int>
        let depth: Int
    }

    private(set) var whitespace: [Character] = []
    private(set) var guideCount = 0
    let guideSpacing: CGFloat

    init(controller: LineController, fragment: LineFragment, text: NSString, configuration: InvisibleCharacterConfiguration) {
        guideSpacing = controller.tabWidth
        guard fragment.index == 0 else {
            return
        }

        let line = controller.line
        let guides = !configuration.indentationGuideColors.isEmpty && guideSpacing > 0
        let available = guides ? max(0, controller.constrainingWidth / guideSpacing) : 0
        let limit = Int(min(CGFloat(text.length), available))
        let scanner = IndentationScanner(text: text, tabLength: max(1, configuration.tabLength))
        if line.data.length == 0 {
            guard limit > 0 else {
                return
            }
            let row = line.index
            if let gap = configuration.lastIndentationGap, gap.rows.contains(row) {
                guideCount = gap.depth
            } else {
                let gap = scanner.gap(around: line, row: row, limit: limit)
                configuration.lastIndentationGap = gap
                guideCount = gap.depth
            }
        } else {
            // A wrap can hide part of the indent. Count logical levels on the
            // same grid as adjacent gaps, but only mark actually displayed glyphs.
            let visible = configuration.showLeadingWhitespace ? fragment.visibleRange.length : 0
            guideCount = scanner.depth(of: line, limit: limit, markerLength: visible) { character in
                whitespace.append(character)
            }
        }
    }
}

private struct IndentationScanner {
    let text: NSString
    let tabLength: Int

    // Count complete indentation units. A tab advances to the next stop, even
    // after a partial run of spaces. Only visit the leading ASCII whitespace.
    func depth(of line: DocumentLineNode, limit: Int, markerLength: Int = 0,
               visit: (LineIndentation.Character) -> Void = { _ in }) -> Int {
        var index = line.location
        let end = min(index + line.data.length, text.length)
        let markerEnd = index + markerLength
        var start = index
        var depth = 0
        while index < end, depth < limit || index < markerEnd,
              let character = LineIndentation.Character(rawValue: text.character(at: index)) {
            if index < markerEnd {
                visit(character)
            }
            index += 1
            if character == .tab || index - start == tabLength {
                depth += 1
                start = index
            }
        }
        return min(depth, limit)
    }

    // Only bridge levels shared by both neighbors. Bound the source reads by
    // the number of columns that fit, even if neither neighbor is on screen.
    func gap(around line: DocumentLineNode, row: Int, limit: Int) -> LineIndentation.Gap {
        var before = line
        var after = line
        var first = row
        var last = row
        let count = line.tree.nodeTotalCount
        while before.data.length == 0, first > 0, row - first < LineIndentation.maximumGap {
            before = before.previous
            first -= 1
        }
        while after.data.length == 0, last + 1 < count, last - row < LineIndentation.maximumGap {
            after = after.next
            last += 1
        }
        // Cache the inspected span even when it is unbounded or too long to
        // bridge. Drawing the next empty row then needs no more tree walks.
        let lowerBound = before.data.length == 0 ? first : first + 1
        let upperBound = after.data.length == 0 ? last + 1 : last
        let rows = lowerBound ..< upperBound
        guard before.data.length > 0, after.data.length > 0, rows.count <= LineIndentation.maximumGap else {
            return LineIndentation.Gap(rows: rows, depth: 0)
        }
        let upper = depth(of: before, limit: limit)
        let shared = depth(of: after, limit: upper)
        return LineIndentation.Gap(rows: rows, depth: shared)
    }
}
