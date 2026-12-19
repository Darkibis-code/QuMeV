import Testing
import AppKit
@testable import QuMeV

@Suite("Menu language switching")
struct MenuLangTest {
    @MainActor
    @Test func switchesLanguage() throws {
        L10n.language = .russian
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        delegate.applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
        func allTitles() -> [String] {
            var t: [String] = []
            for item in app.mainMenu?.items ?? [] {
                for i in item.submenu?.items ?? [] { if !i.title.isEmpty { t.append(i.title) } }
            }
            return t
        }
        #expect(allTitles().contains("Открыть…"))
        L10n.language = .english
        // observer runs synchronously on main queue? notification posted with queue .main -> delivered async via RunLoop; run it
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        #expect(allTitles().contains("Open…"))
        #expect(allTitles().contains("Crop Image"))
        L10n.language = .russian
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        #expect(allTitles().contains("Открыть…"))
        for title in allTitles() where title.range(of: "[A-Za-z]", options: .regularExpression) != nil {
            let stripped = title.replacingOccurrences(of: "QuMeV", with: "")
                .replacingOccurrences(of: "Finder", with: "")
                .replacingOccurrences(of: "JPEG", with: "")
                .replacingOccurrences(of: "PNG", with: "")
                .replacingOccurrences(of: "HEIC", with: "")
            if stripped.range(of: "[A-Za-z]", options: .regularExpression) != nil {
                Issue.record("Latin non-proper-noun menu title in RU: \(title)")
            }
        }
    }
}
