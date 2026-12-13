import SwiftUI

extension FormatMark {
    var color: Color {
        switch self {
        case .estimated: Color(red: 0.96, green: 0.28, blue: 0.76)
        case .removed: .red
        case .translation: .green
        case .overlap: .yellow
        case .background: .purple
        case .duet: .teal
        case .interlude: .indigo
        case .open: .orange
        case .offset: .blue
        }
    }
}

// Apply decorations to the layout manager, keeping the plain text, selection,
// input method composition and undo history independent of the audit.
#if os(macOS)
struct FormatsSourceEditor: NSViewRepresentable {
    @Binding var text: String
    let highlights: [SourceHighlight]

    func makeCoordinator() -> Coordinator { Coordinator($text) }

    class Coordinator: NSObject, NSTextViewDelegate {
        let text: Binding<String>
        var painted: [SourceHighlight]?
        init(_ text: Binding<String>) { self.text = text }
        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            painted = nil
            text.wrappedValue = editor.string
        }
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let editor = scroll.documentView as? NSTextView else { return scroll }
        editor.isRichText = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.allowsUndo = true
        editor.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        editor.textContainerInset = NSSize(width: 6, height: 10)
        editor.delegate = context.coordinator
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? NSTextView, let layout = editor.layoutManager else { return }
        if editor.string != text {
            editor.string = text
            editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
            context.coordinator.painted = nil
        }
        guard context.coordinator.painted != highlights else { return }
        let full = NSRange(location: 0, length: text.utf16.count)
        layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: full)
        for mark in highlights where NSMaxRange(mark.range) <= full.length {
            layout.addTemporaryAttribute(.backgroundColor, value: NSColor(mark.kind.color).withAlphaComponent(0.27),
                                         forCharacterRange: mark.range)
        }
        context.coordinator.painted = highlights
    }
}
#else
struct FormatsSourceEditor: UIViewRepresentable {
    @Binding var text: String
    let highlights: [SourceHighlight]

    func makeCoordinator() -> Coordinator { Coordinator($text) }

    class Coordinator: NSObject, UITextViewDelegate {
        let text: Binding<String>
        var painted: [SourceHighlight]?
        init(_ text: Binding<String>) { self.text = text }
        func textViewDidChange(_ view: UITextView) {
            painted = nil
            text.wrappedValue = view.text
        }
    }

    func makeUIView(context: Context) -> UITextView {
        let editor = UITextView(usingTextLayoutManager: false)
        editor.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        editor.autocorrectionType = .no
        editor.autocapitalizationType = .none
        editor.smartQuotesType = .no
        editor.smartDashesType = .no
        editor.delegate = context.coordinator
        return editor
    }

    func updateUIView(_ editor: UITextView, context: Context) {
        if editor.text != text {
            editor.text = text
            context.coordinator.painted = nil
        }
        guard editor.markedTextRange == nil, context.coordinator.painted != highlights else { return }
        let full = NSRange(location: 0, length: editor.textStorage.length)
        editor.textStorage.beginEditing()
        editor.textStorage.removeAttribute(.backgroundColor, range: full)
        for mark in highlights where NSMaxRange(mark.range) <= full.length {
            editor.textStorage.addAttribute(.backgroundColor, value: UIColor(mark.kind.color).withAlphaComponent(0.27), range: mark.range)
        }
        editor.textStorage.endEditing()
        editor.typingAttributes.removeValue(forKey: .backgroundColor)
        context.coordinator.painted = highlights
    }
}
#endif
