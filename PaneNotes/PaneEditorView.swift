import AppKit

/// One pane of the editor: a text view inside its own scroll view.
struct EditorPane {
    let scrollView: NSScrollView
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

    private let splitView = NSSplitView()
    private let editorUndoManager = UndoManager()

    /// The first pane's share of the space. A fresh split is half and half; after that the
    /// divider is the person's to drag, and it keeps its proportion when the window resizes.
    private var dividerRatio: CGFloat = 0.5
    private var appliedSplitLength: CGFloat = -1
    private var isPositioningDivider = false

    private var newPaneStartLocation: Int?
    private var wantsFocusInWindow = false

    static let font = NSFont.systemFont(ofSize: 14)

    static var textAttributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: NSColor.textColor]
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

    // MARK: Text

    /// Replaces the whole text from outside the editor, for example when it first shows a note.
    /// Does nothing if the editor already holds this text.
    func setText(_ text: String) {
        guard textStorage.string != text else { return }
        // Never pull the text out from under an input method that is in the middle of a word.
        guard !panes.contains(where: { $0.textView.hasMarkedText() }) else { return }

        textStorage.setAttributedString(NSAttributedString(string: text, attributes: Self.textAttributes))
        editorUndoManager.removeAllActions()
        for pane in panes {
            pane.textView.setSelectedRange(NSRange(location: 0, length: 0))
            pane.textView.scroll(NSPoint.zero)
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

        // A vertical divider puts the panes side by side.
        splitView.isVertical = (newSplit == .sideBySide)
        if panes.count == 1 {
            newPaneStartLocation = firstVisibleCharacter(in: panes[0])
            addPane()
        }
        splitView.adjustSubviews()

        // Start every new arrangement half and half.
        dividerRatio = 0.5
        appliedSplitLength = -1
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
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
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
        textView.typingAttributes = Self.textAttributes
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

    private func firstVisibleCharacter(in pane: EditorPane) -> Int {
        guard let layoutManager = pane.textView.layoutManager,
              let container = pane.textView.textContainer else { return 0 }
        let origin = pane.textView.textContainerOrigin
        let visibleRect = pane.textView.visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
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
        pane.textView.scroll(NSPoint(x: 0, y: max(0, lineRect.minY)))
    }

    // MARK: NSSplitViewDelegate

    /// Remembers where the person dragged the divider to, as a share of the space.
    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard !isPositioningDivider, panes.count == 2,
              notification.userInfo?["NSSplitViewDividerIndex"] != nil else { return }
        let length = splitLength
        guard length > 0 else { return }
        let firstFrame = panes[0].scrollView.frame
        let firstLength = splitView.isVertical ? firstFrame.width : firstFrame.height
        dividerRatio = min(max(firstLength / length, 0), 1)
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
