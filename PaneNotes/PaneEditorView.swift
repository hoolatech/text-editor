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
/// Panes that show the same note share one of these. Each pane is then a separate view
/// onto the same text storage, so typing in one pane shows up in the others straight away.
final class PaneDocument {
    let noteID: Note.ID
    let textStorage: NSTextStorage
    let undoManager = UndoManager()

    init(noteID: Note.ID, text: NSAttributedString) {
        self.noteID = noteID
        self.textStorage = NSTextStorage(attributedString: text)
    }
}

/// A plain-text editor with one pane, or with several: any pane can be split in two, side
/// by side or one above the other, and each half can be split again. Each pane shows a note
/// of its own, and keeps its own scroll position and selection.
final class PaneEditorView: NSView, NSTextViewDelegate, NSSplitViewDelegate {
    /// Called after the person changes a note's text, with the note and its whole new text.
    var onTextChange: ((Note.ID, String) -> Void)?

    /// Called when the person moves into another pane, with that pane.
    var onActivePaneChange: ((Pane.ID) -> Void)?

    /// How the panes are arranged.
    private(set) var paneLayout: PaneLayout

    /// The pane the person is working in: the one the insertion point was last in.
    private(set) var activePaneID: Pane.ID

    private var paneViews: [Pane.ID: PaneView] = [:]
    private var splitViews: [PaneSplit.ID: PaneSplitView] = [:]

    /// The view at the top of the arrangement, which fills the editor: the only pane, or
    /// the outermost split.
    private var topView: NSView?

    private var wantsFocusInWindow = false

    /// No pane can be dragged narrower, or shorter, than this.
    static let minimumPaneLength: CGFloat = 80

    /// A pane is only split in two when both halves would be at least this big.
    static let smallestNewPane = NSSize(width: 160, height: 100)

    /// The size of the text, in points.
    private(set) var fontSize = CGFloat(EditorTextSize.standard)

    /// How all the text looks: one font, in the standard text colour.
    private var textAttributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor.textColor]
    }

    override init(frame frameRect: NSRect) {
        // Until it is given a note to show, the editor holds one pane with an empty note
        // of its own.
        let pane = Pane()
        paneLayout = .pane(pane)
        activePaneID = pane.id
        super.init(frame: frameRect)

        let view = addPane(pane.id, showing: PaneDocument(noteID: UUID(), text: NSAttributedString()))
        setTopView(view)
        updateCaptionColours()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PaneEditorView is created in code")
    }

    override var isOpaque: Bool {
        true
    }

    /// The text background behind everything, so the captions and the dividers are drawn
    /// over the right colour.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        // The dirty rectangle can reach outside the view, so stay within its bounds.
        dirtyRect.intersection(bounds).fill()
    }

    // MARK: The panes

    /// The panes in reading order: left before right, and top before bottom.
    var panes: [PaneView] {
        paneLayout.panes.compactMap { paneViews[$0.id] }
    }

    func paneView(for id: Pane.ID) -> PaneView? {
        paneViews[id]
    }

    func splitView(for id: PaneSplit.ID) -> PaneSplitView? {
        splitViews[id]
    }

    /// The pane the person is working in.
    private var activePaneView: PaneView? {
        paneViews[activePaneID] ?? panes.first
    }

    /// True when the insertion point is in one of the panes.
    private var holdsInsertionPoint: Bool {
        guard let responder = window?.firstResponder else { return false }
        return paneViews.values.contains { $0.textView === responder }
    }

    // MARK: Showing notes

    /// Shows the panes arranged as `newLayout` says, each with what `contents` has for it.
    ///
    /// A pane that is already there is left as it is, wherever it moves to in the
    /// arrangement: with its place in the text, its selection and its undo history. So is a
    /// divider between panes that stay. A pane that is given another note starts at the top
    /// of it.
    /// - Parameter activePane: The pane the person is working in. With none, it stays the
    ///   one it was, if that pane is still there.
    func show(
        _ newLayout: PaneLayout,
        contents: [Pane.ID: PaneContent],
        activePane newActivePane: Pane.ID? = nil
    ) {
        let hadInsertionPoint = holdsInsertionPoint

        if !newLayout.hasSameShape(as: paneLayout) {
            arrange(newLayout, contents: contents)
        }
        paneLayout = newLayout
        for pane in newLayout.panes {
            if let view = paneViews[pane.id] {
                show(content(for: pane, in: contents), in: view)
            }
        }
        setActivePane(newActivePane ?? activePaneID)

        // A pane that moves within the arrangement, or goes away, gives up the insertion
        // point on the way. It belongs in the pane the person is working in.
        if hadInsertionPoint, !holdsInsertionPoint, let window, let pane = activePaneView {
            window.makeFirstResponder(pane.textView)
        }
    }

    /// What a pane shows. A pane that has been given nothing shows an empty note of its own.
    private func content(for pane: Pane, in contents: [Pane.ID: PaneContent]) -> PaneContent {
        contents[pane.id] ?? PaneContent(noteID: pane.id, text: "")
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

    /// The text of a note: the one a pane already shows, so that every pane on that note
    /// stays in step, or else a new one.
    private func document(for content: PaneContent) -> PaneDocument {
        if let pane = paneViews.values.first(where: { $0.document.noteID == content.noteID }) {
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
        let showing = paneViews.values.filter { $0.document === document }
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
    /// moved on to another note, replaying them from a pane that is left is not safe.
    private func forgetUndoHistory(of document: PaneDocument) {
        let showing = paneViews.values.filter { $0.document === document }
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
        let all = panes
        let places = all.map { firstVisibleCharacter(in: $0) }
        let wereAtTop = all.map { $0.scrollView.isAtTop }
        fontSize = newSize

        let attributes = textAttributes
        var restyled: [PaneDocument] = []
        for pane in all where !restyled.contains(where: { $0 === pane.document }) {
            restyled.append(pane.document)
            let textStorage = pane.document.textStorage
            let wholeText = NSRange(location: 0, length: textStorage.length)
            if wholeText.length > 0, let font = attributes[.font] {
                textStorage.addAttribute(.font, value: font, range: wholeText)
            }
        }
        for (index, pane) in all.enumerated() {
            pane.textView.typingAttributes = attributes
            pane.scrollView.fitTextView(afterRestyling: true)
            if wereAtTop[index] {
                pane.scrollView.scrollToTop()
            } else {
                scroll(pane, toShowCharacterAt: places[index])
            }
        }
    }

    // MARK: Arranging the panes

    /// Changes the panes and splits on screen into those of `newLayout`.
    ///
    /// Only what differs is touched. A pane or a split that is in both arrangements keeps
    /// its view, and a view that takes another's place starts at that one's size, so the
    /// dividers around it stay where they are.
    private func arrange(_ newLayout: PaneLayout, contents: [Pane.ID: PaneContent]) {
        // New panes, each one on its note.
        for pane in newLayout.panes where paneViews[pane.id] == nil {
            addPane(pane.id, showing: document(for: content(for: pane, in: contents)))
        }
        for split in newLayout.splits where splitViews[split.id] == nil {
            let splitView = PaneSplitView()
            splitView.delegate = self
            splitViews[split.id] = splitView
        }

        // Put the arrangement together from the top down. A half that is still inside
        // something else comes out of there as it goes into its new place.
        if let top = view(for: newLayout) {
            setTopView(top)
        }
        place(newLayout)

        // Panes and splits that are no longer part of it go away.
        let keptPanes = Set(newLayout.panes.map(\.id))
        for (id, pane) in paneViews where !keptPanes.contains(id) {
            paneViews[id] = nil
            discard(pane)
        }
        let keptSplits = Set(newLayout.splits.map(\.id))
        for (id, splitView) in splitViews where !keptSplits.contains(id) {
            splitViews[id] = nil
            splitView.delegate = nil
            splitView.removeFromSuperview()
        }
        needsLayout = true
    }

    /// The view that shows one part of an arrangement: a pane's view, or a split's.
    private func view(for part: PaneLayout) -> NSView? {
        switch part {
        case .pane(let pane):
            return paneViews[pane.id]
        case .split(let split):
            return splitViews[split.id]
        }
    }

    /// Gives every split in a part of an arrangement its two halves, outermost split first.
    private func place(_ part: PaneLayout) {
        guard case .split(let split) = part, let splitView = splitViews[split.id],
              let first = view(for: split.first), let second = view(for: split.second) else { return }
        splitView.arrange(first, second, direction: split.direction)
        place(split.first)
        place(split.second)
    }

    /// Makes a view the one that fills the editor.
    private func setTopView(_ view: NSView) {
        guard view !== topView else { return }
        topView?.removeFromSuperview()
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        topView = view
    }

    /// Makes the view for a new pane that shows `document`.
    @discardableResult
    private func addPane(_ id: Pane.ID, showing document: PaneDocument) -> PaneView {
        let pane = PaneView(document: document, typingAttributes: textAttributes, delegate: self)
        pane.onBecomeActive = { [weak self, weak pane] in
            guard let self, let pane else { return }
            self.paneDidBecomeActive(pane)
        }
        paneViews[id] = pane
        return pane
    }

    /// Takes apart the view of a pane that has been closed.
    private func discard(_ pane: PaneView) {
        pane.onBecomeActive = nil
        pane.discardTextViews()
        pane.removeFromSuperview()
        forgetUndoHistory(of: pane.document)
    }

    /// True when a pane is big enough to be split in two, side by side or one above the
    /// other. An editor that has no size yet has room for anything.
    func hasRoom(toSplit id: Pane.ID, _ direction: SplitDirection) -> Bool {
        guard let pane = paneViews[id] else { return false }
        guard bounds.width > 0, bounds.height > 0 else { return true }
        layoutSubtreeIfNeeded()

        // Two halves, and the divider between them.
        switch direction {
        case .sideBySide:
            return pane.frame.width >= 2 * Self.smallestNewPane.width + 1
        case .stacked:
            return pane.frame.height >= 2 * Self.smallestNewPane.height + 1
        }
    }

    private func paneDidBecomeActive(_ pane: PaneView) {
        guard let id = paneViews.first(where: { $0.value === pane })?.key, id != activePaneID else { return }
        activePaneID = id
        updateCaptionColours()
        onActivePaneChange?(id)
    }

    private func setActivePane(_ id: Pane.ID) {
        if paneViews[id] != nil {
            activePaneID = id
        } else if paneViews[activePaneID] == nil, let first = paneLayout.panes.first {
            activePaneID = first.id
        }
        updateCaptionColours()
    }

    /// With more than one pane, the caption of the pane the person is working in stands out
    /// a little from the others.
    private func updateCaptionColours() {
        let isAlone = paneViews.count == 1
        for (id, pane) in paneViews {
            let isActive = isAlone || id == activePaneID
            pane.captionLabel.textColor = isActive ? NSColor.secondaryLabelColor : NSColor.tertiaryLabelColor
        }
    }

    override func layout() {
        super.layout()
        if let topView, topView.frame != bounds {
            topView.frame = bounds
        }
        positionDividers(in: paneLayout)
    }

    /// Puts every divider where its split wants it, outermost split first, because a split
    /// has to have its own size before it can share it out.
    private func positionDividers(in part: PaneLayout) {
        guard case .split(let split) = part, let splitView = splitViews[split.id] else { return }
        splitView.positionDivider()
        positionDividers(in: split.first)
        positionDividers(in: split.second)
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

    /// Remembers where the person dragged a divider to.
    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard let splitView = notification.object as? PaneSplitView,
              notification.userInfo?["NSSplitViewDividerIndex"] != nil,
              splitView.rememberDividerPosition() else { return }
        // The halves on either side have changed size, and so have the splits inside them.
        needsLayout = true
    }

    /// Keeps a divider far enough from both edges that no pane on either side disappears.
    func splitView(
        _ splitView: NSSplitView,
        constrainSplitPosition proposedPosition: CGFloat,
        ofSubviewAt dividerIndex: Int
    ) -> CGFloat {
        guard let splitView = splitView as? PaneSplitView else { return proposedPosition }
        return splitView.constrainedPosition(proposedPosition)
    }

    // MARK: Focus

    /// Puts the insertion point in the pane the person is working in, as soon as the editor
    /// is in a window.
    func focus() {
        if let window {
            if let pane = activePaneView {
                window.makeFirstResponder(pane.textView)
            }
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
            guard let self, let window = self.window, let pane = self.activePaneView else { return }
            window.makeFirstResponder(pane.textView)
        }
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView,
              let pane = paneViews.values.first(where: { $0.textView === textView }) else { return }
        onTextChange?(pane.document.noteID, pane.document.textStorage.string)
    }

    /// One undo history for each note, so undo works the same from any pane that shows it.
    func undoManager(for view: NSTextView) -> UndoManager? {
        paneViews.values.first { $0.textView === view }?.document.undoManager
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

/// A split view with two halves, each a pane or another split, and a thin divider between
/// them that is easy to see between panes of text.
///
/// A fresh split is half and half. After that the divider is the person's to drag, and it
/// keeps its proportion whenever the split changes size.
final class PaneSplitView: NSSplitView {
    /// The first half's share of the space.
    private(set) var dividerRatio: CGFloat = 0.5

    /// The length the divider was last placed for, or a negative number when it has to be
    /// placed again whatever the length.
    private var appliedLength: CGFloat = -1
    private var isPositioningDivider = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        dividerStyle = .thin
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PaneSplitView is created in code")
    }

    override var dividerColor: NSColor {
        .tertiaryLabelColor
    }

    /// NSSplitView's own drawing leaves a thin divider blank, whatever dividerColor says,
    /// so fill it here.
    override func drawDivider(in rect: NSRect) {
        dividerColor.setFill()
        rect.fill()
    }

    /// Which way the halves are arranged.
    var direction: SplitDirection {
        isVertical ? .sideBySide : .stacked
    }

    /// Sets the two halves, and which way they are arranged.
    ///
    /// Halves that are already in place are left alone. A half that takes another's place
    /// starts at that one's size, and the divider stays where it is. A split that is new,
    /// or that turns the other way, starts half and half.
    func arrange(_ first: NSView, _ second: NSView, direction newDirection: SplitDirection) {
        let current = arrangedSubviews
        let isInPlace = current.count == 2 && current[0] === first && current[1] === second
        guard !isInPlace || newDirection != direction else { return }

        if newDirection != direction {
            // A vertical divider puts the halves side by side.
            isVertical = (newDirection == .sideBySide)
            dividerRatio = 0.5
        }
        if !isInPlace {
            let wanted = [first, second]
            if current.count == 2 {
                for index in 0..<2 where current[index] !== wanted[index] {
                    wanted[index].frame = current[index].frame
                }
            } else {
                dividerRatio = 0.5
            }
            for view in current where view !== first && view !== second {
                view.removeFromSuperview()
            }
            for view in wanted {
                // The split view decides the size of its halves.
                view.autoresizingMask = []
            }
            // A half that is still inside something else comes out of there first.
            if first.superview !== self {
                first.removeFromSuperview()
                insertArrangedSubview(first, at: 0)
            }
            if second.superview !== self || arrangedSubviews.last !== second {
                second.removeFromSuperview()
                addArrangedSubview(second)
            }
        }

        // Place the divider again at the next layout, whatever the length is then.
        appliedLength = -1
        adjustSubviews()
        needsLayout = true
    }

    /// The space the two halves share, along the direction they are arranged in.
    private var splitLength: CGFloat {
        let total = isVertical ? bounds.width : bounds.height
        return total - dividerThickness
    }

    /// Puts the divider where its proportion says, if the split has changed size since it
    /// was last placed.
    func positionDivider() {
        guard arrangedSubviews.count == 2 else { return }
        let length = splitLength
        guard length > 0, length != appliedLength else { return }
        appliedLength = length

        isPositioningDivider = true
        layoutSubtreeIfNeeded()
        setPosition((length * dividerRatio).rounded(), ofDividerAt: 0)
        layoutSubtreeIfNeeded()
        isPositioningDivider = false
    }

    /// Remembers where the person dragged the divider to, as a share of the space.
    /// - Returns: False for a resize that was not the person's drag, which changes nothing.
    func rememberDividerPosition() -> Bool {
        guard !isPositioningDivider, arrangedSubviews.count == 2 else { return false }
        let length = splitLength
        // The split view also reports the resizes it makes on its own, when it changes size.
        // Only a resize at the size the divider was last placed for is the person's drag.
        guard length > 0, length == appliedLength else { return false }
        let firstFrame = arrangedSubviews[0].frame
        let firstLength = isVertical ? firstFrame.width : firstFrame.height
        dividerRatio = min(max(firstLength / length, 0), 1)
        return true
    }

    /// Where the divider may go when it is asked to go to `proposedPosition`: far enough
    /// from both edges that every pane on either side keeps its smallest size.
    func constrainedPosition(_ proposedPosition: CGFloat) -> CGFloat {
        let halves = arrangedSubviews
        let length = splitLength
        guard halves.count == 2, length > 0 else { return proposedPosition }

        let firstMinimum = smallestLength(of: halves[0])
        let secondMinimum = smallestLength(of: halves[1])
        // In a split too small for both halves at their smallest, they share what there is.
        guard firstMinimum + secondMinimum <= length else {
            return (length * firstMinimum / (firstMinimum + secondMinimum)).rounded(.down)
        }
        return min(max(proposedPosition, firstMinimum), length - secondMinimum)
    }

    /// The least room one half needs along this split's direction. A pane needs the
    /// smallest pane length. A split needs room for both its halves if it runs the same
    /// way as this one, and for its bigger half if it runs across.
    private func smallestLength(of half: NSView) -> CGFloat {
        guard let inner = half as? PaneSplitView, inner.arrangedSubviews.count == 2 else {
            return PaneEditorView.minimumPaneLength
        }
        let lengths = inner.arrangedSubviews.map { smallestLength(of: $0) }
        if inner.isVertical == isVertical {
            return lengths[0] + inner.dividerThickness + lengths[1]
        }
        return max(lengths[0], lengths[1])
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
