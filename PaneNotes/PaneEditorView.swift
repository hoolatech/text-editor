import AppKit

/// One pane of the editor: a text view inside its own scroll view.
struct EditorPane {
    let scrollView: PaneScrollView
    let textView: NSTextView
}

/// A plain-text editor that can show its text in one pane or in two.
///
/// Every pane is a separate view onto the same text storage. Typing in one pane shows up
/// in the other straight away, while each pane keeps its own scroll position and selection.
final class PaneEditorView: NSView, NSTextViewDelegate, NSSplitViewDelegate {
    /// Called after the person changes the text, with the whole new text.
    var onTextChange: ((String) -> Void)?

    /// The text shared by every pane.
    let textStorage = NSTextStorage()

    private(set) var panes: [EditorPane] = []
    private(set) var split: EditorSplit = .single

    let splitView = PaneSplitView()
    private let editorUndoManager = UndoManager()

    /// The first pane's share of the space. A fresh split is half and half; after that the
    /// divider is the person's to drag, and it keeps its proportion when the window resizes.
    private var dividerRatio: CGFloat = 0.5
    private var appliedSplitLength: CGFloat = -1
    private var isPositioningDivider = false

    private var newPaneStartLocation: Int?
    private var wantsFocusInWindow = false

    /// Neither pane can be dragged narrower, or shorter, than this.
    static let minimumPaneLength: CGFloat = 80

    /// The size of the text, in points.
    private(set) var fontSize = CGFloat(EditorTextSize.standard)

    /// How all the text looks: one font, in the standard text colour.
    private var textAttributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor.textColor]
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.delegate = self
        splitView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(splitView)
        NSLayoutConstraint.activate([
            splitView.leadingAnchor.constraint(equalTo: leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: trailingAnchor),
            splitView.topAnchor.constraint(equalTo: topAnchor),
            splitView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        addPane()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PaneEditorView is created in code")
    }

    override var isOpaque: Bool {
        true
    }

    /// The text background behind everything, so the divider is drawn over the right colour.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        // The dirty rectangle can reach outside the view, so stay within its bounds.
        dirtyRect.intersection(bounds).fill()
    }

    // MARK: Text

    /// Replaces the whole text from outside the editor, for example when it first shows a note.
    /// Does nothing if the editor already holds this text.
    func setText(_ text: String) {
        guard textStorage.string != text else { return }
        // Never pull the text out from under an input method that is in the middle of a word.
        guard !panes.contains(where: { $0.textView.hasMarkedText() }) else { return }

        textStorage.setAttributedString(NSAttributedString(string: text, attributes: textAttributes))
        editorUndoManager.removeAllActions()
        for pane in panes {
            pane.textView.setSelectedRange(NSRange(location: 0, length: 0))
            pane.scrollView.scrollToTop()
        }
    }

    /// Changes the size of all the text. This is a matter of display, not an edit: the note
    /// is not reported as changed, and there is nothing to undo.
    func setFontSize(_ newSize: CGFloat) {
        guard newSize > 0, newSize != fontSize else { return }
        // Remember the place each pane is showing, to come back to it afterwards.
        let places = panes.map { firstVisibleCharacter(in: $0) }
        let wereAtTop = panes.map { $0.scrollView.isAtTop }
        fontSize = newSize

        let attributes = textAttributes
        let wholeText = NSRange(location: 0, length: textStorage.length)
        if wholeText.length > 0, let font = attributes[.font] {
            textStorage.addAttribute(.font, value: font, range: wholeText)
        }
        for (index, pane) in panes.enumerated() {
            pane.textView.typingAttributes = attributes
            pane.scrollView.fitTextView(afterRestyling: true)
            if wereAtTop[index] {
                pane.scrollView.scrollToTop()
            } else {
                scroll(pane, toShowCharacterAt: places[index])
            }
        }
    }

    // MARK: Panes

    /// Shows the text in one pane, or in two panes side by side or stacked.
    func setSplit(_ newSplit: EditorSplit) {
        guard newSplit != split else { return }
        split = newSplit

        if newSplit == .single {
            removeSecondPane()
            return
        }

        // Start every new arrangement half and half. Forgetting the last placement first
        // also keeps the resizes below from being taken for the person dragging the divider.
        dividerRatio = 0.5
        appliedSplitLength = -1

        // A vertical divider puts the panes side by side.
        splitView.isVertical = (newSplit == .sideBySide)
        if panes.count == 1 {
            newPaneStartLocation = firstVisibleCharacter(in: panes[0])
            addPane()
        }
        splitView.adjustSubviews()
        needsLayout = true
    }

    /// Adds a pane that is one more view onto `textStorage`.
    ///
    /// The text storage owns each pane's layout manager, which owns its text container,
    /// so the storage is the single owner of all the text machinery.
    @discardableResult
    private func addPane() -> EditorPane {
        // The scroll view and text view start at a matching, nominal size. The split view
        // gives the scroll view its real size, and the text view's width follows it.
        let scrollView = PaneScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        let contentSize = scrollView.contentSize

        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let container = NSTextContainer(
            size: NSSize(width: contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        )
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let textView = NSTextView(frame: NSRect(origin: .zero, size: contentSize), textContainer: container)
        textView.delegate = self
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.typingAttributes = textAttributes
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 8, height: 10)
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        scrollView.documentView = textView

        let pane = EditorPane(scrollView: scrollView, textView: textView)
        panes.append(pane)
        splitView.addArrangedSubview(scrollView)
        return pane
    }

    private func removeSecondPane() {
        newPaneStartLocation = nil
        guard panes.count > 1 else { return }

        let pane = panes.removeLast()
        if let window, window.firstResponder === pane.textView {
            window.makeFirstResponder(panes[0].textView)
        }
        pane.scrollView.removeFromSuperview()
        if let layoutManager = pane.textView.layoutManager {
            textStorage.removeLayoutManager(layoutManager)
        }
        needsLayout = true
    }

    /// The space the two panes share, along the direction they are arranged in.
    private var splitLength: CGFloat {
        let total = splitView.isVertical ? splitView.bounds.width : splitView.bounds.height
        return total - splitView.dividerThickness
    }

    override func layout() {
        super.layout()
        guard panes.count == 2 else { return }
        let length = splitLength
        guard length > 0, length != appliedSplitLength else { return }
        appliedSplitLength = length

        isPositioningDivider = true
        splitView.layoutSubtreeIfNeeded()
        splitView.setPosition((length * dividerRatio).rounded(), ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        isPositioningDivider = false

        // A new pane starts out showing the same place as the first one.
        if let location = newPaneStartLocation {
            newPaneStartLocation = nil
            scroll(panes[1], toShowCharacterAt: location)
        }
    }

    /// The first character of the text that a pane has in view. A line that only just
    /// peeks in at the top does not count.
    func firstVisibleCharacter(in pane: EditorPane) -> Int {
        guard let layoutManager = pane.textView.layoutManager,
              let container = pane.textView.textContainer else { return 0 }
        // Before the editor has a size, nothing is in view.
        var visibleRect = pane.textView.visibleRect
        guard !visibleRect.isEmpty else { return 0 }

        let origin = pane.textView.textContainerOrigin
        let sliver = min(4, visibleRect.height / 2)
        visibleRect = visibleRect.offsetBy(dx: -origin.x, dy: sliver - origin.y)
        visibleRect.size.height -= sliver
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: container)
        return layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil).location
    }

    /// Scrolls a pane so the line holding the character at `location` is at its top.
    private func scroll(_ pane: EditorPane, toShowCharacterAt location: Int) {
        guard location > 0,
              let layoutManager = pane.textView.layoutManager,
              let container = pane.textView.textContainer else { return }
        // Lay out the whole text first, so the pane is tall enough to scroll that far.
        layoutManager.ensureLayout(for: container)
        let length = textStorage.length
        let start = min(location, length)
        let characterRange = NSRange(location: start, length: start < length ? 1 : 0)
        let glyphRange = layoutManager.glyphRange(forCharacterRange: characterRange, actualCharacterRange: nil)
        let lineRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
        let lineTop = lineRect.minY + pane.textView.textContainerOrigin.y
        pane.textView.scroll(NSPoint(x: 0, y: max(0, lineTop)))
    }

    // MARK: NSSplitViewDelegate

    /// Remembers where the person dragged the divider to, as a share of the space.
    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard !isPositioningDivider, panes.count == 2,
              notification.userInfo?["NSSplitViewDividerIndex"] != nil else { return }
        let length = splitLength
        // The split view also reports the resizes it makes on its own, when the editor changes
        // size. Only a resize at the size the divider was last placed for is the person's drag.
        guard length > 0, length == appliedSplitLength else { return }
        let firstFrame = panes[0].scrollView.frame
        let firstLength = splitView.isVertical ? firstFrame.width : firstFrame.height
        dividerRatio = min(max(firstLength / length, 0), 1)
    }

    /// Keeps the divider far enough from both edges that neither pane disappears.
    func splitView(
        _ splitView: NSSplitView,
        constrainSplitPosition proposedPosition: CGFloat,
        ofSubviewAt dividerIndex: Int
    ) -> CGFloat {
        let length = splitLength
        // In an editor too small for two panes of the minimum size, they share what there is.
        let limit = min(Self.minimumPaneLength, (length / 2).rounded(.down))
        guard limit > 0 else { return proposedPosition }
        return min(max(proposedPosition, limit), length - limit)
    }

    // MARK: Focus

    /// Puts the insertion point in the first pane, as soon as the editor is in a window.
    func focus() {
        if let window {
            window.makeFirstResponder(panes[0].textView)
        } else {
            wantsFocusInWindow = true
        }
    }

    /// Moves the insertion point to the other pane. With one pane, or when the insertion
    /// point is somewhere else in the window, it goes to the first pane.
    func switchPane() {
        guard let window else { return }
        let current = panes.firstIndex { $0.textView === window.firstResponder }
        let next = current.map { ($0 + 1) % panes.count } ?? 0
        window.makeFirstResponder(panes[next].textView)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard wantsFocusInWindow, window != nil else { return }
        wantsFocusInWindow = false
        // Wait a beat, because SwiftUI is still putting the view in place.
        Task { @MainActor [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self.panes[0].textView)
        }
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        onTextChange?(textStorage.string)
    }

    /// One undo history for the whole editor, so undo works the same from either pane.
    func undoManager(for view: NSTextView) -> UndoManager? {
        editorUndoManager
    }
}

/// A split view whose thin divider is easy to see between two panes of text.
final class PaneSplitView: NSSplitView {
    override var dividerColor: NSColor {
        .tertiaryLabelColor
    }

    /// NSSplitView's own drawing leaves a thin divider blank, whatever dividerColor says,
    /// so fill it here.
    override func drawDivider(in rect: NSRect) {
        dividerColor.setFill()
        rect.fill()
    }
}

/// A scroll view that keeps its text view the right height: as tall as the visible area
/// for a short note, and as tall as the text for a long one.
final class PaneScrollView: NSScrollView {
    /// Where the pane is scrolled to when it shows the very start of the text.
    private var topOffset: CGFloat {
        -contentView.contentInsets.top
    }

    /// True when the pane shows the very start of the text.
    var isAtTop: Bool {
        contentView.bounds.origin.y <= topOffset
    }

    /// Shows the very start of the text.
    func scrollToTop() {
        let top = topOffset
        guard contentView.bounds.origin.y != top else { return }
        contentView.scroll(to: NSPoint(x: contentView.bounds.origin.x, y: top))
        reflectScrolledClipView(contentView)
    }

    override func tile() {
        // When a pane changes size, the text view scrolls its insertion point into view.
        // While the pane is still tiny, or while the text rewraps, an insertion point on the
        // first line counts as out of view, and the pane ends up scrolled down by the text
        // view's top inset. So a pane that was at the very top stays there.
        let wasAtTop = isAtTop
        super.tile()
        fitTextView()
        if wasAtTop {
            scrollToTop()
        }
    }

    /// Makes the text view the right height for the visible area and the text.
    /// - Parameter afterRestyling: True when all the text has just changed size, so its
    ///   height has to be worked out again from the start.
    func fitTextView(afterRestyling: Bool = false) {
        guard let textView = documentView as? NSTextView else { return }
        let height = contentSize.height

        // Never shorter than the visible area, so a click below a short note lands in the text view.
        if textView.minSize.height != height {
            textView.minSize = NSSize(width: textView.minSize.width, height: height)
        }

        guard let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }
        let insets = 2 * textView.textContainerInset.height

        if !afterRestyling {
            // A lower minimum does not shrink the text view by itself, so after a pane gets
            // shorter a short note would scroll. Shrink it here. (sizeToFit() does not shrink
            // it either, and calling it for a long note makes the pane jump.)
            guard textView.frame.height > height else { return }

            // A long note's text view is already as tall as the text laid out so far. Leave it
            // alone, which also avoids forcing the layout of a long text on every pass.
            let laidOutHeight = layoutManager.usedRect(for: container).height + insets
            guard textView.frame.height > laidOutHeight + 2 else { return }
        }

        layoutManager.ensureLayout(for: container)
        let textHeight = (layoutManager.usedRect(for: container).height + insets).rounded(.up)
        let fittingHeight = max(height, textHeight)
        let isTooTall = textView.frame.height > fittingHeight
        let isTooShort = afterRestyling && textView.frame.height < fittingHeight
        if isTooTall || isTooShort {
            textView.setFrameSize(NSSize(width: textView.frame.width, height: fittingHeight))
        }
    }
}
