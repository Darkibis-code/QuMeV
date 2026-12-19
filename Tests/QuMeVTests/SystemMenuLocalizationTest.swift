import Testing
import AppKit
@testable import QuMeV

@Suite("System menu item localization")
struct SystemMenuLocalizationTest {
    @MainActor
    @Test func translatesAppKitInjectedItems() {
        L10n.language = .russian
        let menu = NSMenu(title: "Окно")
        let fullScreen = NSMenuItem(title: "Enter Full Screen", action: nil, keyEquivalent: "")
        let resize = NSMenuItem(title: "Move & Resize", action: nil, keyEquivalent: "")
        let sub = NSMenu(title: "Move & Resize")
        sub.addItem(withTitle: "Left", action: nil, keyEquivalent: "")
        sub.addItem(withTitle: "Right", action: nil, keyEquivalent: "")
        sub.addItem(withTitle: "Fill", action: nil, keyEquivalent: "")
        resize.submenu = sub
        menu.addItem(fullScreen)
        menu.addItem(resize)
        AppDelegate.localizeSystemMenuItems(in: menu)
        #expect(fullScreen.title == "Во весь экран")
        // "Move & Resize" (and "Fill") items are removed entirely
        #expect(!menu.items.contains(resize))
        #expect(menu.items.map(\.title) == ["Во весь экран"])

        // Back to English
        L10n.language = .english
        AppDelegate.localizeSystemMenuItems(in: menu)
        #expect(fullScreen.title == "Enter Full Screen")
        #expect(menu.items.map(\.title) == ["Enter Full Screen"])
        L10n.language = .russian
    }
}
