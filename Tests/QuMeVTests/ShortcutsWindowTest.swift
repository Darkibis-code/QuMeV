import Testing
import AppKit
@testable import QuMeV

@Suite("Shortcuts window")
struct ShortcutsWindowTest {
    @MainActor
    @Test func hasContent() throws {
        L10n.language = .russian
        let controller = ShortcutsWindowController.shared
        controller.showWindow(nil)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        let scroll = try #require(window.contentView?.subviews.compactMap { $0 as? NSScrollView }.first)
        let tv = try #require(scroll.documentView as? NSTextView)
        let text = tv.string
        #expect(text.contains("Предыдущий"))
        #expect(text.contains("слайд-шоу"))
        #expect(tv.frame.width > 100)
        #expect(tv.frame.height > 50)
        #expect(tv.textStorage?.length ?? 0 > 100)
        // English switch
        L10n.language = .english
        #expect(tv.string.contains("Previous"))
        L10n.language = .russian
        window.close()
    }
}
