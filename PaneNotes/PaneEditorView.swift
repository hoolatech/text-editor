import AppKit

/// What one pane of the editor shows.
struct PaneContent: Equatable {
    /// The note in the pane.
    var noteID: Note.ID
    /// The note's whole text.
    var text: String
    /// The line above the text, which says when the note was last edited.
    var caption = ""
}

/// The text of one note while the editor shows it, with the note's undo history.
///
/// Two panes that show the same note share one of these. Each pane is then a separate view
/// onto the same text storage, so typing in one pane shows up in the other straight away.
final class PaneDocument {
    let noteID: Note.ID
    let textStorage: NSTextStorage
    let undoManager = UndoManager()

    init(noteID: Note.ID, text: NSAttributedString) {
        self.noteID = noteID
        self.textStorage = NSTextStorage(attributedString: text)
    }
}

/// A plain-text editor with one pane, or two. Each pane shows a note of its own, and keeps
/// its own scroll position and selection.
final class PaneEditorView: NSView, NSTextViewDelegate, NSSplitViewDelegate {
    /// Called after the person changes a note's text, with the note and its whole new text.
    var onTextChange: ((Note.ID, String) -> Void)?

    /// Called when the person moves into the other pane, with that pane's position.
    var onActivePaneChange: ((Int) -> Void)?

    private(set) var panes: [PaneView] = []
    private(set) var split: EditorSplit = .single

    /// The pane the person is working in: the one the insertion point was last in.
    private(set) var activePane = 0

    let splitView = PaneSplitView()

    /// The first pane's share of the space. A fresh split is half and half; after that the
    /// divider is the person's to drag, and it keeps its proportion when the window resizes.
    private var dividerRatio: CGFloat = 0.5
    private var appliedSplitLength: CGFloat = -1
    private var isPositioningDivider = false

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

        // Until it is given a note to show, the editor holds an empty one of its own.
        addPane(showing: PaneDocument(noteID: UUID(), text: NSAttributedString()))
        updateCaptionColours()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PaneEditorView is created in code")
    }

    override var isOpaque: Bool {
        true
    }

    /// The text background behind everything, so the captions and the divider are drawn
    /// over the right colour.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        // The dirty rectangle can reach outside the view, so stay within its bounds.
        dirtyRect.intersection(bounds).fill()
    }

    // MARK: Showing notes

    /// Shows one note in one pane, or two notes in two panes side by side or stacked.
    ///
    /// A pane that already shows its note is left as it is, with its place in the text, its
    /// selection and its undo history. A pane that is given another note starts at the top of it.
    /// - Parameter activePane: The pane the person is working in.
    func show(_ contents: [PaneContent], split newSplit: EditorSplit, activePane newActivePane: Int = 0) {
        guard let first = contents.first else { return }
        // Two panes need two notes.
        let arrangement: EditorSplit = contents.count > 1 ? newSplit : .single

        if arrangement == .single {
            if panes.count > 1 {
                removePane(at: 1 - indexOfPane(toKeepFor: first.noteID))
            }
            split = .single
            show(first, in: panes[0])
        } else {
            show(first, in: panes[0])
            if arrangement != split {
                split = arrangement
                // Start every new arrangement half and half. Forgetting the last placement first
                // also keeps the resizes below from being taken for the person dragging the divider.
                dividerRatio = 0.5
                appliedSplitLength = -1

                // A vertical divider puts the panes side by side.
                splitView.isVertical = (arrangement == .sideBySide)
                if panes.count == 1 {
                    addPane(showing: document(for: contents[1]))
                }
                splitView.adjustSubviews()
                needsLayout = true
            }
            show(contents[1], in: panes[1])
        }
        setActivePane(newActivePane)
    }

    private func show(_ content: PaneContent, in pane: PaneView) {
        if pane.captionLabel.stringValue != content.caption {
            pane.captionLabel.stringValue = content.caption
        }

        if pane.document.noteID != content.noteID {
            let previous = pane.document
            pane.show(document(for: content), typingAttributes: textAttributes)
            forgetUndoHistory(of: previous)
        }
        // The pane's note may still hold other text, if it was changed outside the editor.
        setText(content.text, of: pane.document)
    }

    /// The text of a note: the one a pane already shows, so that both panes stay in step,
    /// or else a new one.
    private func document(for content: PaneContent) -> PaneDocument {
        if let pane = panes.first(where: { $0.document.noteID == content.noteID }) {
            return pane.document
        }
        return PaneDocument(
            noteID: content.noteID,
            text: NSAttributedString(string: content.text, attributes: textAttributes)
        )
    }

    /// Replaces a note's whole text from outside the editor. Does nothing if the editor
    /// already holds this text, which is so whenever the change came from the editor itself.
    private func setText(_ text: String, of document: PaneDocument) {
        guard document.textStorage.string != text else { return }
        let showing = panes.filter { $0.document === document }
        // Never pull the text out from under an input method that is in the middle of a word.
        guard !showing.contains(where: { $0.textView.hasMarkedText() }) else { return }

        document.textStorage.setAttributedString(NSAttributedString(string: text, attributes: textAttributes))
        document.undoManager.removeAllActions()
        for pane in showing {
            pane.textView.setSelectedRange(NSRange(location: 0, length: 0))
            pane.scrollView.scrollToTop()
        }
    }

    /// Starts a note's undo history again, if a pane still shows the note.
    ///
    /// Undo steps can refer to the pane they were made in. Once that pane has gone, or has
    /// moved on to another note, replaying them from the pane that is left is not safe.
    private func forgetUndoHistory(of document: PaneDocument) {
        let showing = panes.filter { $0.document === document }
        guard !showing.isEmpty else { return }
        document.undoManager.removeAllActions()
        for pane in showing {
            pane.textView.breakUndoCoalescing()
        }
    }

    /// Changes the size of all the text. This is a matter of display, not an edit: no note
    /// is reported as changed, and there is nothing to undo.
    func setFontSize(_ newSize: CGFloat) {
        guard newSize > 0, newSize != fontSize else { return }
        // Remember the place each pane is showing, to come back to it afterwards.
        let places = panes.map { firstVisibleCharacter(in: $0) }
        let wereAtTop = panes.map { $0.scrollView.isAtTop }
        fontSize = newSize

        let attributes = textAttributes
        var restyled: [PaneDocument] = []
        for pane in panes where !restyled.contains(where: { $0 === pane.document }) {
            restyled.append(pane.document)
            let textStorage = pane.document.textStorage
            let wholeText = NSRange(location: 0, length: textStorage.length)
            if wholeText.length > 0, let font = attributes[.font] {
                textStorage.addAttribute(.font, value: font, range: wholeText)
            }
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

    /// Adds a pane that shows `document`.
    @discardableResult
    private func addPane(showing document: PaneDocument) -> PaneView {
        let pane = PaneView(document: document, typingAttributes: textAttributes, delegate: self)
        pane.onBecomeActive = { [weak self, weak pane] in
            guard let self, let pane else { return }
            self.paneDidBecomeActive(pane)
        }
        panes.append(pane)
        splitView.addArrangedSubview(pane)
        return pane
    }

    private func removePane(at index: Int) {
        guard panes.count > 1 else { return }
        let pane = panes.remove(at: index)
        let hadInsertionPoint = window?.firstResponder === pane.textView

        pane.onBecomeActive = nil
        pane.discardTextViews()
        pane.removeFromSuperview()
        activePane = 0
        forgetUndoHistory(of: pane.document)

        if hadInsertionPoint {
            window?.makeFirstResponder(panes[0].textView)
        }
        splitView.adjustSubviews()
        needsLayout = true
    }

    /// Which of two panes stays when the editor goes back to one: the pane that already shows
    /// the note that is staying. If both do, or neither does, it is the pane the person is in.
    private func indexOfPane(toKeepFor noteID: Note.ID) -> Int {
        if panes[activePane].document.noteID == noteID {
            return activePane
        }
        return panes.firstIndex { $0.document.noteID == noteID } ?? activePane
    }

    private func paneDidBecomeActive(_ pane: PaneView) {
        guard let index = panes.firstIndex(where: { $0 === pane }), index != activePane else { return }
        activePane = index
        updateCaptionColours()
        onActivePaneChange?(index)
    }

    private func setActivePane(_ index: Int) {
        activePane = min(max(index, 0), panes.count - 1)
        updateCaptionColours()
    }

    /// In a split, the caption of the pane the person is working in stands out a little
    /// from the other one.
    private func updateCaptionColours() {
        for (index, pane) in panes.enumerated() {
            let isActive = panes.count == 1 || index == activePane
            pane.captionLabel.textColor = isActive ? NSColor.secondaryLabelColor : NSColor.tertiaryLabelColor
        }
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
    }

    /// The first character of the text that a pane has in view. A line that only just
    /// peeks in at the top does not count.
    func firstVisibleCharacter(in pane: PaneView) -> Int {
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
    private func scroll(_ pane: PaneView, toShowCharacterAt location: Int) {
        guard location > 0,
              let layoutManager = pane.textView.layoutManager,
              let container = pane.textView.textContainer else { return }
        // Lay out the whole text first, so the pane is tall enough to scroll that far.
        layoutManager.ensureLayout(for: container)
        let length = pane.document.textStorage.length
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
        let firstFrame = panes[0].frame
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

    /// Puts the insertion point in the pane the person is working in, as soon as the editor
    /// is in a window.
    func focus() {
        if let window {
            window.makeFirstResponder(panes[activePane].textView)
        } else {
            wantsFocusInWindow = true
        }
    }

    /// Moves the insertion point to the other pane. When the insertion point is somewhere
    /// else in the window, it goes to the pane the person was not working in. With one pane,
    /// it goes to that pane.
    func switchPane() {
        guard let window else { return }
        let current = panes.firstIndex { $0.textView === window.firstResponder } ?? activePane
        window.makeFirstResponder(panes[(current + 1) % panes.count].textView)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard wantsFocusInWindow, window != nil else { return }
        wantsFocusInWindow = false
        // Wait a beat, because SwiftUI is still putting the view in place.
        Task { @MainActor [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self.panes[self.activePane].textView)
        }
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView,
              let pane = panes.first(where: { $0.textView === textView }) else { return }
        onTextChange?(pane.document.noteID, pane.document.textStorage.string)
    }

    /// One undo history for each note, so undo works the same from either pane when both
    /// show the same note.
    func undoManager(for view: NSTextView) -> UndoManager? {
        panes.first { $0.textView === view }?.document.undoManager
    }
}

/// One pane of the editor: a caption, and under it one note's text in a scroll view of its own.
final class PaneView: NSView {
    /// The height of the strip at the top of a pane that holds the caption.
    static let captionStripHeight: CGFloat = 25

    /// The line above the text, which says when the note was last edited.
    let captionLabel = NSTextField(labelWithString: "")

    private(set) var scrollView: PaneScrollView
    private(set) var textView: PaneTextView

    /// The note this pane shows.
    private(set) var document: PaneDocument

    /// Called when the insertion point moves into this pane.
    var onBecomeActive: (() -> Void)?

    init(
        document: PaneDocument,
        typingAttributes: [NSAttributedString.Key: Any],
        delegate: NSTextViewDelegate?
    ) {
        self.document = document
        let views = PaneView.makeTextViews(for: document, typingAttributes: typingAttributes)
        self.scrollView = views.scrollView
        self.textView = views.textView
        // A nominal size. The split view gives the pane its real one.
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 300 + PaneView.captionStripHeight))

        captionLabel.font = NSFont.preferredFont(forTextStyle: .caption1)
        captionLabel.textColor = NSColor.secondaryLabelColor
        captionLabel.alignment = .center
        captionLabel.lineBreakMode = .byTruncatingTail
        addSubview(captionLabel)
        installTextViews(delegate: delegate)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PaneView is created in code")
    }

    /// Flipped, so the caption strip is measured from the top.
    override var isFlipped: Bool {
        true
    }

    // MARK: The pane's note

    /// Shows another note in this pane, in a new text view: at the top, with nothing
    /// selected, and with no find bar left over from the last note.
    func show(_ newDocument: PaneDocument, typingAttributes: [NSAttributedString.Key: Any]) {
        let delegate = textView.delegate
        let hadInsertionPoint = window?.firstResponder === textView
        discardTextViews()

        document = newDocument
        let views = PaneView.makeTextViews(for: newDocument, typingAttributes: typingAttributes)
        scrollView = views.scrollView
        textView = views.textView
        installTextViews(delegate: delegate)
        if hadInsertionPoint {
            window?.makeFirstResponder(textView)
        }
    }

    /// Takes this pane's text view away from its note's text, before the pane shows another
    /// note or goes away.
    func discardTextViews() {
        textView.inputContext?.discardMarkedText()
        textView.delegate = nil
        textView.onBecomeFirstResponder = nil
        scrollView.removeFromSuperview()
        if let layoutManager = textView.layoutManager {
            document.textStorage.removeLayoutManager(layoutManager)
        }
    }

    private func installTextViews(delegate: NSTextViewDelegate?) {
        textView.delegate = delegate
        textView.onBecomeFirstResponder = { [weak self] in
            self?.onBecomeActive?()
        }
        addSubview(scrollView)
        tileSubviews()
    }

    /// A scroll view and a text view that is one more view onto the note's text.
    ///
    /// The text storage owns each layout manager, which owns its text container, so the
    /// storage is the single owner of all the text machinery.
    private static func makeTextViews(
        for document: PaneDocument,
        typingAttributes: [NSAttributedString.Key: Any]
    ) -> (scrollView: PaneScrollView, textView: PaneTextView) {
        // The scroll view and text view start at a matching, nominal size. The pane gives
        // the scroll view its real size, and the text view's width follows it.
        let scrollView = PaneScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        let contentSize = scrollView.contentSize

        let layoutManager = NSLayoutManager()
        document.textStorage.addLayoutManager(layoutManager)

        let container = NSTextContainer(
            size: NSSize(width: contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        )
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let textView = PaneTextView(frame: NSRect(origin: .zero, size: contentSize), textContainer: container)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.typingAttributes = typingAttributes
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
        return (scrollView, textView)
    }

    // MARK: Layout

    /// Puts the caption in its strip along the top, and the text in all the space below.
    private func tileSubviews() {
        let strip = PaneView.captionStripHeight
        let captionFrame = NSRect(x: 8, y: 8, width: max(0, bounds.width - 16), height: 13)
        if captionLabel.frame != captionFrame {
            captionLabel.frame = captionFrame
        }
        let textFrame = NSRect(x: 0, y: strip, width: bounds.width, height: max(0, bounds.height - strip))
        if scrollView.frame != textFrame {
            scrollView.frame = textFrame
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        tileSubviews()
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        tileSubviews()
    }

    override func layout() {
        super.layout()
        tileSubviews()
    }

    /// A click on the caption counts as a click on the pane itself.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === captionLabel ? self : hit
    }

    /// A click on the caption strip puts the insertion point in this pane.
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(textView)
    }
}

/// A text view that says when the insertion point moves into it.
final class PaneTextView: NSTextView {
    var onBecomeFirstResponder: (() -> Void)?

    /// Showing the first line shows the margin above it too.
    ///
    /// AppKit asks for lines of text to be scrolled into view, and leaves the margin above
    /// the first line out of what it asks for. When a resize of the window ends, it asks for
    /// a page of text that starts at the first line. That left a long note scrolled down by
    /// the margin after the window was resized, and at launch, when the window goes back to
    /// the size it had.
    @discardableResult
    override func scrollToVisible(_ rect: NSRect) -> Bool {
        let margin = textContainerOrigin.y
        guard rect.minY > 0, rect.minY <= margin else { return super.scrollToVisible(rect) }

        // Start at the very top, above the margin.
        var widened = NSRect(x: rect.minX, y: 0, width: rect.width, height: rect.maxY)

        // A request that fitted in the pane has to fit still, so that a page from the first
        // line becomes the first page. A request for more than a page keeps its height: the
        // pane cannot show all of it anyway, and a pane that is somewhere inside it stays
        // where it is.
        if let pageHeight = enclosingScrollView?.contentView.bounds.height, rect.height <= pageHeight {
            widened.size.height = min(widened.height, pageHeight)
        }
        return super.scrollToVisible(widened)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            onBecomeFirstResponder?()
        }
        return became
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
    ///
    /// This does not ask for a content inset above the text to be in view as well. AppKit can
    /// give a scroll view a top inset and take it away again, and a pane that shows the start
    /// of its text in between still counts as being at the top.
    var isAtTop: Bool {
        contentView.bounds.origin.y <= 0
    }

    /// Shows the very start of the text.
    func scrollToTop() {
        let top = topOffset
        guard contentView.bounds.origin.y != top else { return }
        contentView.scroll(to: NSPoint(x: contentView.bounds.origin.x, y: top))
        reflectScrolledClipView(contentView)
    }

    override func tile() {
        // When a pane changes size, AppKit scrolls the text view to keep a page of text in
        // view, and measures that page from the first line of text, not from the inset above
        // it. For a pane at the very top, that leaves the pane scrolled down by the text
        // view's top inset. So a pane that was at the very top stays there. The text view
        // widens such a request as well (see PaneTextView.scrollToVisible), and this covers
        // what that cannot, such as a pane whose scroll view has a content inset.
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
