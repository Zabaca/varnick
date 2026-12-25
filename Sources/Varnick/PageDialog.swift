import AppKit

/// A page's `alert`, `confirm` or `prompt`, as the engine reports it.
struct PageDialogRequest {
    enum Kind: String {
        case alert, confirm, prompt
    }
    let id: UInt64
    let kind: Kind
    let message: String
    let defaultText: String
    let url: String

    var title: String { URL(string: url)?.host.map { "\($0) says" } ?? "This page says" }

    /// Reads a held `zebkit_dialog` (page.h): the id at byte 0, the type at 8, then the message at 16, the default text at 24 and the frame's
    /// URL at 32, all borrowed, so copied here. Nil for a type with nothing to ask ("leave this page?", print).
    init?(_ dialog: UnsafeRawPointer) {
        switch dialog.load(fromByteOffset: 8, as: Int32.self) {
        case 0: kind = .alert
        case 1: kind = .confirm
        case 2: kind = .prompt
        default: return nil
        }
        func text(_ offset: Int) -> String {
            dialog.load(fromByteOffset: offset, as: UnsafePointer<CChar>?.self).map { String(cString: $0) } ?? ""
        }
        id = dialog.load(as: UInt64.self)
        message = text(16)
        defaultText = text(24)
        url = text(32)
    }
}

/// What the user picks at Varnick's question before a Reload that would send a form again.
enum ResendChoice { case send, openWithout, cancel }

/// The dialog, drawn over its own page only, so every other pane stays usable. Not an `NSAlert`: a modal one would run a loop inside the engine's
/// pump, and a sheet would block the whole window. No button has a key equivalent, which the window would fire while the user types in another
/// pane: Return and Esc are read only while the keyboard is in here. It draws Varnick's own question before a form is sent again too
/// (`resend`), since the page may be stuck and can draw nothing.
@MainActor
final class PageDialog: NSView, NSTextFieldDelegate {
    /// The page's dialog this draws; nil for Varnick's own question.
    let request: PageDialogRequest?
    private let answer: (Bool, String) -> Void
    private let text: String
    private var choose: ((ResendChoice) -> Void)?
    private let scrim = NSBox()
    private let box = NSBox()
    private let title = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let message = NSTextView()
    private let field = NSTextField()
    private let ok = NSButton(title: "OK", target: nil, action: nil)
    private let cancel = NSButton(title: "Cancel", target: nil, action: nil)

    convenience init(_ request: PageDialogRequest, answer: @escaping (Bool, String) -> Void) {
        self.init(request: request, title: request.title, message: request.message, defaultText: request.defaultText, answer: answer)
        ok.target = self
        ok.action = #selector(accept)
        cancel.target = self
        cancel.action = #selector(dismiss)
        cancel.isHidden = request.kind == .alert
    }

    /// Cancel is the default: Return and Esc both leave the page as it is, so nothing is sent without a click on "Send again".
    static func resend(_ choose: @escaping (ResendChoice) -> Void) -> PageDialog {
        let dialog = PageDialog(request: nil, title: "Send the form again?",
                                message: "This page came from a form that was sent. Reloading it sends the form again, which could repeat an order or a payment.\n\n"
                                    + "\"Open without sending\" opens the same address afresh and sends nothing. The page may then look different.",
                                defaultText: "", answer: { _, _ in })
        dialog.choose = choose
        dialog.ok.title = "Cancel"
        dialog.cancel.title = "Send again"
        let without = NSButton(title: "Open without sending", target: dialog, action: #selector(openWithout))
        dialog.ok.target = dialog
        dialog.ok.action = #selector(keep)
        dialog.cancel.target = dialog
        dialog.cancel.action = #selector(sendAgain)
        dialog.box.addSubview(without)
        dialog.more = without
        return dialog
    }

    private var more: NSButton?

    private init(request: PageDialogRequest?, title heading: String, message text: String, defaultText: String, answer: @escaping (Bool, String) -> Void) {
        self.request = request
        self.answer = answer
        self.text = text
        super.init(frame: .zero)
        scrim.boxType = .custom
        scrim.borderWidth = 0
        scrim.fillColor = NSColor.black.withAlphaComponent(0.45)
        addSubview(scrim)
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.cornerRadius = 12
        box.borderColor = .separatorColor
        box.fillColor = .windowBackgroundColor
        box.contentViewMargins = .zero
        addSubview(box)
        title.stringValue = heading
        title.font = .boldSystemFont(ofSize: 13)
        title.lineBreakMode = .byTruncatingMiddle
        message.string = text
        message.font = .systemFont(ofSize: 13)
        message.textColor = .labelColor
        message.drawsBackground = false
        message.isEditable = false
        // A click on the text is the dialog's: a selectable view would take the keyboard and keep Return.
        message.isSelectable = false
        message.textContainerInset = .zero
        message.textContainer?.lineFragmentPadding = 0
        message.autoresizingMask = .width
        scroll.documentView = message
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        field.stringValue = defaultText
        field.isHidden = request?.kind != .prompt
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        ok.bezelColor = .controlAccentColor
        for view in [title, scroll, field, cancel, ok] { box.addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    /// A click on the scrim stops here: the page under it is waiting.
    override func mouseDown(with event: NSEvent) { takeKeys() }

    var holdsKeys: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }

    func takeKeys() {
        window?.makeFirstResponder(request?.kind == .prompt ? field : self)
    }

    override func layout() {
        super.layout()
        scrim.frame = bounds
        let width = min(420, max(220, bounds.width - 32)), inner = width - 40
        let textHeight = (text as NSString).boundingRect(
            with: NSSize(width: inner, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: 13)]).height.rounded(.up) + 2
        let fieldSpace: CGFloat = field.isHidden ? 0 : 34
        // Buttons in one row from the right, or one under another where the pane is too narrow for that.
        let shownButtons = [ok, cancel, more].compactMap { $0 }.filter { !$0.isHidden }
        let widths = shownButtons.map { max(80, $0.intrinsicContentSize.width.rounded(.up) + 8) }
        let stacked = widths.reduce(0, +) + 8 * CGFloat(widths.count - 1) > inner
        let rows = CGFloat(stacked ? widths.count : 1)
        let fixed: CGFloat = 16 + 18 + 8 + fieldSpace + 14 + 30 * rows + 4 * (rows - 1) + 14
        let shown = min(textHeight, max(18, min(240, bounds.height - fixed - 24)))
        let height = fixed + shown
        box.frame = NSRect(x: ((bounds.width - width) / 2).rounded(), y: max(8, ((bounds.height - height) / 3).rounded()), width: width, height: height)
        // NSBox's content view is not flipped: rows are placed from the top.
        var top: CGFloat = 16
        func place(_ view: NSView, _ rowHeight: CGFloat, x: CGFloat, width: CGFloat) {
            view.frame = NSRect(x: x, y: height - top - rowHeight, width: width, height: rowHeight)
        }
        place(title, 18, x: 20, width: inner)
        top += 26
        place(scroll, shown, x: 20, width: inner)
        message.frame = NSRect(x: 0, y: 0, width: inner, height: textHeight)
        top += shown
        if !field.isHidden {
            place(field, 24, x: 20, width: inner)
            field.frame.origin.y -= 10
            top += fieldSpace
        }
        top += 14
        var right = width - 20
        for (button, wide) in zip(shownButtons, widths) {
            if stacked {
                place(button, 30, x: 20, width: inner)
                top += 34
            } else {
                place(button, 30, x: right - wide, width: wide)
                right -= wide + 8
            }
        }
    }

    /// Return and Esc at an alert or a confirm, which has the keyboard itself: AppKit sends neither as a key equivalent. Every other key goes
    /// nowhere, without the beep, so Tab leaves the keyboard here.
    override func keyDown(with event: NSEvent) {
        guard !event.isARepeat, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return }
        switch event.keyCode {
        case 36, 76: choose.map { $0(.cancel) } ?? accept()
        case 53: choose.map { $0(.cancel) } ?? dismiss()
        default: break
        }
    }

    /// A prompt's keys, as its field's editor reads them (a Return that commits a composition never gets here). Tab would take the keyboard to
    /// the next pane, so it stays.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        let held = NSApp.currentEvent.map { $0.type == .keyDown && $0.isARepeat } == true
        switch command {
        case #selector(NSResponder.insertNewline(_:)): if !held { accept() }
        case #selector(NSResponder.cancelOperation(_:)): if !held { dismiss() }
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): break
        default: return false
        }
        return true
    }

    @objc private func accept() { answer(true, field.stringValue) }
    /// Cancel, or an alert's Esc, which is its OK.
    @objc private func dismiss() { answer(request?.kind == .alert, "") }
    @objc private func keep() { choose?(.cancel) }
    @objc private func sendAgain() { choose?(.send) }
    @objc private func openWithout() { choose?(.openWithout) }
}
