import CoreText
@testable import Runestone
import UIKit
import XCTest

final class LineIndentationTests: XCTestCase {
    private let bitmapWidth = 400

    func testDisabledByDefaultAndSwitchingStylesPreservesLayoutAndText() throws {
        let source = "    if active:\n        move(actor, speed, distance, friction, time)\n\n        draw()"
        let view = makeView(source, width: 175)
        XCTAssertFalse(view.showLeadingWhitespace)
        XCTAssertTrue(view.indentationGuideColors.isEmpty)
        view.selectedRange = NSRange(location: 7, length: 26)
        let selection = view.selectedRange
        let rects = view.selectionRects(for: try XCTUnwrap(view.selectedTextRange)).map(\.rect)
        let size = view.contentSize
        let before = try fragments(view).map(bitmap)
        let positions = (0 ... source.utf16.count).compactMap { view.position(from: view.beginningOfDocument, offset: $0) }
        let carets = positions.map { view.caretRect(for: $0) }
        XCTAssertGreaterThan(before.count, 4)
        for palette: [UIColor] in [[.red], [.red, .blue], []] {
            view.indentationGuideColors = palette
            view.showLeadingWhitespace = !palette.isEmpty
            view.layoutIfNeeded()
            XCTAssertEqual(view.contentSize, size)
            XCTAssertEqual(view.text, source)
            XCTAssertEqual(view.selectedRange, selection)
            XCTAssertEqual(view.selectionRects(for: try XCTUnwrap(view.selectedTextRange)).map(\.rect), rects)
            XCTAssertEqual(positions.map { view.caretRect(for: $0) }, carets)
            let after = try fragments(view).map(bitmap)
            XCTAssertEqual(after.count, before.count)
            XCTAssertEqual(after == before, palette.isEmpty)
        }
    }

    func testMixedTabsAdvanceToTheNextStopAndOnlyCompleteLevelsGetGuides() throws {
        let view = makeView("  \t    \t  a b\tc")
        view.showLeadingWhitespace = true
        view.indentationGuideColors = [.red, .blue]
        let fragment = try XCTUnwrap(fragments(view).first)
        let metrics = try indentation(fragment)
        XCTAssertEqual(metrics.whitespace, [.space, .space, .tab, .space, .space, .space, .space, .tab, .space, .space])
        let line = try XCTUnwrap(fragment.renderer).lineFragment.line
        let tabWidth = CTLineGetOffsetForStringIndex(line, 3, nil)
        XCTAssertEqual(metrics.guideOffsets, [0, tabWidth, tabWidth * 2])
        let pixels = try bitmap(fragment)
        for (level, offset) in metrics.guideOffsets.enumerated() {
            let x = Int(offset.rounded())
            // Sample inside the row. Its final pixel can be partially covered at a fractional line height.
            XCTAssertEqual(pixels[4 * (bitmapWidth + x) + (level.isMultiple(of: 2) ? 0 : 2)], 255)
        }
        view.indentStrategy = .space(length: 2)
        view.layoutIfNeeded()
        XCTAssertEqual(try indentation(XCTUnwrap(fragments(view).first)).guideOffsets.count, 6)
    }

    func testLeadingOnlyLeavesEveryOtherCharacterAndEveryContinuationAlone() throws {
        let view = makeView("   \tname = 'A 👩🏽‍💻 and another word'   \nalpha beta\t \n\u{00a0}   x", width: 165)
        let views = fragments(view)
        XCTAssertGreaterThan(views.count, 3)
        let before = try views.map(bitmap)
        view.showLeadingWhitespace = true
        let leading = try views.map(bitmap)
        XCTAssertNotEqual(before[0], leading[0])
        XCTAssertEqual(try indentation(views[0]).whitespace, [.space, .space, .space, .tab])
        XCTAssertEqual(before.dropFirst(), leading.dropFirst())
        view.indentationGuideColors = [.red]
        XCTAssertEqual(try views.dropFirst().map(bitmap), Array(before.dropFirst()))
        view.showSpaces = true
        view.showTabs = true
        view.showLineBreaks = true
        view.layoutIfNeeded()
        let combined = try fragments(view).map(bitmap)
        view.showLeadingWhitespace = false
        XCTAssertEqual(try fragments(view).map(bitmap), combined, "Don't draw a marker twice")
    }

    func testEmptyLinesBridgeOnlySharedLevelsAndRedrawOnNeighbourEdit() throws {
        let view = makeView("\n            a\n\n\n        b\n\nc\n\n")
        view.indentationGuideColors = [.red, .blue]
        view.showLeadingWhitespace = true
        let rows = fragments(view)
        XCTAssertGreaterThanOrEqual(rows.count, 8)
        guard rows.count >= 8 else {
            return
        }
        let expected = try indentation(rows[4]).guideOffsets
        XCTAssertEqual(expected.count, 2)
        for index in [0, 5, 7] {
            XCTAssertTrue(try indentation(rows[index]).guideOffsets.isEmpty)
        }
        for index in [2, 3] {
            let bridge = try indentation(rows[index])
            XCTAssertTrue(bridge.whitespace.isEmpty)
            XCTAssertEqual(bridge.guideOffsets.map { $0.rounded() }, expected.map { $0.rounded() })
            rows[index].layer.displayIfNeeded()
        }
        let location = (view.text as NSString).range(of: "        b").location
        view.replace(NSRange(location: location, length: 4), withText: "")
        view.layoutIfNeeded()
        for index in [2, 3] {
            let empty = fragments(view)[index]
            XCTAssertTrue(empty.layer.needsDisplay())
            XCTAssertEqual(try indentation(empty).guideOffsets, [0])
        }
    }

    func testWrapAndUnwrapDoNotDecorateContinuationText() throws {
        let view = makeView("        " + String(repeating: "long    string   ", count: 6), width: 140)
        view.indentationGuideColors = [.red]
        view.showLeadingWhitespace = true
        let rows = fragments(view)
        XCTAssertGreaterThan(rows.count, 1)
        XCTAssertEqual(try indentation(XCTUnwrap(rows.first)).guideOffsets.count, 2)
        for row in rows.dropFirst() {
            let metrics = try indentation(row)
            XCTAssertTrue(metrics.guideOffsets.isEmpty)
            XCTAssertTrue(metrics.whitespace.isEmpty)
        }
        view.isLineWrappingEnabled = false
        view.layoutIfNeeded()
        XCTAssertEqual(fragments(view).count, 1)
        XCTAssertEqual(try indentation(XCTUnwrap(fragments(view).first)).guideOffsets.count, 2)
    }

    func testTypingInCodeDoesNotRepaintAdjacentBlankRows() throws {
        let view = makeView("    before\n\n\n    after")
        view.indentationGuideColors = [.red]
        let blank = fragments(view)[1]
        blank.layer.displayIfNeeded()
        XCTAssertFalse(blank.layer.needsDisplay())
        let location = (view.text as NSString).range(of: "fore").location
        view.replace(NSRange(location: location, length: 0), withText: "x")
        view.layoutIfNeeded()
        XCTAssertFalse(blank.layer.needsDisplay())
    }

    func testGuidesStayOnTheSameGridAcrossTabsSpacesAndWrapping() throws {
        let view = makeView("\t\tshort\n\n        " + String(repeating: "long text ", count: 4) + "\n        end", width: 180)
        view.indentationGuideColors = [.red, .blue]
        for kern in [CGFloat(0.3), 0.6] {
            view.kern = kern
            view.layoutIfNeeded()
            let rows = fragments(view)
            XCTAssertGreaterThan(rows.count, 4)
            let starts = rows.filter { $0.renderer?.lineFragment.index == 0 }
            let expected = try indentation(XCTUnwrap(starts.first)).guideOffsets
            XCTAssertEqual(expected.count, 2)
            XCTAssertEqual(try starts.map { try indentation($0).guideOffsets }, Array(repeating: expected, count: 4))
        }
    }

    func testLeadingMarkersRespectCustomSymbolsAndDontTintText() throws {
        let view = makeView(" \ta = 1")
        let row = try XCTUnwrap(fragments(view).first)
        let original = try bitmap(row)
        view.showLeadingWhitespace = true
        let both = try bitmap(row)
        view.tabSymbol = ""
        let spaces = try bitmap(row)
        XCTAssertNotEqual(both, spaces)
        XCTAssertNotEqual(spaces, original)
        view.spaceSymbol = ""
        XCTAssertEqual(try bitmap(row), original)
    }

    func testEmptyLineBridgeBoundAndCRLF() throws {
        let gap = LineIndentation.maximumGap
        let view = makeView("\t\ta\r\n" + String(repeating: "\r\n", count: gap) + "\t\tb")
        view.indentStrategy = .tab(length: 4)
        view.indentationGuideColors = [.red]
        view.layoutIfNeeded()
        let rows = fragments(view)
        let expected = try indentation(XCTUnwrap(rows.first)).guideOffsets
        XCTAssertEqual(expected.count, 2)
        XCTAssertEqual(try indentation(rows[1]).guideOffsets, expected)
        view.replace(NSRange(location: 5, length: 0), withText: "\r\n")
        view.layoutIfNeeded()
        XCTAssertTrue(try indentation(fragments(view)[1]).guideOffsets.isEmpty)
    }
}

// MARK: - Changes to layout and viewport

extension LineIndentationTests {
    func testChangingTabWidthUpdatesExistingAndBlankRows() throws {
        let view = makeView("\t\ta\n\n\t\tb")
        view.indentationGuideColors = [.red]
        let original = try indentation(XCTUnwrap(fragments(view).first)).guideOffsets
        view.indentStrategy = .tab(length: 2)
        view.layoutIfNeeded()
        let updated = try fragments(view).map { try indentation($0).guideOffsets }
        let first = try XCTUnwrap(updated.first)
        XCTAssertEqual(first.count, 2)
        XCTAssertLessThan(try XCTUnwrap(first.last), try XCTUnwrap(original.last))
        XCTAssertEqual(updated, [first, first, first])
    }

    func testChangingTheFontUpdatesTheGridOnExistingLines() throws {
        let view = makeView("\t\ta\n\n        b")
        view.indentationGuideColors = [.red]
        let original = try indentation(XCTUnwrap(fragments(view).first)).guideSpacing
        let larger = MockTheme()
        larger.font = .monospacedSystemFont(ofSize: 28, weight: .regular)
        view.theme = larger
        view.layoutIfNeeded()
        let newSpacing = TabWidthMeasurer.tabWidth(tabLength: 4, font: larger.font)
        XCTAssertGreaterThan(newSpacing, original)
        XCTAssertEqual(try fragments(view).map { try indentation($0).guideOffsets }, Array(repeating: [0, newSpacing], count: 3))
    }

    func testWrappedIndentWithWideSpacingUsesTheSameGuideGridAsTheGap() throws {
        let view = makeView("        a\n\n        b", width: 80)
        view.indentationGuideColors = [.red]
        view.showLeadingWhitespace = true
        view.kern = 5
        view.layoutIfNeeded()
        let starts = fragments(view).filter { $0.renderer?.lineFragment.index == 0 }
        let row = try XCTUnwrap(starts.first)
        let visible = try XCTUnwrap(row.renderer).lineFragment.visibleRange.length
        XCTAssertLessThan(visible, 8)
        XCTAssertEqual(try indentation(row).whitespace.count, visible)
        let levels = try starts.map { try indentation($0).guideCount }
        XCTAssertEqual(levels, [2, 2, 2])
    }

    func testEmptyRowsDoNotInventIndentationWhenTheIndentItselfWraps() throws {
        let view = makeView("        a\n\n        b", width: 55)
        view.indentationGuideColors = [.red]
        let starts = fragments(view).filter { $0.renderer?.lineFragment.index == 0 }
        let offsets = try starts.map { try indentation($0).guideOffsets }
        XCTAssertEqual(offsets.count, 3)
        let first = try XCTUnwrap(offsets.first)
        XCTAssertLessThan(first.count, 2)
        XCTAssertEqual(offsets, [first, first, first])
    }

    func testTogglingWhileScrolledRedrawsVisibleRowsWithoutRetypesettingThem() throws {
        let view = makeView(String(repeating: "    if ok:\n        go()\n\n        stop()\n", count: 250))
        let top = try fragments(view).map(bitmap)
        view.contentOffset.y = 3_000
        view.layoutIfNeeded()
        let visible = fragments(view)
        let first = try XCTUnwrap(visible.first)
        let original = try XCTUnwrap(first.renderer?.lineFragment)
        visible.forEach { $0.layer.displayIfNeeded() }
        view.indentationGuideColors = [.red]
        XCTAssertTrue(visible.allSatisfy { $0.layer.needsDisplay() })
        view.layoutIfNeeded()
        XCTAssertTrue(first.renderer?.lineFragment === original)
        view.contentOffset.y = 0
        view.layoutIfNeeded()
        XCTAssertNotEqual(try fragments(view).map(bitmap), top)
        view.indentationGuideColors = []
        XCTAssertEqual(try fragments(view).map(bitmap), top)
    }

    func testLongUnbridgedGapsReuseTheInspectedSpan() throws {
        let view = makeView("    first\n" + String(repeating: "\n", count: 1_000) + "    last")
        view.indentationGuideColors = [.red]
        view.contentOffset.y = view.contentSize.height / 2
        view.layoutIfNeeded()
        let rows = fragments(view)
        let first = try XCTUnwrap(rows.first)
        XCTAssertEqual(try indentation(first).guideCount, 0)
        let config = try XCTUnwrap(first.renderer).invisibleCharacterConfiguration
        let span = try XCTUnwrap(config.lastIndentationGap).rows
        XCTAssertLessThanOrEqual(span.count, LineIndentation.maximumGap * 2 + 1)
        for row in rows.dropFirst() {
            XCTAssertEqual(try indentation(row).guideCount, 0)
            XCTAssertEqual(config.lastIndentationGap?.rows, span)
        }
    }

    func testHorizontalSafeAreaChangeRedrawsRetainedGuides() throws {
        let view = makeView(String(repeating: "                x\n", count: 80), width: 180)
        view.indentationGuideColors = [.red]
        let first = try XCTUnwrap(fragments(view).first)
        let previous = try indentation(first).guideCount
        first.layer.displayIfNeeded()
        XCTAssertFalse(first.layer.needsDisplay())
        let input = try XCTUnwrap(view.subviews.compactMap { $0 as? TextInputView }.first)
        input.scrollViewSafeAreaInsets.right = 80
        view.contentOffset.y += 4
        view.layoutIfNeeded()
        XCTAssertTrue(fragments(view).first === first)
        XCTAssertLessThan(try indentation(first).guideCount, previous)
        XCTAssertTrue(first.layer.needsDisplay())
    }

    func testJumpingIntoAGapBeforeEitherBoundaryIsVisible() throws {
        let padding = String(repeating: "x\n", count: 100)
        let view = makeView(padding + "        a\n" + String(repeating: "\n", count: 40) + "        b\n" + padding)
        view.indentationGuideColors = [.red]
        view.frame.size.height = 100
        view.layoutIfNeeded()
        let step = view.contentSize.height / 243
        view.contentOffset.y = step * 116
        view.layoutIfNeeded()
        let gap = fragments(view)
        XCTAssertGreaterThan(gap.count, 2)
        let direct = try gap.map { try indentation($0).guideOffsets }
        XCTAssertTrue(direct.allSatisfy { $0.count == 2 })
        view.contentOffset.y = step * 99
        view.layoutIfNeeded()
        view.contentOffset.y = step * 116
        view.layoutIfNeeded()
        let revisited = try fragments(view).map { try indentation($0).guideOffsets }
        XCTAssertEqual(direct, revisited)
    }
}

private extension LineIndentationTests {
    func makeView(_ text: String, width: CGFloat = 350) -> TextView {
        let view = TextView(frame: CGRect(x: 0, y: 0, width: width, height: 600))
        view.indentStrategy = .space(length: 4)
        view.kern = 0.3
        view.lineHeightMultiplier = 1.3
        view.text = text
        view.layoutIfNeeded()
        return view
    }

    func fragments(_ view: UIView) -> [LineFragmentView] {
        if let fragment = view as? LineFragmentView, fragment.renderer != nil {
            return [fragment]
        }
        return view.subviews.flatMap(fragments).sorted { $0.frame.minY < $1.frame.minY }
    }

    func indentation(_ fragment: LineFragmentView) throws -> LineIndentation {
        let renderer = try XCTUnwrap(fragment.renderer)
        return try XCTUnwrap(renderer.delegate?.indentation(in: renderer))
    }

    func bitmap(_ view: LineFragmentView) throws -> Data {
        let renderer = try XCTUnwrap(view.renderer)
        let width = bitmapWidth
        let height = Int(ceil(renderer.lineFragment.scaledSize.height))
        var data = Data(count: width * height * 4)
        try data.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            UIGraphicsPushContext(context)
            renderer.draw(to: context, inCanvasOfSize: view.bounds.size)
            UIGraphicsPopContext()
        }
        return data
    }
}

private extension LineIndentation {
    var guideOffsets: [CGFloat] {
        (0 ..< guideCount).map { CGFloat($0) * guideSpacing }
    }
}
