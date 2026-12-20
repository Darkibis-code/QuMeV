import AppKit
import AVKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

@main
final class QuMeVApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowControllers: [NSWindowController] = []
    private var pendingURLs: [URL] = []
    private var launchURLs: [URL] = []
    private var didFinishLaunching = false

    static let recentDefaultsKey = "RecentFiles"
    static let maxRecent = 12

    static func noteRecent(_ url: URL) {
        var list = UserDefaults.standard.stringArray(forKey: recentDefaultsKey) ?? []
        let path = url.path
        list.removeAll { $0 == path }
        list.insert(path, at: 0)
        if list.count > maxRecent { list = Array(list.prefix(maxRecent)) }
        UserDefaults.standard.set(list, forKey: recentDefaultsKey)
    }

    static func recentURLs() -> [URL] {
        (UserDefaults.standard.stringArray(forKey: recentDefaultsKey) ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func clearRecent() {
        UserDefaults.standard.removeObject(forKey: recentDefaultsKey)
    }

    @objc func openRecent(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        if let controller = activeViewerController {
            routeDroppedURLs([url], from: controller)
        } else {
            let controller = createViewerWindow()
            controller.model.open(url: url)
        }
    }

    @objc func clearRecent(_ sender: Any?) {
        Self.clearRecent()
        buildMenu()
    }

    static func applyTheme() {
        switch UserDefaults.standard.string(forKey: "AppTheme") ?? "system" {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        ViewerModel.cleanupUndoBackups()
        Self.applyTheme()
        buildMenu()
        NotificationCenter.default.addObserver(forName: L10n.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.buildMenu()
            self?.renameWindows()
        }
        launchURLs = Self.commandLineURLs()
        // A real file argument is handled in applicationDidFinishLaunching (opens the single window
        // on that file). Without arguments the last viewed file is reopened there too - so the
        // empty window is only created later, which avoids a second "empty" window on launch.
    }

    static func commandLineURLs() -> [URL] {
        CommandLine.arguments.dropFirst().compactMap { arg in
            guard !arg.hasPrefix("-") else { return nil }
            let url = URL(fileURLWithPath: arg)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    @discardableResult
    private func createViewerWindow() -> ViewerViewController {
        let controller = ViewerViewController()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 750),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "QuMeV"
        window.isRestorable = false
        window.contentViewController = controller
        window.minSize = NSSize(width: 640, height: 480)
        window.collectionBehavior = [.managed, .fullScreenPrimary]
        window.tabbingMode = .disallowed
        window.tabbingIdentifier = ""
        if !window.setFrameUsingName("QuMeVMainWindow") {
            centerWindowOnScreen(window)
        }
        window.setFrameAutosaveName("QuMeVMainWindow")
        let windowController = NSWindowController(window: window)
        windowControllers.append(windowController)
        windowController.showWindow(nil)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] note in
            guard let self, let closing = note.object as? NSWindow else { return }
            if let viewer = closing.contentViewController as? ViewerViewController {
                viewer.model.clearDocumentHistory()
            }
            self.windowControllers.removeAll { $0.window === closing }
        }
        return controller
    }

    private var activeViewerController: ViewerViewController? {
        if let key = NSApp.keyWindow?.contentViewController as? ViewerViewController {
            return key
        }
        if let main = NSApp.mainWindow?.contentViewController as? ViewerViewController {
            return main
        }
        return windowControllers.last?.window?.contentViewController as? ViewerViewController
    }

    private func centerWindowOnScreen(_ window: NSWindow) {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { window.center(); return }
        let visible = screen.visibleFrame
        let size = window.frame.size
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2
        )
        window.setFrame(NSRect(origin: origin, size: size), display: false)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        didFinishLaunching = true
        var files = pendingURLs + launchURLs
        pendingURLs.removeAll()
        launchURLs.removeAll()
        if files.isEmpty, NSApp.activationPolicy() == .regular,
           let lastPath = UserDefaults.standard.string(forKey: "LastViewedFile") {
            let url = URL(fileURLWithPath: lastPath)
            if FileManager.default.fileExists(atPath: url.path) {
                files.append(url)
            }
        }
        if windowControllers.isEmpty {
            // Create the single startup window and open everything there.
            if let first = files.first {
                let controller = createViewerWindow()
                controller.model.open(url: first)
                for extra in files.dropFirst() {
                    if let existing = viewerController(forFolder: extra.deletingLastPathComponent()) {
                        existing.model.open(url: extra)
                    } else {
                        let c = createViewerWindow()
                        c.model.open(url: extra)
                    }
                }
            } else {
                createViewerWindow()
            }
        } else if !files.isEmpty {
            if let controller = activeViewerController {
                openFiles(files, in: controller)
            }
        }
        for controller in windowControllers.compactMap({ $0.window }) {
            controller.layoutIfNeeded()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        ViewerModel.cleanupUndoBackups()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let windows = windowControllers.compactMap { $0.window }
        if windows.isEmpty {
            createViewerWindow()
            return true
        }
        if !flag {
            windows.first?.makeKeyAndOrderFront(nil)
            NSApp.unhide(nil)
            return true
        }
        showWindowChooser(sender)
        return true
    }

    /// Clicking the Dock icon with several windows open lets the user pick which window to activate.
    private func showWindowChooser(_ sender: NSApplication) {
        let windows = windowControllers.compactMap { $0.window }
        guard windows.count > 1 else {
            windows.first?.makeKeyAndOrderFront(nil)
            return
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let keyWindow = NSApp.keyWindow
        for window in windows {
            var title = window.title
            if let viewer = window.contentViewController as? ViewerViewController, let url = viewer.model.url {
                title = url.lastPathComponent
            }
            if title.isEmpty { title = L10n.t("app.name") }
            let item = NSMenuItem(title: title, action: #selector(activateWindowFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = window
            item.state = window === keyWindow ? .on : .off
            menu.addItem(item)
        }
        let point = NSPoint(x: NSEvent.mouseLocation.x, y: NSEvent.mouseLocation.y)
        menu.popUp(positioning: nil, at: point, in: nil)
    }

    @objc private func activateWindowFromMenu(_ sender: NSMenuItem) {
        guard let window = sender.representedObject as? NSWindow else { return }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func routeDroppedURLs(_ urls: [URL], from controller: ViewerViewController) {
        let key = NSApp.keyWindow?.contentViewController as? ViewerViewController ?? controller
        openFiles(urls, in: key)
    }

    @objc func newWindow(_ sender: Any?) {
        let controller = createViewerWindow()
        if let url = activeViewerController?.model.url {
            controller.model.open(url: url)
        }
    }

    @objc func openInNewWindow(_ sender: Any?) {
        let controller = createViewerWindow()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        controller.model.open(url: url)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !files.isEmpty else { return }
        guard didFinishLaunching, let controller = activeViewerController else {
            pendingURLs.append(contentsOf: files)
            return
        }
        openFiles(files, in: controller)
    }

    /// Opens files in an existing viewer window when they belong to its folder;
    /// otherwise opens a new window (one instance per folder).
    private func openFiles(_ urls: [URL], in controller: ViewerViewController) {
        for url in urls {
            if let existing = viewerController(forFolder: url.deletingLastPathComponent()) {
                existing.model.open(url: url)
                existing.view.window?.makeKeyAndOrderFront(nil)
            } else if controller.model.url == nil && controller.model.items.isEmpty {
                controller.model.open(url: url)
            } else if ViewerModel.isSameLocation(controller.model.currentFolder, url.deletingLastPathComponent()) {
                controller.model.open(url: url)
            } else {
                let newController = createViewerWindow()
                newController.model.open(url: url)
            }
        }
    }

    private func viewerController(forFolder folder: URL) -> ViewerViewController? {
        for wc in windowControllers {
            if let controller = wc.window?.contentViewController as? ViewerViewController,
               ViewerModel.isSameLocation(controller.model.currentFolder, folder) {
                return controller
            }
        }
        return nil
    }

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: L10n.t("menu.about"), action: #selector(AppDelegate.showAbout(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.t("menu.settings"), action: #selector(openSettings(_:)), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.t("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: L10n.t("menu.file"))
        fileItem.submenu = fileMenu
        fileMenu.addItem(withTitle: L10n.t("menu.newWindow"), action: #selector(AppDelegate.newWindow(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: L10n.t("menu.open"), action: #selector(ViewerViewController.openPanel(_:)), keyEquivalent: "o")
        let openNewItem = NSMenuItem(title: L10n.t("menu.openInNewWindow"), action: #selector(AppDelegate.openInNewWindow(_:)), keyEquivalent: "O")
        openNewItem.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(openNewItem)
        let recentItem = NSMenuItem(title: L10n.t("menu.openRecent"), action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: L10n.t("menu.openRecent"))
        recentMenu.identifier = NSUserInterfaceItemIdentifier("openRecentMenu")
        recentMenu.delegate = self
        recentItem.submenu = recentMenu
        fileMenu.addItem(recentItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: L10n.t("menu.revealInFinder"), action: #selector(ViewerViewController.revealInFinder(_:)), keyEquivalent: "r")
        let exportItem = NSMenuItem(title: L10n.t("menu.exportAs"), action: nil, keyEquivalent: "")
        let exportMenu = NSMenu(title: L10n.t("menu.exportAs"))
        for (title, ext) in [("JPEG", "jpeg"), ("PNG", "png"), ("HEIC", "heic")] {
            let item = NSMenuItem(title: title, action: #selector(ViewerViewController.exportAs(_:)), keyEquivalent: "")
            item.representedObject = ext
            exportMenu.addItem(item)
        }
        exportItem.submenu = exportMenu
        fileMenu.addItem(exportItem)
        let openWithItem = NSMenuItem(title: L10n.t("menu.openWith"), action: #selector(ViewerViewController.openWithApplication(_:)), keyEquivalent: "")
        openWithItem.keyEquivalentModifierMask = [.command, .option]
        fileMenu.addItem(openWithItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: L10n.t("menu.closeWindow"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: L10n.t("menu.edit"))
        editItem.submenu = editMenu
        editMenu.addItem(withTitle: L10n.t("menu.undo"), action: #selector(ViewerViewController.undoMarkup(_:)), keyEquivalent: "z")
        editMenu.addItem(withTitle: L10n.t("menu.redo"), action: #selector(ViewerViewController.redoMarkup(_:)), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.t("menu.copyImage"), action: #selector(ViewerViewController.copyCurrentImage(_:)), keyEquivalent: "c")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.t("menu.delete"), action: #selector(ViewerViewController.deleteCurrent(_:)), keyEquivalent: "\u{08}")

        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: L10n.t("menu.view"))
        viewMenu.identifier = NSUserInterfaceItemIdentifier("viewMenu")
        viewMenu.delegate = self
        viewItem.submenu = viewMenu
        viewMenu.addItem(withTitle: L10n.t("menu.previous"), action: #selector(ViewerViewController.previous(_:)), keyEquivalent: "")
        viewMenu.addItem(withTitle: L10n.t("menu.next"), action: #selector(ViewerViewController.next(_:)), keyEquivalent: "")
        viewMenu.addItem(withTitle: L10n.t("menu.toggleSlideshow"), action: #selector(ViewerViewController.toggleSlideshow(_:)), keyEquivalent: "")
        viewMenu.addItem(withTitle: L10n.t("menu.rotateLeft"), action: #selector(ViewerViewController.rotateLeft(_:)), keyEquivalent: "")
        viewMenu.addItem(withTitle: L10n.t("menu.rotateRight"), action: #selector(ViewerViewController.rotateRight(_:)), keyEquivalent: "")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: L10n.t("menu.markup"), action: #selector(ViewerViewController.toggleMarkup(_:)), keyEquivalent: "")
        viewMenu.addItem(withTitle: L10n.t("menu.inspector"), action: #selector(ViewerViewController.showInfo(_:)), keyEquivalent: "i")
        viewMenu.addItem(withTitle: L10n.t("menu.crop"), action: #selector(ViewerViewController.beginCrop(_:)), keyEquivalent: "k")
        viewMenu.addItem(.separator())
        let fullscreenItem = NSMenuItem(title: L10n.t("menu.fullscreen"), action: #selector(ViewerViewController.toggleFullScreen(_:)), keyEquivalent: "f")
        fullscreenItem.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullscreenItem)

        let sortItem = NSMenuItem(title: L10n.t("menu.sort"), action: nil, keyEquivalent: "")
        let sortMenu = NSMenu(title: L10n.t("menu.sort"))
        sortMenu.delegate = self
        sortItem.submenu = sortMenu
        for order in ViewerModel.SortOrder.allCases {
            let item = NSMenuItem(title: L10n.t("sort.\(order.rawValue)"), action: #selector(ViewerViewController.setSortOrder(_:)), keyEquivalent: "")
            item.representedObject = order.rawValue
            sortMenu.addItem(item)
        }
        viewMenu.addItem(sortItem)

        let slideshowItem = NSMenuItem()
        mainMenu.addItem(slideshowItem)
        let slideshowMenu = NSMenu(title: L10n.t("menu.slideshow"))
        slideshowItem.submenu = slideshowMenu
        slideshowMenu.addItem(withTitle: L10n.t("menu.toggleSlideshow"), action: #selector(ViewerViewController.toggleSlideshow(_:)), keyEquivalent: "")
        slideshowMenu.addItem(.separator())
        for seconds in [3, 5, 10] {
            let item = NSMenuItem(title: String(format: L10n.t("menu.seconds"), seconds), action: #selector(ViewerViewController.setIntervalFromMenu(_:)), keyEquivalent: "")
            item.tag = seconds
            slideshowMenu.addItem(item)
        }
        slideshowMenu.addItem(withTitle: L10n.t("menu.custom"), action: #selector(ViewerViewController.setCustomInterval(_:)), keyEquivalent: "")

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: L10n.t("menu.window"))
        windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: L10n.t("menu.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: L10n.t("menu.zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: L10n.t("menu.bringAllToFront"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: L10n.t("menu.nextWindow"), action: #selector(selectNextWindow(_:)), keyEquivalent: "`")
        windowMenu.delegate = self
        NSApp.windowsMenu = windowMenu

        let helpItem = NSMenuItem()
        mainMenu.addItem(helpItem)
        let helpMenu = NSMenu(title: L10n.t("menu.help"))
        helpItem.submenu = helpMenu
        helpMenu.addItem(withTitle: L10n.t("menu.shortcuts"), action: #selector(AppDelegate.showShortcuts(_:)), keyEquivalent: "/")
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = mainMenu
    }

    @objc func selectNextWindow(_ sender: Any?) {
        let windows = windowControllers.compactMap { $0.window }.filter { $0.isVisible }
        guard !windows.isEmpty else { return }
        let key = NSApp.keyWindow
        let next: NSWindow
        if let idx = windows.firstIndex(where: { $0 === key }) {
            next = windows[(idx + 1) % windows.count]
        } else {
            next = windows.first!
        }
        next.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func renameWindows() {
        for wc in windowControllers {
            if let viewer = wc.window?.contentViewController as? ViewerViewController {
                viewer.applyLocalization()
            }
        }
    }

    @objc private func openSettings(_ sender: Any?) {
        SettingsWindowController.shared.showWindow(nil)
    }

    @objc func showShortcuts(_ sender: Any?) {
        ShortcutsWindowController.shared.showWindow(nil)
    }

    @objc func showAbout(_ sender: Any?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "QuMeV",
            .applicationVersion: version,
            .credits: NSAttributedString(string: L10n.t("about.credits")),
        ])
    }
}

extension AppDelegate: NSMenuDelegate {
    /// Translates menu items that AppKit injects into the Window menu (full screen, tiling,
    /// move & resize, tab items, ...) which otherwise follow the system language.
    static func localizeSystemMenuItems(in menu: NSMenu) {
        let russian = L10n.isRussian
        let table: [String: String] = russian ? [
            "Enter Full Screen": "Во весь экран",
            "Exit Full Screen": "Выйти из полноэкранного режима",
            "Toggle Full Screen": "Полноэкранный режим",
            "Fill": "Заполнить",
            "Center": "По центру",
            "Zoom": "Масштабировать",
            "Move & Resize": "Переместить и изменить размер",
            "Move Window to Left Side of Screen": "Окно в левую половину экрана",
            "Move Window to Right Side of Screen": "Окно в правую половину экрана",
            "Left": "Влево",
            "Right": "Вправо",
            "Top": "Вверх",
            "Bottom": "Вниз",
            "Move Left": "Переместить влево",
            "Move Right": "Переместить вправо",
            "Return to Previous Size": "Вернуть прежний размер",
            "Remove Window from Set": "Убрать окно из набора",
            "Move Tab to New Window": "Вкладку в новое окно",
            "Move & Resize Window": "Переместить и изменить размер",
            "Full Screen": "Во весь экран",
            "Enter Full Screen Tile": "Во весь экран",
            "Merge All Windows": "Объединить все окна",
            "Add Tab": "Добавить вкладку",
            "Bring All to Front": "Все на передний план",
            "Minimize": "Свернуть",
            "Zoom Selection": "Увеличить выделенное",
            "Full Screen Tile": "Заполнить экран",
            "Move to Left Side of Screen": "В левую половину экрана",
            "Move to Right Side of Screen": "В правую половину экрана",
            "Show Previous Tab": "Предыдущая вкладка",
            "Show Next Tab": "Следующая вкладка",
        ] : [
            "Во весь экран": "Enter Full Screen",
            "Выйти из полноэкранного режима": "Exit Full Screen",
            "Полноэкранный режим": "Toggle Full Screen",
            "Заполнить": "Fill",
            "По центру": "Center",
            "Масштабировать": "Zoom",
            "Переместить и изменить размер": "Move & Resize",
            "Окно в левую половину экрана": "Move Window to Left Side of Screen",
            "Окно в правую половину экрана": "Move Window to Right Side of Screen",
            "Влево": "Left",
            "Вправо": "Right",
            "Вверх": "Top",
            "Вниз": "Bottom",
            "Переместить влево": "Move Left",
            "Переместить вправо": "Move Right",
            "Вернуть прежний размер": "Return to Previous Size",
            "Убрать окно из набора": "Remove Window from Set",
            "Вкладку в новое окно": "Move Tab to New Window",
            "Объединить все окна": "Merge All Windows",
            "Добавить вкладку": "Add Tab",
            "Все на передний план": "Bring All to Front",
            "Свернуть": "Minimize",
            "Увеличить выделенное": "Zoom Selection",
            "В левую половину экрана": "Move to Left Side of Screen",
            "В правую половину экрана": "Move to Right Side of Screen",
            "Предыдущая вкладка": "Show Previous Tab",
            "Следующая вкладка": "Show Next Tab",
        ]
        // Tiling-related items injected by AppKit that should not be shown at all.
        let removedTitles: Set<String> = [
            "Move & Resize", "Move & Resize Window",
            "Переместить и изменить размер",
            "Fill", "Заполнить",
            "Full Screen Tile", "Заполнить экран",
            "Enter Full Screen Tile",
            "Fill Window", "Заполнить окно",
        ]
        var toRemove: [NSMenuItem] = []
        for item in menu.items {
            if removedTitles.contains(item.title) {
                toRemove.append(item)
                continue
            }
            if let sub = item.submenu {
                localizeSystemMenuItems(in: sub)
            }
            if let translated = table[item.title] {
                item.title = translated
            }
        }
        for item in toRemove {
            menu.removeItem(item)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === NSApp.windowsMenu || menu.identifier?.rawValue == "viewMenu" {
            Self.localizeSystemMenuItems(in: menu)
            return
        }
        let current = ViewerModel.SortOrder.saved
        var handledSort = false
        for item in menu.items {
            if let raw = item.representedObject as? String, let order = ViewerModel.SortOrder(rawValue: raw) {
                item.state = order == current ? .on : .off
                handledSort = true
            }
        }
        if handledSort { return }
        if menu.identifier?.rawValue == "openRecentMenu" {
            menu.removeAllItems()
            let urls = Self.recentURLs()
            if urls.isEmpty {
                let item = NSMenuItem(title: L10n.t("menu.noRecent"), action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            } else {
                for url in urls {
                    let item = NSMenuItem(title: url.lastPathComponent + "  —  " + url.deletingLastPathComponent().path, action: #selector(openRecent(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = url.path
                    menu.addItem(item)
                }
                menu.addItem(.separator())
                let clear = NSMenuItem(title: L10n.t("menu.clearRecent"), action: #selector(clearRecent(_:)), keyEquivalent: "")
                clear.target = self
                menu.addItem(clear)
            }
        }
    }
}

// MARK: - Model

@MainActor
final class ViewerModel: NSObject {
    static var defaultSlideshowInterval: TimeInterval {
        let v = UserDefaults.standard.double(forKey: "DefaultSlideshowInterval")
        return v > 0 ? v : 3
    }

    @objc dynamic var slideshowInterval: TimeInterval = ViewerModel.defaultSlideshowInterval {
        didSet {
            slideshowInterval = max(0.5, min(3600, slideshowInterval))
            restartSlideshowTask()
        }
    }

    @objc dynamic private(set) var url: URL?
    private(set) var items: [URL] = []
    private(set) var index: Int = 0
    private(set) var isSlideshow = false
    private(set) var rotations: [URL: Int] = [:]

    let player = AVPlayer()

    private var slideshowTask: Task<Void, Never>?
    private var slideshowOrder: [Int] = []
    private var slideshowPosition = 0

    enum Pref {
        static let shuffleKey = "SlideshowShuffle"
        static let repeatKey = "SlideshowRepeat"
        static let crossfadeKey = "SlideshowCrossfade"
        static var defaults: UserDefaults { UserDefaults.standard }
    }

    @objc dynamic var slideshowShuffle: Bool {
        get { Self.Pref.defaults.bool(forKey: Self.Pref.shuffleKey) }
        set { Self.Pref.defaults.set(newValue, forKey: Self.Pref.shuffleKey) }
    }

    @objc dynamic var slideshowRepeat: Bool {
        get { Self.Pref.defaults.object(forKey: Self.Pref.repeatKey) == nil ? true : Self.Pref.defaults.bool(forKey: Self.Pref.repeatKey) }
        set { Self.Pref.defaults.set(newValue, forKey: Self.Pref.repeatKey) }
    }

    @objc dynamic var slideshowTransition: Bool {
        get { Self.Pref.defaults.object(forKey: Self.Pref.crossfadeKey) == nil ? true : Self.Pref.defaults.bool(forKey: Self.Pref.crossfadeKey) }
        set { Self.Pref.defaults.set(newValue, forKey: Self.Pref.crossfadeKey) }
    }

    private var savedShuffleEnabled: Bool { slideshowShuffle }

    var current: URL? {
        guard items.indices.contains(index) else { return nil }
        return items[index]
    }

    var currentFolder: URL? {
        current?.deletingLastPathComponent()
    }

    var isVideo: Bool {
        guard let current else { return false }
        return Self.videoExtensions.contains(current.pathExtension.lowercased())
    }

    var positionLabel: String {
        guard !items.isEmpty else { return "" }
        return "\(index + 1) / \(items.count)"
    }

    static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "heic", "heif", "webp",
        "bmp", "tiff", "tif", "jp2", "avif", "ico", "psd",
        "exr", "hdr", "jp2", "jpx", "pcx", "tga", "sgi",
        // camera RAW formats supported by ImageIO
        "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf", "sr2",
        "dng", "raf", "orf", "rw2", "pef", "srw", "x3f", "3fr",
        "erf", "kdc", "mrw", "rwl", "dcr", "mos", "iiq",
    ]
    static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mpg", "mpeg",
    ]

    enum SortOrder: String, CaseIterable {
        case name, dateModified, size, ext

        static var saved: SortOrder {
            if let raw = UserDefaults.standard.string(forKey: "SortOrder"),
               let order = SortOrder(rawValue: raw) {
                return order
            }
            return .name
        }

    }

    private(set) var sortOrder: SortOrder = .saved

    override init() {
        super.init()
    }

    func sortURLs(_ urls: [URL]) -> [URL] {
        switch sortOrder {
        case .name:
            return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        case .dateModified:
            return urls.sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if a != b { return a > b }
                return $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
        case .size:
            return urls.sorted {
                let a = (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                let b = (try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if a != b { return a > b }
                return $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
        case .ext:
            return urls.sorted {
                let ea = $0.pathExtension.lowercased()
                let eb = $1.pathExtension.lowercased()
                if ea != eb { return ea < eb }
                return $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
        }
    }

    func setSortOrder(_ order: SortOrder) {
        guard order != sortOrder else { return }
        sortOrder = order
        UserDefaults.standard.set(order.rawValue, forKey: "SortOrder")
        guard !items.isEmpty else { return }
        let current = url
        items = sortURLs(items)
        if let current, let idx = items.firstIndex(of: current) {
            index = idx
        }
        url = items[index]
        onItemsReordered?()
    }

    var onItemsReordered: (() -> Void)?

    func open(url: URL) {
        let folder = url.deletingLastPathComponent()
        let media = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let filtered = sortURLs(media.filter {
            let ext = $0.pathExtension.lowercased()
            return Self.imageExtensions.contains(ext) || Self.videoExtensions.contains(ext)
        })

        guard !filtered.isEmpty else { return }
        items = filtered
        index = filtered.firstIndex { Self.isSameLocation($0, url) } ?? 0
        self.url = filtered[index]
        loadCurrent()
    }

    /// Compares file URLs by resolved path: `/var/…` and `/private/var/…`, or a path through a
    /// symlinked folder, name the same file even though the URLs are not equal.
    nonisolated static func isSameLocation(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b else { return false }
        if a == b { return true }
        return canonicalPath(a) == canonicalPath(b)
    }

    /// Resolves symlinks in the parent folder, so the result is stable even when the item itself
    /// no longer exists (resolvingSymlinksInPath leaves paths to missing files untouched).
    private nonisolated static func canonicalPath(_ url: URL) -> String {
        let std = url.standardizedFileURL
        let parent = std.deletingLastPathComponent().resolvingSymlinksInPath()
        return parent.appendingPathComponent(std.lastPathComponent).path
    }

    func advance(_ delta: Int) {
        guard !items.isEmpty else { return }
        index = (index + delta + items.count) % items.count
        url = items[index]
        loadCurrent()
    }

    func select(url: URL) {
        guard let idx = items.firstIndex(where: { Self.isSameLocation($0, url) }) else { return }
        index = idx
        self.url = items[idx]
        loadCurrent()
    }

    /// Deletes the current file to Trash. Returns true if deleted.
    @discardableResult
    func deleteCurrent() -> Bool {
        guard let url else { return false }
        let wasIndex = index
        var trashResult: NSURL?
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashResult)
        } catch {
            NSSound.beep()
            return false
        }
        items.remove(at: wasIndex)
        rotations[url] = nil
        thumbnailCleared?(url)
        pushUndo(.delete(url: url, trashURL: trashResult as URL?, originalIndex: wasIndex))

        guard !items.isEmpty else {
            index = 0
            self.url = nil
            player.pause()
            player.replaceCurrentItem(with: nil)
            return true
        }

        index = min(wasIndex, items.count - 1)
        self.url = items[index]
        loadCurrent()
        return true
    }

    var thumbnailCleared: ((URL) -> Void)?

    // MARK: - Document undo/redo (rotate, delete, overwrite)

    enum DocumentEdit {
        case rotate(url: URL, deltaDegrees: Int)
        case delete(url: URL, trashURL: URL?, originalIndex: Int)
        case overwrite(url: URL, oldBackup: URL, newCopy: URL)
    }

    private var undoStack: [DocumentEdit] = []
    private var redoStack: [DocumentEdit] = []
    private let undoLimit = 20

    var canUndoDocument: Bool { !undoStack.isEmpty }
    var canRedoDocument: Bool { !redoStack.isEmpty }
    var documentHistoryChanged: (() -> Void)?

    private func pushUndo(_ edit: DocumentEdit) {
        undoStack.append(edit)
        if undoStack.count > undoLimit {
            let dropped = undoStack.removeFirst()
            Self.deleteBackups(of: dropped)
        }
        for old in redoStack { Self.deleteBackups(of: old) }
        redoStack.removeAll()
        documentHistoryChanged?()
    }

    /// Deletes any temporary backup files referenced by an edit record.
    static func deleteBackups(of edit: DocumentEdit) {
        if case .overwrite(_, let oldBackup, let newCopy) = edit {
            try? FileManager.default.removeItem(at: oldBackup)
            try? FileManager.default.removeItem(at: newCopy)
        }
    }

    /// Removes all undo backup files (call on startup or termination).
    static func cleanupUndoBackups() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QuMeV-Undo", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    /// Called when a window is closed: drops its history and removes backup files.
    func clearDocumentHistory() {
        for edit in undoStack { Self.deleteBackups(of: edit) }
        for edit in redoStack { Self.deleteBackups(of: edit) }
        undoStack.removeAll()
        redoStack.removeAll()
    }

    @discardableResult
    func undo() -> Bool {
        guard let edit = undoStack.popLast() else { return false }
        let ok = apply(edit, forward: false)
        if ok { redoStack.append(edit) }
        documentHistoryChanged?()
        return ok
    }

    @discardableResult
    func redo() -> Bool {
        guard let edit = redoStack.popLast() else { return false }
        let ok = apply(edit, forward: true)
        if ok { undoStack.append(edit) }
        documentHistoryChanged?()
        return ok
    }

    private func apply(_ edit: DocumentEdit, forward: Bool) -> Bool {
        switch edit {
        case .rotate(let url, let delta):
            let degrees = forward ? delta : -delta
            guard Self.persistRotation(to: url, deltaDegrees: degrees) else { return false }
            rotations[url] = nil
            if self.url == url { rotationPersisted?(url) }
            return true

        case .delete(let url, let trashURL, let originalIndex):
            if forward {
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                } catch { return false }
                if let idx = items.firstIndex(of: url) { items.remove(at: idx) }
                if self.url == url {
                    if items.isEmpty {
                        index = 0
                        self.url = nil
                        player.pause()
                        player.replaceCurrentItem(with: nil)
                    } else {
                        index = min(originalIndex, items.count - 1)
                        self.url = items[index]
                        loadCurrent()
                    }
                }
                return true
            } else {
                guard let trashURL else { return false }
                do {
                    try FileManager.default.moveItem(at: trashURL, to: url)
                } catch { return false }
                let idx = min(originalIndex, items.count)
                if !items.contains(url) { items.insert(url, at: idx) }
                index = idx
                self.url = url
                loadCurrent()
                return true
            }

        case .overwrite(let url, let oldBackup, let newCopy):
            let source = forward ? newCopy : oldBackup
            let tmp = url.deletingLastPathComponent().appendingPathComponent(".qumev-undo-\(UUID().uuidString).\(url.pathExtension)")
            do {
                try FileManager.default.copyItem(at: source, to: tmp)
                _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
            } catch {
                try? FileManager.default.removeItem(at: tmp)
                return false
            }
            if self.url == url { rotationPersisted?(url) }
            return true
        }
    }

    /// Creates a backup copy of the file before it is overwritten, and returns a temp copy of
    /// the new content to register the edit for undo/redo. Call right before replacing the file.
    func registerOverwrite(url: URL, fileAt newFileURL: URL) -> DocumentEdit? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QuMeV-Undo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let ext = url.pathExtension
        let oldBackup = dir.appendingPathComponent("old-\(id).\(ext)")
        let newCopy = dir.appendingPathComponent("new-\(id).\(ext)")
        do {
            try FileManager.default.copyItem(at: url, to: oldBackup)
            try FileManager.default.copyItem(at: newFileURL, to: newCopy)
        } catch {
            return nil
        }
        return .overwrite(url: url, oldBackup: oldBackup, newCopy: newCopy)
    }

    func registerEdit(_ edit: DocumentEdit) {
        pushUndo(edit)
    }

    func toggleSlideshow() {
        isSlideshow.toggle()
        if isSlideshow {
            prepareSlideshowOrder()
        }
        restartSlideshowTask()
        if !isSlideshow {
            player.pause()
        }
        slideshowStateChanged?()
    }

    var slideshowStateChanged: (() -> Void)?

    private func prepareSlideshowOrder() {
        guard !items.isEmpty else { return }
        var indices = Array(items.indices)
        if slideshowShuffle {
            let currentIdx = index
            indices.removeAll { $0 == currentIdx }
            indices.shuffle()
            indices.insert(currentIdx, at: 0)
        } else if items.indices.contains(index) {
            // rotate so the current item is first
            indices = Array(indices[index...]) + Array(indices[..<index])
        }
        slideshowOrder = indices
        slideshowPosition = 0
    }

    private func resyncSlideshowPosition() {
        guard !slideshowOrder.isEmpty else { prepareSlideshowOrder(); return }
        if let pos = slideshowOrder.firstIndex(of: index), slideshowOrder.count == items.count {
            slideshowPosition = pos
        } else {
            prepareSlideshowOrder()
        }
    }

    /// Advances to the next slideshow item; returns false when the show has ended.
    private func slideshowAdvance() -> Bool {
        guard !items.isEmpty else { return false }
        if slideshowOrder.isEmpty { prepareSlideshowOrder() }
        slideshowPosition += 1
        if slideshowPosition >= slideshowOrder.count {
            if slideshowRepeat {
                slideshowPosition = 0
                if slideshowShuffle { prepareSlideshowOrder(); slideshowPosition = 0 }
            } else {
                return false
            }
        }
        guard slideshowOrder.indices.contains(slideshowPosition) else { return false }
        let target = slideshowOrder[slideshowPosition]
        guard items.indices.contains(target) else { return false }
        index = target
        url = items[index]
        loadCurrent()
        return true
    }

    func stopSlideshowIfNeeded() {
        guard isSlideshow else { return }
        isSlideshow = false
        slideshowTask?.cancel()
        slideshowTask = nil
        player.pause()
        slideshowStateChanged?()
    }

    var rotationAngle: Int {
        guard let url else { return 0 }
        return rotations[url] ?? 0
    }

    func rotate(_ degrees: Int) {
        guard let url, !isVideo else { return }
        let delta = rotations[url, default: 0] + degrees
        guard Self.persistRotation(to: url, deltaDegrees: delta) else {
            rotations[url] = Self.normalizedAngle(delta)
            return
        }
        // The file's EXIF orientation now reflects the new rotation;
        // drop the in-session overlay so the image is not rotated twice.
        rotations[url] = nil
        pushUndo(.rotate(url: url, deltaDegrees: degrees))
        rotationPersisted?(url)
    }

    var rotationPersisted: ((URL) -> Void)?

    static func normalizedAngle(_ degrees: Int) -> Int {
        ((degrees % 360) + 360) % 360
    }

    /// Rotation (in clockwise degrees) implied by an EXIF orientation value.
    static func rotationDegrees(forOrientation orientation: Int) -> Int {
        switch orientation {
        case 3, 4: return 180
        case 5, 6: return 90
        case 7, 8: return 270
        default: return 0
        }
    }

    static func orientation(forRotationDegrees degrees: Int) -> Int {
        switch normalizedAngle(degrees) {
        case 90: return 6
        case 180: return 3
        case 270: return 8
        default: return 1
        }
    }

    /// Rewrites only the EXIF orientation metadata (no re-encoding of pixels).
    @discardableResult
    private static func persistRotation(to url: URL, deltaDegrees: Int) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let uti = CGImageSourceGetType(source) else { return false }
        // GIF has no orientation metadata; fall back to in-memory rotation.
        if (uti as String) == "com.compuserve.gif" { return false }

        let currentOrientation: Int
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let value = props[kCGImagePropertyOrientation] as? Int {
            currentOrientation = value
        } else {
            currentOrientation = 1
        }
        let newOrientation = orientation(forRotationDegrees: rotationDegrees(forOrientation: currentOrientation) + deltaDegrees)

        var props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        props[kCGImagePropertyOrientation] = newOrientation
        if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = newOrientation
            props[kCGImagePropertyTIFFDictionary] = tiff
        }

        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension.isEmpty ? "tmp" : url.pathExtension
        let tempURL = folder.appendingPathComponent(".qumev-rotate-\(UUID().uuidString).\(ext)")
        guard let dest = CGImageDestinationCreateWithURL(tempURL as CFURL, uti, 1, nil) else { return false }
        CGImageDestinationAddImageFromSource(dest, source, 0, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tempURL)
            return false
        }
        do {
            try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            return false
        }
        return true
    }

    private func loadCurrent() {
        restartSlideshowTask()
        guard let current else { return }
        if isVideo {
            let item = AVPlayerItem(url: current)
            player.replaceCurrentItem(with: item)
            player.play()
        } else {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
    }

    private func restartSlideshowTask() {
        slideshowTask?.cancel()
        slideshowTask = nil
        guard isSlideshow else { return }
        resyncSlideshowPosition()
        slideshowTask = Task { [weak self] in
            await self?.runSlideshow()
        }
    }

    private func runSlideshow() async {
        while !Task.isCancelled, !items.isEmpty {
            if isVideo {
                await waitForVideoEnd()
            } else {
                try? await Task.sleep(for: .seconds(slideshowInterval))
            }
            guard !Task.isCancelled else { return }
            if !slideshowAdvance() {
                stopSlideshowIfNeeded()
                return
            }
        }
    }

    private func waitForVideoEnd() async {
        guard let item = player.currentItem else { return }
        let duration = item.duration.seconds
        guard duration.isFinite, duration > 0 else {
            try? await Task.sleep(for: .seconds(slideshowInterval))
            return
        }
        let end = CMTime(seconds: duration - 0.05, preferredTimescale: item.duration.timescale)
        while !Task.isCancelled, player.currentTime() < end,
              player.timeControlStatus != .paused {
            try? await Task.sleep(for: .seconds(0.2))
        }
        try? await Task.sleep(for: .seconds(0.5))
    }
}

// MARK: - View controller

final class ViewerViewController: NSViewController {
    let model = ViewerModel()

    private let mediaContainer = NSView()
    private let scrollView = NSScrollView()
    private let documentView = NSView()
    private let imageView = ZoomableImageView()
    private let playerView = AVPlayerView()
    private let zoomInButton = NSButton(image: NSImage(systemSymbolName: "plus.magnifyingglass", accessibilityDescription: "Zoom In")!, target: nil, action: nil)
    private let actualSizeButton = NSButton(image: NSImage(systemSymbolName: "1.magnifyingglass", accessibilityDescription: "Actual Size")!, target: nil, action: nil)
    private let zoomOutButton = NSButton(image: NSImage(systemSymbolName: "minus.magnifyingglass", accessibilityDescription: "Zoom Out")!, target: nil, action: nil)
    private let zoomLabel = NSTextField(labelWithString: "")
    private let videoTimeLabel = NSTextField(labelWithString: "")
    private let slideshowProgress = NSProgressIndicator()
    private enum FitMode { case fit, actual }
    private var fitMode: FitMode = .fit
    private var savedFitMode: FitMode = .fit
    private var savedZoomScale: CGFloat = 1
    private var savedScrollOrigin: NSPoint = .zero
    private let emptyState = NSButton(title: "Open Media…", target: nil, action: nil)
    private let prevButton = NSButton(image: NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Previous")!, target: nil, action: nil)
    private let nextButton = NSButton(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Next")!, target: nil, action: nil)
    private let positionLabel = NSTextField(labelWithString: "")
    private let nameLabel = NSTextField(labelWithString: "")
    private let slideshowButton = NSButton(image: NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Slideshow")!, target: nil, action: nil)
    private let rotateLeftButton = NSButton(image: NSImage(systemSymbolName: "rotate.left", accessibilityDescription: "Rotate Left")!, target: nil, action: nil)
    private let rotateRightButton = NSButton(image: NSImage(systemSymbolName: "rotate.right", accessibilityDescription: "Rotate Right")!, target: nil, action: nil)
    private let previewToggleButton = NSButton(image: NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: "Toggle Preview")!, target: nil, action: nil)
    private let deleteButton = NSButton(image: NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete")!, target: nil, action: nil)
    private let markupToggleButton = NSButton(image: NSImage(systemSymbolName: "pencil.tip.crop.circle", accessibilityDescription: "Markup")!, target: nil, action: nil)
    private let infoButton = NSButton(image: NSImage(systemSymbolName: "info.circle", accessibilityDescription: "Inspector")!, target: nil, action: nil)
    private let loupeButton = NSButton(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Loupe")!, target: nil, action: nil)
    private let intervalCombo = NSComboBox()

    private let canvas = MarkupCanvasView()
    private let cropOverlay = CropOverlayView()
    private var isCropping = false
    private var cropTargetURL: URL?
    private let cropHint = NSTextField(labelWithString: "")
    private let markupPanel = NSStackView()
    private var markupHeightConstraint: NSLayoutConstraint!
    private var barHeightConstraint: NSLayoutConstraint!
    private var isMarkupVisible = false
    private var annotations: [URL: [MarkupStroke]] = [:]
    private var markupToolButtons: [MarkupTool: NSButton] = [:]
    private let colorWell = NSColorWell()
    private let textColorWell = NSColorWell()
    private let lineWidthSlider = NSSlider(value: 3, minValue: 1, maxValue: 20, target: nil, action: nil)
    private let undoMarkupButton = NSButton(image: NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Undo")!, target: nil, action: nil)
    private let redoMarkupButton = NSButton(image: NSImage(systemSymbolName: "arrow.uturn.forward", accessibilityDescription: "Redo")!, target: nil, action: nil)
    private let fontPopup = NSPopUpButton()
    private let fontSizeCombo = NSComboBox()
    private let clearMarkupButton = NSButton(title: "Clear", target: nil, action: nil)
    private let doneMarkupButton = NSButton(title: "Done", target: nil, action: nil)
    private var languageObserver: NSObjectProtocol?
    private var clickGesture: NSClickGestureRecognizer?
    private var infoPopover: NSPopover?
    private weak var playerSingleClick: NSClickGestureRecognizer?
    private weak var imageDoubleClickGesture: NSClickGestureRecognizer?
    private var exportQuality: Double = 0.92
    private var timeObserverToken: Any?
    private var progressTask: Task<Void, Never>?
    private var progressValue: Double = 0
    private var magnifyStartZoom: CGFloat = 1
    private var isPinching = false
    private var rotateAccumulated: CGFloat = 0
    private weak var playerDoubleClick: NSClickGestureRecognizer?

    private let barView = NSStackView()
    private let previewPanel = NSView()
    private let previewScroll = HorizontalScrollView()
    private let thumbnailStack = NSStackView()
    private var previewHeightConstraint: NSLayoutConstraint!
    private var thumbnailCache: [URL: NSImage] = [:]
    private var thumbnailButtons: [URL: NSButton] = [:]
    private let thumbHeight: CGFloat = 64

    private var urlObservation: NSKeyValueObservation?
    private var intervalObservation: NSKeyValueObservation?
    private var keyMonitor: Any?
    private var swipeMonitor: Any?
    private var isPreviewVisible = UserDefaults.standard.object(forKey: "PreviewVisibleDefault") == nil ? true : UserDefaults.standard.bool(forKey: "PreviewVisibleDefault")
    private var currentImage: NSImage?
    private var displayedURL: URL?
    private let imageLoader = ImageLoader()
    private var lastRefreshURL: URL?
    private var zoomScale: CGFloat = 1
    private var fullScreenObservers: [NSObjectProtocol] = []
    private var fullScreenBarsHidden = false
    private var mouseMoveMonitor: Any?
    private var barsHideToken: UUID?

    override func loadView() {
        let root = KeyCatcher(frame: NSRect(x: 0, y: 0, width: 1100, height: 750))
        root.viewerController = self

        mediaContainer.translatesAutoresizingMaskIntoConstraints = false

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.animates = true
        imageView.translatesAutoresizingMaskIntoConstraints = true
        imageView.autoresizingMask = []

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .controlBackgroundColor
        scrollView.borderType = .noBorder
        documentView.translatesAutoresizingMaskIntoConstraints = true
        documentView.autoresizingMask = []
        documentView.addSubview(imageView)
        scrollView.documentView = documentView
        scrollView.allowsMagnification = false
        scrollView.autoresizesSubviews = false

        cropOverlay.translatesAutoresizingMaskIntoConstraints = true
        cropOverlay.autoresizingMask = [.width, .height]
        cropOverlay.isHidden = true
        cropOverlay.controller = self
        imageView.addSubview(cropOverlay)
        cropOverlay.onSelectionChanged = { [weak self] _ in
            self?.updateCropHint()
            self?.cropOverlay.invalidateCursor()
        }

        canvas.translatesAutoresizingMaskIntoConstraints = true
        canvas.autoresizingMask = [.width, .height]
        canvas.isHidden = true
        imageView.addSubview(canvas)
        canvas.onLoupeZoom = { [weak self] factor, pointInCanvas in
            guard let self, !self.isPinching else { return }
            let clipView = self.scrollView.contentView
            // canvas is flipped (top-left origin) and matches imageView bounds;
            // convert through documentView coordinates, then make anchor relative to visible rect
            let docPoint = self.imageView.convert(pointInCanvas, to: self.documentView)
            let anchor = NSPoint(
                x: docPoint.x - clipView.bounds.origin.x,
                y: docPoint.y - clipView.bounds.origin.y
            )
            self.zoomAt(factor: factor, anchorInContainer: anchor)
        }
        canvas.onLoupePan = { [weak self] delta in
            guard let self else { return }
            let clipView = self.scrollView.contentView
            let origin = clipView.bounds.origin
            // canvas drag right/down -> content follows cursor
            var newOrigin = NSPoint(x: origin.x - delta.width, y: origin.y + delta.height)
            let maxX = max(0, self.documentView.frame.width - clipView.bounds.width)
            let maxY = max(0, self.documentView.frame.height - clipView.bounds.height)
            newOrigin.x = min(max(0, newOrigin.x), maxX)
            newOrigin.y = min(max(0, newOrigin.y), maxY)
            clipView.scroll(to: newOrigin)
            self.scrollView.reflectScrolledClipView(clipView)
        }

        for button in [zoomInButton, actualSizeButton, zoomOutButton] {
            button.isBordered = false
            button.translatesAutoresizingMaskIntoConstraints = false
        }
        zoomInButton.target = self
        zoomInButton.action = #selector(zoomIn(_:))
        actualSizeButton.target = self
        actualSizeButton.action = #selector(actualSize(_:))
        zoomOutButton.target = self
        zoomOutButton.action = #selector(zoomOut(_:))
        zoomInButton.isEnabled = false
        actualSizeButton.isEnabled = false
        zoomOutButton.isEnabled = false

        playerView.controlsStyle = .default
        playerView.player = model.player
        playerView.translatesAutoresizingMaskIntoConstraints = false
        let playerClick = NSClickGestureRecognizer(target: self, action: #selector(playerClicked(_:)))
        playerClick.numberOfClicksRequired = 1
        playerClick.delegate = self
        playerView.addGestureRecognizer(playerClick)
        let playerDoubleClick = NSClickGestureRecognizer(target: self, action: #selector(playerDoubleClicked(_:)))
        playerDoubleClick.numberOfClicksRequired = 2
        playerDoubleClick.delegate = self
        playerView.addGestureRecognizer(playerDoubleClick)
        self.playerSingleClick = playerClick
        self.playerDoubleClick = playerDoubleClick

        emptyState.bezelStyle = .rounded
        emptyState.target = self
        emptyState.action = #selector(openPanel(_:))
        emptyState.translatesAutoresizingMaskIntoConstraints = false

        for button in [prevButton, nextButton, slideshowButton, rotateLeftButton, rotateRightButton, previewToggleButton, deleteButton, zoomInButton, actualSizeButton, zoomOutButton] {
            button.isBordered = false
            button.translatesAutoresizingMaskIntoConstraints = false
        }
        prevButton.target = self
        prevButton.action = #selector(previous(_:))
        nextButton.target = self
        nextButton.action = #selector(next(_:))
        slideshowButton.target = self
        slideshowButton.action = #selector(toggleSlideshow(_:))
        rotateLeftButton.target = self
        rotateLeftButton.action = #selector(rotateLeft(_:))
        rotateRightButton.target = self
        rotateRightButton.action = #selector(rotateRight(_:))
        previewToggleButton.target = self
        previewToggleButton.action = #selector(togglePreview(_:))
        deleteButton.target = self
        deleteButton.action = #selector(deleteCurrent(_:))
        prevButton.isEnabled = false
        nextButton.isEnabled = false
        rotateLeftButton.isEnabled = false
        rotateRightButton.isEnabled = false
        previewToggleButton.isEnabled = false
        deleteButton.isEnabled = false

        positionLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.lineBreakMode = .byTruncatingMiddle

        intervalCombo.translatesAutoresizingMaskIntoConstraints = false
        intervalCombo.usesDataSource = false
        intervalCombo.completes = false
        intervalCombo.intercellSpacing = NSSize(width: 0, height: 6)
        intervalCombo.addItems(withObjectValues: ["3", "5", "10"])
        intervalCombo.stringValue = String(Int(model.slideshowInterval))
        intervalCombo.delegate = self
        intervalCombo.target = self
        intervalCombo.action = #selector(intervalEdited(_:))
        intervalCombo.setContentCompressionResistancePriority(.required, for: .horizontal)
        intervalCombo.setContentHuggingPriority(.required, for: .horizontal)

        videoTimeLabel.translatesAutoresizingMaskIntoConstraints = false
        videoTimeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        videoTimeLabel.textColor = .secondaryLabelColor
        slideshowProgress.translatesAutoresizingMaskIntoConstraints = false
        slideshowProgress.isIndeterminate = false
        slideshowProgress.minValue = 0
        slideshowProgress.maxValue = 1
        slideshowProgress.controlSize = .small
        slideshowProgress.style = .bar
        slideshowProgress.isHidden = true
        slideshowProgress.widthAnchor.constraint(equalToConstant: 80).isActive = true
        zoomLabel.translatesAutoresizingMaskIntoConstraints = false
        zoomLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        zoomLabel.textColor = .secondaryLabelColor
        zoomLabel.alignment = .right
        for view in [prevButton, positionLabel, nextButton, rotateLeftButton, rotateRightButton, zoomOutButton, actualSizeButton, zoomInButton, zoomLabel, loupeButton, slideshowProgress, videoTimeLabel, NSView(), nameLabel, NSView(), infoButton, markupToggleButton, intervalCombo, previewToggleButton, deleteButton, slideshowButton] {
            barView.addArrangedSubview(view)
        }
        barView.orientation = .horizontal
        barView.spacing = 12
        barView.translatesAutoresizingMaskIntoConstraints = false

        for button in [markupToggleButton, infoButton, loupeButton] {
            button.isBordered = false
            button.translatesAutoresizingMaskIntoConstraints = false
        }
        markupToggleButton.target = self
        markupToggleButton.action = #selector(toggleMarkup(_:))
        infoButton.target = self
        infoButton.action = #selector(showInfo(_:))
        loupeButton.target = self
        loupeButton.action = #selector(toggleLoupe(_:))
        markupToggleButton.isEnabled = false
        infoButton.isEnabled = false
        loupeButton.isEnabled = false
        markupToggleButton.setButtonType(.toggle)
        loupeButton.setButtonType(.toggle)

        buildMarkupPanel()

        previewPanel.translatesAutoresizingMaskIntoConstraints = false
        previewPanel.wantsLayer = true
        previewPanel.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.6).cgColor

        thumbnailStack.orientation = .horizontal
        thumbnailStack.spacing = 6
        thumbnailStack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        thumbnailStack.translatesAutoresizingMaskIntoConstraints = false

        previewScroll.hasVerticalScroller = false
        previewScroll.hasHorizontalScroller = true
        previewScroll.autohidesScrollers = true
        previewScroll.drawsBackground = false
        previewScroll.documentView = thumbnailStack
        previewScroll.translatesAutoresizingMaskIntoConstraints = false
        thumbnailStack.widthAnchor.constraint(greaterThanOrEqualTo: previewScroll.contentView.widthAnchor).isActive = true

        root.addSubview(mediaContainer)
        root.addSubview(previewPanel)
        root.addSubview(markupPanel)
        root.addSubview(barView)
        mediaContainer.addSubview(scrollView)
        mediaContainer.addSubview(playerView)
        mediaContainer.addSubview(emptyState)
        previewPanel.addSubview(previewScroll)

        previewHeightConstraint = previewPanel.heightAnchor.constraint(equalToConstant: thumbHeight + 8)
        previewHeightConstraint.isActive = true
        previewPanel.isHidden = true

        markupPanel.translatesAutoresizingMaskIntoConstraints = false
        markupPanel.orientation = .horizontal
        markupPanel.spacing = 10
        markupPanel.isHidden = true
        markupHeightConstraint = markupPanel.heightAnchor.constraint(equalToConstant: 0)
        markupHeightConstraint.isActive = true
        barHeightConstraint = barView.heightAnchor.constraint(equalToConstant: 28)
        barHeightConstraint.isActive = true

        NSLayoutConstraint.activate([
            mediaContainer.topAnchor.constraint(equalTo: root.topAnchor),
            mediaContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            mediaContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            previewPanel.topAnchor.constraint(equalTo: mediaContainer.bottomAnchor),
            previewPanel.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            previewPanel.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            markupPanel.topAnchor.constraint(equalTo: previewPanel.bottomAnchor),
            markupPanel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            markupPanel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            barView.topAnchor.constraint(equalTo: markupPanel.bottomAnchor),
            barView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            barView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            barView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6),
            intervalCombo.widthAnchor.constraint(equalToConstant: 44),

            previewScroll.topAnchor.constraint(equalTo: previewPanel.topAnchor),
            previewScroll.bottomAnchor.constraint(equalTo: previewPanel.bottomAnchor),
            previewScroll.leadingAnchor.constraint(equalTo: previewPanel.leadingAnchor),
            previewScroll.trailingAnchor.constraint(equalTo: previewPanel.trailingAnchor),
            thumbnailStack.topAnchor.constraint(equalTo: previewPanel.topAnchor),
            thumbnailStack.bottomAnchor.constraint(equalTo: previewPanel.bottomAnchor),
            thumbnailStack.leadingAnchor.constraint(equalTo: previewPanel.leadingAnchor),

            scrollView.topAnchor.constraint(equalTo: mediaContainer.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: mediaContainer.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: mediaContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: mediaContainer.trailingAnchor),

            playerView.topAnchor.constraint(equalTo: mediaContainer.topAnchor),
            playerView.bottomAnchor.constraint(equalTo: mediaContainer.bottomAnchor),
            playerView.leadingAnchor.constraint(equalTo: mediaContainer.leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: mediaContainer.trailingAnchor),

            emptyState.centerXAnchor.constraint(equalTo: mediaContainer.centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: mediaContainer.centerYAnchor),
        ])

        view = root

        mediaContainer.wantsLayer = true
        mediaContainer.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        mediaContainer.layer?.masksToBounds = true

        let contextMenu = NSMenu()
        contextMenu.delegate = self
        mediaContainer.menu = contextMenu

        model.thumbnailCleared = { [weak self] url in
            self?.imageLoader.invalidate(url)
            self?.thumbnailCache[url] = nil
            self?.thumbnailButtons[url]?.removeFromSuperview()
            self?.thumbnailButtons[url] = nil
        }
        model.slideshowStateChanged = { [weak self] in
            self?.refresh()
            self?.restartSlideshowProgress()
        }
        model.onItemsReordered = { [weak self] in
            self?.thumbnailCache.removeAll()
            self?.refresh()
        }
        model.rotationPersisted = { [weak self] url in
            self?.imageLoader.invalidate(url)
            self?.thumbnailCache[url] = nil
            if let button = self?.thumbnailButtons[url] {
                button.image = self?.placeholderImage()
            }
            self?.refresh()
        }

        let magnify = NSMagnificationGestureRecognizer(target: self, action: #selector(mediaMagnified(_:)))
        mediaContainer.addGestureRecognizer(magnify)
        let rotate = NSRotationGestureRecognizer(target: self, action: #selector(mediaRotated(_:)))
        mediaContainer.addGestureRecognizer(rotate)

        let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(mediaClicked(_:)))
        clickGesture.numberOfClicksRequired = 1
        clickGesture.delegate = self
        mediaContainer.addGestureRecognizer(clickGesture)
        self.clickGesture = clickGesture
        let imageDoubleClick = NSClickGestureRecognizer(target: self, action: #selector(mediaDoubleClicked(_:)))
        imageDoubleClick.numberOfClicksRequired = 2
        imageDoubleClick.delegate = self
        mediaContainer.addGestureRecognizer(imageDoubleClick)
        self.imageDoubleClickGesture = imageDoubleClick

        timeObserverToken = model.player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in self?.updateVideoTime(time) }
        }

        urlObservation = model.observe(\.url, options: [.initial]) { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        intervalObservation = model.observe(\.slideshowInterval, options: [.initial]) { [weak self] _, change in
            guard change.newValue != nil else { return }
            Task { @MainActor in self?.syncIntervalField() }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.handleKey(event) else { return event }
            return nil
        }
        swipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .swipe) { [weak self] event in
            guard let self, self.handleSwipe(event) else { return event }
            return nil
        }

        canvas.onChange = { [weak self] in
            self?.updateMarkupHistoryButtons()
            self?.saveAnnotationsInMemory()
        }

        mouseMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
            self?.handleFullScreenMouseMove()
            return event
        }
        languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.applyLocalization() }
        }
        applyLocalization()
    }

    func applyLocalization() {
        emptyState.title = L10n.t("action.openMedia")
        prevButton.toolTip = L10n.t("action.previous")
        nextButton.toolTip = L10n.t("action.next")
        rotateLeftButton.toolTip = L10n.t("action.rotateLeft")
        rotateRightButton.toolTip = L10n.t("action.rotateRight")
        zoomInButton.toolTip = L10n.t("action.zoomIn")
        zoomOutButton.toolTip = L10n.t("action.zoomOut")
        actualSizeButton.toolTip = L10n.t("action.actualSize")
        previewToggleButton.toolTip = L10n.t("action.togglePreview")
        deleteButton.toolTip = L10n.t("action.delete")
        markupToggleButton.toolTip = L10n.t("action.markup")
        infoButton.toolTip = L10n.t("action.info")
        loupeButton.toolTip = L10n.t("action.loupe")
        slideshowButton.toolTip = L10n.t("action.slideshow")
        intervalCombo.toolTip = L10n.t("action.interval")
        for (tool, button) in markupToolButtons {
            button.toolTip = L10n.t("action.\(tool.localizationKey)")
            button.setAccessibilityLabel(L10n.t("action.\(tool.localizationKey)"))
        }
        colorWell.toolTip = L10n.t("action.color")
        textColorWell.toolTip = L10n.t("action.textColor")
        fontPopup.toolTip = L10n.t("action.font")
        fontSizeCombo.toolTip = L10n.t("action.fontSize")
        lineWidthSlider.toolTip = L10n.t("action.lineWidth")
        undoMarkupButton.toolTip = L10n.t("action.undo")
        redoMarkupButton.toolTip = L10n.t("action.redo")
        clearMarkupButton.title = L10n.t("action.clear")
        clearMarkupButton.toolTip = L10n.t("action.clear")
        doneMarkupButton.title = L10n.t("action.done")
        doneMarkupButton.toolTip = L10n.t("action.done")
        view.window?.title = model.url?.lastPathComponent ?? L10n.t("app.name")
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(view)
        if fullScreenObservers.isEmpty, let window = view.window {
            let enter = NotificationCenter.default.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                self?.setFullScreenBars(hidden: true)
            }
            let exit = NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                self?.setFullScreenBars(hidden: false)
            }
            fullScreenObservers = [enter, exit]
        }
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let swipeMonitor {
            NSEvent.removeMonitor(swipeMonitor)
        }
        if let timeObserverToken {
            model.player.removeTimeObserver(timeObserverToken)
        }
        progressTask?.cancel()
        if let mouseMoveMonitor {
            NSEvent.removeMonitor(mouseMoveMonitor)
        }
        if let languageObserver {
            NotificationCenter.default.removeObserver(languageObserver)
        }
        for observer in fullScreenObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func handleSwipe(_ event: NSEvent) -> Bool {
        guard let window = view.window, event.window === window else { return false }
        guard model.url != nil, !isCropping, !isMarkupVisible else { return false }
        if model.isVideo {
            let locationInPlayer = playerView.convert(event.locationInWindow, from: nil)
            if playerView.bounds.contains(locationInPlayer) {
                return false
            }
        }
        if event.deltaX < 0 {
            model.advance(1)
        } else if event.deltaX > 0 {
            model.advance(-1)
        }
        return true
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            if event.keyCode == 12 && !event.modifierFlags.contains(.shift) && !event.modifierFlags.contains(.option) && !event.modifierFlags.contains(.control) {
                NSApp.terminate(nil)
                return true
            }
            if event.keyCode == 13 && !event.modifierFlags.contains(.shift) && !event.modifierFlags.contains(.option) && !event.modifierFlags.contains(.control) {
                view.window?.performClose(nil)
                return true
            }
            return false
        }
        guard let window = view.window, event.window === window || event.window == nil else { return false }
        if canvas.isEditingText {
            if event.keyCode == 53 {
                canvas.cancelInlineText()
                return true
            }
            return false
        }
        if isVideoFullScreen() {
            switch event.keyCode {
            case 123:
                seekVideo(by: -5)
                return true
            case 124:
                seekVideo(by: 5)
                return true
            case 49:
                toggleVideoPlayback()
                return true
            default:
                break
            }
        }
        if isCropping {
            switch event.keyCode {
            case 36, 76: // return / keypad enter
                endCrop(apply: true)
                return true
            case 53: // escape
                endCrop(apply: false)
                return true
            case 123, 124:
                return true
            default:
                return false
            }
        }
        switch event.keyCode {
        case 123:
            model.advance(-1)
            return true
        case 124:
            model.advance(1)
            return true
        case 49:
            toggleSlideshow(nil)
            return true
        case 51, 117:
            if intervalCombo.currentEditor() != nil { return false }
            if canvas.isEditingText { return false }
            deleteCurrent(nil)
            return true
        case 53: // escape
            if canvas.isEditingText {
                canvas.cancelInlineText()
                return true
            }
            if isMarkupVisible {
                toggleMarkup(nil)
                return true
            }
            return false
        default:
            break
        }
        if intervalCombo.currentEditor() != nil || fontSizeCombo.currentEditor() != nil || canvas.isEditingText {
            return false
        }
        switch event.charactersIgnoringModifiers?.lowercased() ?? "" {
        case "+", "=":
            if model.url != nil && !model.isVideo { zoomIn(nil); return true }
        case "-", "_":
            if model.url != nil && !model.isVideo { zoomOut(nil); return true }
        case "0":
            if model.url != nil && !model.isVideo { actualSize(nil); return true }
        case "r":
            if model.url != nil && !model.isVideo && !event.modifierFlags.contains(.shift) { rotateRight(nil); return true }
        case "l":
            if model.url != nil && !model.isVideo { rotateLeft(nil); return true }
        case "i":
            if model.url != nil { showInfo(nil); return true }
        default:
            break
        }
        return false
    }
}

extension ViewerViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard model.url != nil else { return }
        menu.addItem(withTitle: L10n.t("menu.revealInFinder"), action: #selector(revealInFinder(_:)), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("menu.openWith"), action: #selector(openWithApplication(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        if currentImage != nil {
            menu.addItem(withTitle: L10n.t("menu.copyImage"), action: #selector(copyCurrentImage(_:)), keyEquivalent: "")
        }
        menu.addItem(withTitle: L10n.t("menu.copyPath"), action: #selector(copyPath(_:)), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("menu.copyName"), action: #selector(copyName(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.t("menu.delete"), action: #selector(deleteCurrent(_:)), keyEquivalent: "")
    }
}

extension ViewerViewController: NSGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        if gestureRecognizer.view === playerView { return model.isVideo }
        return canvas.isHidden && !model.isVideo
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldRequireFailureOf otherGestureRecognizer: NSGestureRecognizer) -> Bool {
        if gestureRecognizer === playerSingleClick && otherGestureRecognizer === playerDoubleClick {
            return true
        }
        if gestureRecognizer === clickGesture && otherGestureRecognizer === imageDoubleClickGesture {
            return true
        }
        return false
    }
}

extension ViewerViewController: NSComboBoxDelegate {
    func controlTextDidChange(_ obj: Notification) {
        if let combo = obj.object as? NSComboBox, combo === fontSizeCombo {
            let filtered = fontSizeCombo.stringValue.filter { $0.isNumber }
            if filtered != fontSizeCombo.stringValue {
                fontSizeCombo.stringValue = filtered
            }
            return
        }
        guard obj.object as? NSComboBox === intervalCombo else { return }
        let filtered = intervalCombo.stringValue.filter { $0.isNumber }
        if filtered != intervalCombo.stringValue {
            let cursor = intervalCombo.currentEditor()?.selectedRange.lowerBound ?? filtered.count
            intervalCombo.stringValue = filtered
            if let editor = intervalCombo.currentEditor() {
                editor.selectedRange = NSRange(location: min(cursor, filtered.count), length: 0)
            }
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if let combo = obj.object as? NSComboBox, combo === fontSizeCombo {
            applyFontSizeText()
            view.window?.makeFirstResponder(view)
            return
        }
        guard obj.object as? NSComboBox === intervalCombo else { return }
        applyIntervalText()
        view.window?.makeFirstResponder(view)
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        if let combo = notification.object as? NSComboBox, combo === fontSizeCombo,
           combo.indexOfSelectedItem >= 0 {
            applyFontSizeText()
            view.window?.makeFirstResponder(view)
            return
        }
        guard let combo = notification.object as? NSComboBox, combo === intervalCombo,
              combo.indexOfSelectedItem >= 0 else { return }
        applyIntervalText()
        view.window?.makeFirstResponder(view)
    }

    private func applyIntervalText() {
        let text = intervalCombo.stringValue
        guard let seconds = Int(text), seconds >= 1, seconds <= 3600 else {
            NSSound.beep()
            syncIntervalField()
            return
        }
        model.slideshowInterval = TimeInterval(seconds)
    }

    private func rotatedImage(_ image: NSImage, degrees: Int) -> NSImage {
        let normalized = ((degrees % 360) + 360) % 360
        guard normalized != 0 else { return image }

        // Work in pixel space of the largest bitmap representation to avoid quality loss.
        var pixelWidth = 0
        var pixelHeight = 0
        var cgImage: CGImage?
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            pixelWidth = cg.width
            pixelHeight = cg.height
            cgImage = cg
        } else {
            let size = image.size
            let scale = image.representations.map { CGFloat(max($0.pixelsWide, 1)) / max($0.size.width, 1) }.max() ?? 1
            pixelWidth = Int((size.width * scale).rounded())
            pixelHeight = Int((size.height * scale).rounded())
        }
        guard pixelWidth > 0, pixelHeight > 0 else { return image }

        let swapped = normalized == 90 || normalized == 270
        let outWidth = swapped ? pixelHeight : pixelWidth
        let outHeight = swapped ? pixelWidth : pixelHeight

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: outWidth,
            pixelsHigh: outHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return image }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high

        let transform = NSAffineTransform()
        transform.translateX(by: CGFloat(outWidth) / 2, yBy: CGFloat(outHeight) / 2)
        transform.rotate(byDegrees: CGFloat(-normalized))
        transform.translateX(by: -CGFloat(pixelWidth) / 2, yBy: -CGFloat(pixelHeight) / 2)
        transform.concat()

        if let cgImage {
            let source = NSImage(cgImage: cgImage, size: NSSize(width: pixelWidth, height: pixelHeight))
            source.draw(in: NSRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight), from: .zero, operation: .copy, fraction: 1.0, respectFlipped: false, hints: nil)
        } else {
            image.draw(in: NSRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight), from: .zero, operation: .copy, fraction: 1.0, respectFlipped: false, hints: nil)
        }

        let result = NSImage(size: NSSize(width: outWidth, height: outHeight))
        result.addRepresentation(rep)
        return result
    }

    private func isVideoFullScreen() -> Bool {
        guard model.isVideo, let window = view.window else { return false }
        return window.styleMask.contains(.fullScreen)
    }

    private func seekVideo(by seconds: Double) {
        guard model.isVideo else { return }
        let player = model.player
        guard let item = player.currentItem else { return }
        let duration = item.duration.seconds
        let current = player.currentTime().seconds
        guard current.isFinite else { return }
        var target = current + seconds
        if duration.isFinite {
            target = min(max(0, target), max(0, duration - 0.05))
        } else {
            target = max(0, target)
        }
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func toggleVideoPlayback() {
        guard model.isVideo else { return }
        let player = model.player
        if player.timeControlStatus == .paused || player.rate == 0 {
            player.play()
        } else {
            player.pause()
        }
    }

    private func isPlayerControlHit(_ gesture: NSClickGestureRecognizer) -> Bool {
        let point = gesture.location(in: playerView)
        guard let hit = playerView.hitTest(point) else { return false }
        var view: NSView? = hit
        while let v = view {
            if v is NSControl { return true }
            let name = String(describing: type(of: v))
            if name.contains("Controls") || name.contains("Scrubber") || name.contains("TimeCode") { return true }
            if v === playerView { break }
            view = v.superview
        }
        return false
    }

    @objc private func playerClicked(_ gesture: NSClickGestureRecognizer) {
        guard model.isVideo else { return }
        if isPlayerControlHit(gesture) { return }
        let player = model.player
        if player.rate == 0 || player.timeControlStatus == .paused {
            if let item = player.currentItem, item.duration.seconds.isFinite,
               player.currentTime().seconds >= item.duration.seconds - 0.1 {
                player.seek(to: .zero)
            }
            player.play()
        } else {
            player.pause()
        }
    }

    @objc private func playerDoubleClicked(_ gesture: NSClickGestureRecognizer) {
        guard model.isVideo else { return }
        if isPlayerControlHit(gesture) { return }
        view.window?.toggleFullScreen(nil)
    }

    @objc private func mediaDoubleClicked(_ gesture: NSClickGestureRecognizer) {
        guard model.url != nil, !model.isVideo else { return }
        view.window?.toggleFullScreen(nil)
    }

    @objc private func mediaMagnified(_ gesture: NSMagnificationGestureRecognizer) {
        guard currentImage != nil, !model.isVideo else { return }
        switch gesture.state {
        case .began:
            isPinching = true
            magnifyStartZoom = zoomScale
        case .changed:
            let target = magnifyStartZoom * max(0.1, 1 + gesture.magnification)
            guard target > 0 else { break }
            let point = gesture.location(in: mediaContainer)
            let clipView = scrollView.contentView
            let anchor = NSPoint(x: point.x, y: clipView.bounds.height - point.y)
            let delta = target / max(zoomScale, 0.0001)
            zoomAt(factor: delta, anchorInContainer: anchor)
        case .ended, .cancelled, .failed:
            isPinching = false
        default:
            break
        }
    }

    @objc private func mediaRotated(_ gesture: NSRotationGestureRecognizer) {
        guard model.url != nil, !model.isVideo, !isCropping else { return }
        switch gesture.state {
        case .changed:
            rotateAccumulated += gesture.rotation
        case .ended:
            let steps = Int((rotateAccumulated / (.pi / 2)).rounded())
            rotateAccumulated = 0
            if steps != 0 {
                model.rotate(steps * 90)
                refresh()
            }
        case .cancelled, .failed:
            rotateAccumulated = 0
        default:
            break
        }
    }

    @objc private func mediaClicked(_ gesture: NSClickGestureRecognizer) {
        guard model.url != nil, !model.isVideo else { return }
        let location = gesture.location(in: mediaContainer)
        if location.x < mediaContainer.bounds.midX {
            model.advance(-1)
        } else {
            model.advance(1)
        }
    }

    private func updateVideoTime(_ time: CMTime) {
        guard model.isVideo, let item = model.player.currentItem else {
            if !videoTimeLabel.stringValue.isEmpty { videoTimeLabel.stringValue = "" }
            return
        }
        let total = item.duration.seconds
        let current = time.seconds
        guard current.isFinite, total.isFinite, total > 0 else { return }
        if let track = item.asset.tracks(withMediaType: .video).first, track.naturalSize != .zero {
            let text = String(format: "%@ / %@", Self.formatTime(current), Self.formatTime(total))
            if videoTimeLabel.stringValue != text { videoTimeLabel.stringValue = text }
        } else {
            let text = String(format: "%@ / %@", Self.formatTime(current), Self.formatTime(total))
            if videoTimeLabel.stringValue != text { videoTimeLabel.stringValue = text }
        }
        // update slideshow progress during video playback as well
        if model.isSlideshow { progressValue = min(1, max(0, current / total)) }
    }

    private static func formatTime(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        let m = s / 60
        let sec = s % 60
        if m >= 60 {
            return String(format: "%d:%02d:%02d", m / 60, m % 60, sec)
        }
        return String(format: "%d:%02d", m, sec)
    }

    private func updateSlideshowProgressUI() {
        slideshowProgress.isHidden = !model.isSlideshow
        slideshowProgress.doubleValue = progressValue
    }

    private func restartSlideshowProgress() {
        progressTask?.cancel()
        progressTask = nil
        progressValue = 0
        updateSlideshowProgressUI()
        guard model.isSlideshow else { return }
        let interval = model.slideshowInterval
        progressTask = Task { [weak self] in
            let step = 0.1
            var elapsed = 0.0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(step))
                guard let self, !Task.isCancelled else { return }
                if self.model.isVideo { elapsed = 0 }
                elapsed += step
                self.progressValue = min(1, elapsed / max(interval, 0.1))
                self.updateSlideshowProgressUI()
                if elapsed >= interval { elapsed = 0 }
            }
        }
    }

    private func refresh() {
        let url = model.url
        if isCropping && (url == nil || model.isVideo || url != cropTargetURL) {
            endCrop(apply: false)
        }
        emptyState.isHidden = url != nil
        scrollView.isHidden = url == nil || model.isVideo
        playerView.isHidden = url == nil || !model.isVideo
        prevButton.isEnabled = url != nil
        nextButton.isEnabled = url != nil
        slideshowButton.isEnabled = url != nil
        previewToggleButton.isEnabled = url != nil
        deleteButton.isEnabled = url != nil
        rotateLeftButton.isEnabled = url != nil && !model.isVideo
        rotateRightButton.isEnabled = url != nil && !model.isVideo
        let canZoom = url != nil && !model.isVideo
        zoomInButton.isEnabled = canZoom
        zoomOutButton.isEnabled = canZoom
        actualSizeButton.isEnabled = canZoom
        markupToggleButton.isEnabled = canZoom
        infoButton.isEnabled = url != nil
        loupeButton.isEnabled = canZoom
        if !canZoom && !canvas.isHidden && canvas.activeTool == .loupe && !isMarkupVisible {
            exitLoupe()
        }
        if !canZoom && isMarkupVisible {
            isMarkupVisible = false
            layoutBars()
            markupToggleButton.state = .off
            canvas.isHidden = true
        }
        clickGesture?.isEnabled = canZoom && canvas.isHidden

        if let url, !model.isVideo {
            if let image = imageLoader.cachedImage(for: url) {
                display(image, for: url)
            } else {
                // Decode in the background. Until it arrives, the previous picture stays on screen,
                // but currentImage is cleared so edits/export can never apply it to the new file.
                currentImage = nil
                zoomLabel.stringValue = ""
                imageLoader.load(url) { [weak self] image in
                    guard let self, let image, self.model.url == url, !self.model.isVideo else { return }
                    self.display(image, for: url)
                }
            }
            prefetchNeighbours()
        } else {
            currentImage = nil
            imageView.image = nil
            zoomLabel.stringValue = ""
        }
        canvas.resetStrokes(url.flatMap { annotations[$0] } ?? [])
        updateMarkupHistoryButtons()
        if let url {
            AppDelegate.noteRecent(url)
            UserDefaults.standard.set(url.path, forKey: "LastViewedFile")
        }
        positionLabel.stringValue = model.positionLabel
        nameLabel.stringValue = url?.lastPathComponent ?? ""
        view.window?.title = url?.lastPathComponent ?? L10n.t("app.name")
        slideshowButton.image = NSImage(systemSymbolName: model.isSlideshow ? "pause.fill" : "play.fill", accessibilityDescription: "Slideshow")
        if !model.isVideo { videoTimeLabel.stringValue = "" }
        if lastRefreshURL != url {
            lastRefreshURL = url
            restartSlideshowProgress()
        } else {
            updateSlideshowProgressUI()
        }
        rebuildThumbnailsIfNeeded()
        highlightCurrentThumbnail()
    }

    private func display(_ image: NSImage, for url: URL) {
        let rotated = rotatedImage(image, degrees: model.rotationAngle)
        let previousURL = displayedURL
        currentImage = rotated
        imageView.image = rotated
        fitMode = .fit
        zoomScale = 1
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        applyZoomLayout()
        if previousURL != nil, previousURL != url, model.slideshowTransition {
            // crossfade for photo to photo navigation
            imageView.wantsLayer = true
            imageView.alphaValue = 0.25
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = model.isSlideshow ? 0.4 : 0.14
                imageView.animator().alphaValue = 1.0
            }
        } else {
            imageView.alphaValue = 1.0
        }
        displayedURL = url
    }

    /// Decodes the previous and next photos ahead of time so arrow-key navigation is instant.
    private func prefetchNeighbours() {
        let items = model.items
        guard items.count > 1 else { return }
        let index = model.index
        let neighbours = [index + 1, index - 1]
            .map { (($0 % items.count) + items.count) % items.count }
            .filter { $0 != index }
            .map { items[$0] }
            .filter { !ViewerModel.videoExtensions.contains($0.pathExtension.lowercased()) }
        imageLoader.prefetch(neighbours)
    }

    // MARK: - Zoom

    override func viewDidLayout() {
        super.viewDidLayout()
        applyZoomLayout()
    }

    func contentAreaDidResize() {
        applyZoomLayout()
    }

    private func applyZoomLayout() {
        guard let image = currentImage else { return }
        let containerSize = scrollView.contentView.bounds.size
        guard containerSize.width > 0, containerSize.height > 0 else { return }

        let imageSize = image.size
        guard imageSize.width > 0, imageSize.height > 0 else { return }

        let baseSize: NSSize
        switch fitMode {
        case .fit:
            let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
            baseSize = NSSize(width: imageSize.width * scale, height: imageSize.height * scale)
        case .actual:
            baseSize = imageSize
        }

        let size = NSSize(width: baseSize.width * zoomScale, height: baseSize.height * zoomScale)
        let docSize = NSSize(
            width: max(containerSize.width, size.width),
            height: max(containerSize.height, size.height)
        )
        documentView.frame = NSRect(origin: .zero, size: docSize)
        imageView.frame = NSRect(
            x: (docSize.width - size.width) / 2,
            y: (docSize.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
        imageView.imageScaling = .scaleProportionallyUpOrDown
        let percent = Int((size.width / max(imageSize.width, 1) * 100).rounded())
        let text = "\(percent)%"
        if zoomLabel.stringValue != text { zoomLabel.stringValue = text }
    }

    private func zoomBy(_ factor: CGFloat) {
        let clipView = scrollView.contentView
        let containerSize = clipView.bounds.size
        zoomAt(factor: factor, anchorInContainer: NSPoint(x: containerSize.width / 2, y: containerSize.height / 2))
    }

    /// Zooms keeping the given point (in scroll container coordinates) fixed on screen.
    private func zoomAt(factor: CGFloat, anchorInContainer: NSPoint?) {
        guard currentImage != nil else { return }
        let clipView = scrollView.contentView
        let containerSize = clipView.bounds.size
        guard containerSize.width > 0, containerSize.height > 0 else { return }
        let anchor = anchorInContainer ?? NSPoint(x: containerSize.width / 2, y: containerSize.height / 2)

        let oldImageFrame = imageView.frame
        let oldOrigin = clipView.bounds.origin
        let anchorInContainer = anchor
        let anchorInDoc = NSPoint(x: oldOrigin.x + anchorInContainer.x, y: oldOrigin.y + anchorInContainer.y)
        let relX = (anchorInDoc.x - oldImageFrame.minX) / max(oldImageFrame.width, 1)
        let relY = (anchorInDoc.y - oldImageFrame.minY) / max(oldImageFrame.height, 1)

        zoomScale *= factor
        applyZoomLayout()

        let newImageFrame = imageView.frame
        let newAnchorInDoc = NSPoint(
            x: newImageFrame.minX + relX * newImageFrame.width,
            y: newImageFrame.minY + relY * newImageFrame.height
        )
        let newScrollOrigin = NSPoint(
            x: max(0, min(newAnchorInDoc.x - anchorInContainer.x, documentView.frame.width - containerSize.width)),
            y: max(0, min(newAnchorInDoc.y - anchorInContainer.y, documentView.frame.height - containerSize.height))
        )
        clipView.scroll(to: newScrollOrigin)
        scrollView.reflectScrolledClipView(clipView)
    }

    private var zoomStep: CGFloat {
        let step = UserDefaults.standard.double(forKey: "ZoomStepPercent")
        let percent = step > 0 ? step : 15
        return 1 + CGFloat(percent) / 100
    }

    @objc func zoomIn(_ sender: Any?) {
        zoomBy(zoomStep)
    }

    @objc func zoomOut(_ sender: Any?) {
        zoomBy(1 / zoomStep)
    }

    @objc func actualSize(_ sender: Any?) {
        guard currentImage != nil else { return }
        if fitMode == .actual {
            fitMode = savedFitMode
            zoomScale = savedZoomScale
            applyZoomLayout()
            let clipView = scrollView.contentView
            clipView.scroll(to: savedScrollOrigin)
            scrollView.reflectScrolledClipView(clipView)
            return
        }
        savedFitMode = fitMode
        savedZoomScale = zoomScale
        savedScrollOrigin = scrollView.contentView.bounds.origin
        fitMode = .actual
        zoomScale = 1
        applyZoomLayout()
        let clipView = scrollView.contentView
        let containerSize = clipView.bounds.size
        let imageSize = imageView.frame.size
        let origin = NSPoint(
            x: max(0, (imageSize.width - containerSize.width) / 2),
            y: max(0, (imageSize.height - containerSize.height) / 2)
        )
        clipView.scroll(to: origin)
        scrollView.reflectScrolledClipView(clipView)
    }

    // MARK: - Preview strip

    private func rebuildThumbnailsIfNeeded() {
        let items = model.items
        let displayedOrder = thumbnailStack.arrangedSubviews.compactMap { view in
            view.identifier.flatMap { URL(string: $0.rawValue) }
        }
        let orderMatches = displayedOrder == items
        guard thumbnailButtons.count != items.count || !items.allSatisfy({ thumbnailButtons[$0] != nil }) || !orderMatches else { return }
        thumbnailStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        thumbnailButtons.removeAll()

        for itemURL in items {
            let button = NSButton(title: "", target: self, action: #selector(thumbnailClicked(_:)))
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.identifier = NSUserInterfaceItemIdentifier(itemURL.absoluteString)
            button.toolTip = itemURL.lastPathComponent
            button.wantsLayer = true
            button.layer?.borderWidth = 2
            button.layer?.borderColor = NSColor.clear.cgColor
            button.layer?.cornerRadius = 4
            button.layer?.masksToBounds = true
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: thumbHeight * 1.5).isActive = true
            button.heightAnchor.constraint(equalToConstant: thumbHeight).isActive = true
            thumbnailStack.addArrangedSubview(button)
            thumbnailButtons[itemURL] = button

            if let cached = thumbnailCache[itemURL] {
                button.image = cached
            } else {
                button.image = placeholderImage()
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    let thumbSize = self?.thumbHeight ?? 64
                    guard let thumb = Self.makeThumbnail(url: itemURL, height: thumbSize * 2) else { return }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.thumbnailButtons[itemURL] === button else { return }
                        self.thumbnailCache[itemURL] = thumb
                        button.image = thumb
                    }
                }
            }
        }
        layoutBars()
    }

    private func highlightCurrentThumbnail() {
        guard let current = model.current else { return }
        for (itemURL, button) in thumbnailButtons {
            button.layer?.borderColor = itemURL == current
                ? NSColor.controlAccentColor.cgColor
                : NSColor.clear.cgColor
        }
        if let button = thumbnailButtons[current] {
            thumbnailStack.scrollToVisible(button.convert(button.bounds, to: thumbnailStack))
        }
    }

    private func placeholderImage() -> NSImage {
        let image = NSImage(size: NSSize(width: thumbHeight * 1.5, height: thumbHeight))
        image.lockFocus()
        NSColor.underPageBackgroundColor.setFill()
        NSRect(origin: .zero, size: image.size).fill()
        image.unlockFocus()
        return image
    }

    private static func makeThumbnail(url: URL, height: CGFloat) -> NSImage? {
        let ext = url.pathExtension.lowercased()
        let isVideo = ViewerModel.videoExtensions.contains(ext)
        if isVideo {
            return makeVideoThumbnail(url: url, height: height)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = downsampledImage(from: source, height: height) else {
            // Fallback: try AVFoundation (e.g. a video with unusual extension)
            return makeVideoThumbnail(url: url, height: height)
        }
        return scaledThumbnail(from: image, height: height)
    }

    /// Decodes straight to thumbnail size instead of decoding the full image and scaling it down.
    /// Applies EXIF orientation, so rotated photos show upright in the strip.
    static func downsampledImage(from source: CGImageSource, height: CGFloat) -> CGImage? {
        // kCGImageSourceThumbnailMaxPixelSize limits the longer side; we want `height` to be the
        // shorter-or-vertical side, so widen the limit by the aspect ratio (capped for panoramas).
        var maxPixelSize = height
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           var w = props[kCGImagePropertyPixelWidth] as? CGFloat,
           var h = props[kCGImagePropertyPixelHeight] as? CGFloat, w > 0, h > 0 {
            if let orientation = props[kCGImagePropertyOrientation] as? UInt32, (5...8).contains(orientation) {
                swap(&w, &h)
            }
            maxPixelSize = height * min(4, max(1, w / h))
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixelSize.rounded(.up)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func makeVideoThumbnail(url: URL, height: CGFloat) -> NSImage? {
        let asset = AVURLAsset(url: url)
        guard !asset.tracks(withMediaType: .video).isEmpty else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: height * 2, height: height * 2)
        let time = CMTime(seconds: 1, preferredTimescale: 600)
        guard let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) else {
            if let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) {
                return scaledThumbnail(from: cgImage, height: height)
            }
            return nil
        }
        return scaledThumbnail(from: cgImage, height: height)
    }

    private static func scaledThumbnail(from image: CGImage, height: CGFloat) -> NSImage? {
        let width = CGFloat(image.width)
        let imgHeight = CGFloat(image.height)
        guard width > 0, imgHeight > 0 else { return nil }
        let scale = height / imgHeight
        let thumbWidth = max(1, width * scale)
        let thumbHeightPx = max(1, imgHeight * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(thumbWidth), pixelsHigh: Int(thumbHeightPx), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: thumbWidth, height: thumbHeightPx)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSImage(cgImage: image, size: NSSize(width: width, height: imgHeight)).draw(in: NSRect(x: 0, y: 0, width: thumbWidth, height: thumbHeightPx))
        NSGraphicsContext.restoreGraphicsState()
        return NSImage(size: NSSize(width: thumbWidth, height: thumbHeightPx), flipped: false) { rect in
            rep.draw(in: rect)
            return true
        }
    }

    @objc private func thumbnailClicked(_ sender: NSButton) {
        guard let identifier = sender.identifier?.rawValue,
              let url = URL(string: identifier),
              model.items.contains(url) else { return }
        model.select(url: url)
    }

    @objc func togglePreview(_ sender: Any?) {
        isPreviewVisible.toggle()
        layoutBars()
        if isPreviewVisible {
            rebuildThumbnailsIfNeeded()
            highlightCurrentThumbnail()
        }
    }

    // MARK: - Markup

    private func buildMarkupPanel() {
        var views: [NSView] = []
        for tool in MarkupTool.allCases {
            let button = NSButton(title: "", target: self, action: #selector(markupToolSelected(_:)))
            button.setButtonType(.toggle)
            button.bezelStyle = .texturedRounded
            button.tag = tool.rawValue
            button.image = NSImage(systemSymbolName: tool.symbolName, accessibilityDescription: tool.label)
            button.imagePosition = .imageOnly
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 34).isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
            button.toolTip = L10n.t("action.\(tool.localizationKey)")
            button.setAccessibilityLabel(L10n.t("action.\(tool.localizationKey)"))
            markupToolButtons[tool] = button
            views.append(button)
        }
        views.append(NSView())

        fontPopup.translatesAutoresizingMaskIntoConstraints = false
        fontPopup.target = self
        fontPopup.action = #selector(markupFontChanged(_:))
        fontPopup.widthAnchor.constraint(equalToConstant: 140).isActive = true
        let families = ["System"] + NSFontManager.shared.availableFontFamilies.sorted()
        fontPopup.addItems(withTitles: families)

        fontSizeCombo.translatesAutoresizingMaskIntoConstraints = false
        fontSizeCombo.usesDataSource = false
        fontSizeCombo.completes = false
        fontSizeCombo.addItems(withObjectValues: ["12", "16", "24", "32", "48", "72"])
        fontSizeCombo.stringValue = "24"
        fontSizeCombo.delegate = self
        fontSizeCombo.target = self
        fontSizeCombo.action = #selector(markupFontSizeChanged(_:))
        fontSizeCombo.setContentCompressionResistancePriority(.required, for: .horizontal)
        fontSizeCombo.widthAnchor.constraint(equalToConstant: 48).isActive = true

        views.append(fontPopup)
        views.append(fontSizeCombo)

        colorWell.target = self
        colorWell.action = #selector(markupColorChanged(_:))
        colorWell.translatesAutoresizingMaskIntoConstraints = false
        colorWell.widthAnchor.constraint(equalToConstant: 32).isActive = true
        colorWell.heightAnchor.constraint(equalToConstant: 22).isActive = true

        textColorWell.target = self
        textColorWell.action = #selector(markupTextColorChanged(_:))
        textColorWell.translatesAutoresizingMaskIntoConstraints = false
        textColorWell.widthAnchor.constraint(equalToConstant: 32).isActive = true
        textColorWell.heightAnchor.constraint(equalToConstant: 22).isActive = true

        lineWidthSlider.target = self
        lineWidthSlider.action = #selector(markupWidthChanged(_:))
        lineWidthSlider.translatesAutoresizingMaskIntoConstraints = false
        lineWidthSlider.widthAnchor.constraint(equalToConstant: 90).isActive = true

        for button in [undoMarkupButton, redoMarkupButton] {
            button.isBordered = false
            button.translatesAutoresizingMaskIntoConstraints = false
            button.isEnabled = false
        }
        undoMarkupButton.target = self
        undoMarkupButton.action = #selector(undoMarkup(_:))
        redoMarkupButton.target = self
        redoMarkupButton.action = #selector(redoMarkup(_:))

        clearMarkupButton.target = self
        clearMarkupButton.action = #selector(markupClear(_:))
        clearMarkupButton.bezelStyle = .rounded
        doneMarkupButton.target = self
        doneMarkupButton.action = #selector(markupDone(_:))
        doneMarkupButton.bezelStyle = .rounded

        views.append(colorWell)
        views.append(textColorWell)
        views.append(lineWidthSlider)
        views.append(undoMarkupButton)
        views.append(redoMarkupButton)
        views.append(clearMarkupButton)
        views.append(doneMarkupButton)

        for view in views {
            markupPanel.addArrangedSubview(view)
        }

        colorWell.color = canvas.strokeColor
        textColorWell.color = canvas.textColor
        lineWidthSlider.doubleValue = Double(canvas.lineWidth)
        selectMarkupTool(.draw)
    }

    private func selectMarkupTool(_ tool: MarkupTool) {
        canvas.setActiveTool(tool)
        loupeButton.state = (tool == .loupe) ? .on : .off
        for (t, button) in markupToolButtons {
            let selected = t == tool
            button.state = selected ? .on : .off
            button.bezelColor = selected ? .controlAccentColor : nil
            button.contentTintColor = selected ? .white : .labelColor
        }
    }

    @objc func markupToolSelected(_ sender: NSButton) {
        guard let tool = MarkupTool(rawValue: sender.tag) else { return }
        selectMarkupTool(tool)
    }

    @objc func markupFontChanged(_ sender: NSPopUpButton) {
        let title = sender.titleOfSelectedItem ?? "System"
        if title == "System" {
            canvas.textFontName = NSFont.systemFont(ofSize: 12, weight: .semibold).fontName
        } else if let font = NSFont(name: title, size: 12) {
            canvas.textFontName = font.fontName
        }
    }

    @objc func markupFontSizeChanged(_ sender: NSComboBox) {
        applyFontSizeText()
    }

    private func applyFontSizeText() {
        guard let size = Int(fontSizeCombo.stringValue), size >= 4, size <= 500 else {
            NSSound.beep()
            fontSizeCombo.stringValue = String(Int(canvas.textPointSize))
            return
        }
        canvas.textPointSize = CGFloat(size)
    }

    @objc func markupColorChanged(_ sender: NSColorWell) {
        canvas.strokeColor = sender.color
    }

    @objc func markupTextColorChanged(_ sender: NSColorWell) {
        canvas.textColor = sender.color
    }

    @objc func markupWidthChanged(_ sender: NSSlider) {
        canvas.lineWidth = CGFloat(sender.doubleValue)
    }

    @objc func toggleLoupe(_ sender: Any?) {
        guard model.url != nil, !model.isVideo else { return }
        if canvas.activeTool == .loupe && !canvas.isHidden {
            exitLoupe()
        } else {
            canvas.isHidden = false
            canvas.setActiveTool(.loupe)
            clickGesture?.isEnabled = false
            loupeButton.state = .on
        }
        view.window?.makeFirstResponder(view)
    }

    private func exitLoupe() {
        loupeButton.state = .off
        canvas.setActiveTool(.draw)
        selectMarkupTool(.draw)
        if !isMarkupVisible {
            canvas.isHidden = true
            clickGesture?.isEnabled = !model.isVideo
        }
    }

    @objc func toggleMarkup(_ sender: Any?) {
        guard model.url != nil, !model.isVideo else { return }
        isMarkupVisible.toggle()
        layoutBars()
        markupToggleButton.state = isMarkupVisible ? .on : .off
        canvas.isHidden = !isMarkupVisible
        clickGesture?.isEnabled = !isMarkupVisible && !model.isVideo
        if !isMarkupVisible {
            canvas.setActiveTool(.draw)
            loupeButton.state = .off
        }
        view.window?.layoutIfNeeded()
        if isMarkupVisible {
            view.window?.makeFirstResponder(view)
        }
    }

    @objc func markupClear(_ sender: Any?) {
        canvas.resetStrokes([])
        updateMarkupHistoryButtons()
        saveAnnotationsInMemory()
    }

    @objc func undoMarkup(_ sender: Any?) {
        if isMarkupVisible, canvas.canUndo {
            canvas.undo()
            saveAnnotationsInMemory()
            updateMarkupHistoryButtons()
            return
        }
        let hadDocumentUndo = model.canUndoDocument
        if model.undo() {
            _ = hadDocumentUndo
            refresh()
        }
    }

    @objc func redoMarkup(_ sender: Any?) {
        if isMarkupVisible, canvas.canRedo {
            canvas.redo()
            saveAnnotationsInMemory()
            updateMarkupHistoryButtons()
            return
        }
        if model.redo() {
            refresh()
        }
    }

    private func updateMarkupHistoryButtons() {
        undoMarkupButton.isEnabled = canvas.canUndo
        redoMarkupButton.isEnabled = canvas.canRedo
    }

    @objc func markupDone(_ sender: Any?) {
        let strokes = canvas.strokes
        guard let url = model.url, let image = currentImage else { return }
        guard !strokes.isEmpty else {
            toggleMarkup(nil)
            return
        }
        guard let flattened = image.flattened(with: strokes) else {
            NSSound.beep()
            return
        }
        guard overwriteFile(url, with: flattened) else {
            NSSound.beep()
            return
        }
        annotations[url] = nil
        canvas.resetStrokes([])
        updateMarkupHistoryButtons()
        thumbnailCache[url] = nil
        toggleMarkup(nil)
        refresh()
    }

    /// Writes a new image over `url`, keeping a backup so the edit can be undone/redone.
    @discardableResult
    func overwriteFile(_ url: URL, with cgImage: CGImage, uti overrideUTI: String? = nil, quality: Double? = nil) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let uti = overrideUTI ?? (CGImageSourceGetType(source) as String?) else { return false }
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension.isEmpty ? "tmp" : url.pathExtension
        let tempURL = folder.appendingPathComponent(".qumev-edit-\(UUID().uuidString).\(ext)")
        guard let dest = CGImageDestinationCreateWithURL(tempURL as CFURL, uti as CFString, 1, nil) else { return false }
        var options: [CFString: Any] = [:]
        if (uti as String) == "public.jpeg" {
            options[kCGImageDestinationLossyCompressionQuality] = quality ?? 0.95
        }
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tempURL)
            return false
        }

        // Prepare undo record (backup of the old file + copy of the new one)
        let editRecord = model.registerOverwrite(url: url, fileAt: tempURL)

        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            return false
        }
        if let editRecord { model.registerEdit(editRecord) }
        thumbnailCache[url] = nil
        return true
    }

    private func saveAnnotationsInMemory() {
        guard let url = model.url else { return }
        annotations[url] = canvas.strokes
    }

    // MARK: - Export

    @objc func exportAs(_ sender: NSMenuItem) {
        guard let url = model.url, let image = currentImage,
              let ext = sender.representedObject as? String else { return }
        let panel = NSSavePanel()
        let base = url.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(base).\(ext)"
        panel.allowedContentTypes = ext == "jpeg" ? [.jpeg] : (ext == "png" ? [.png] : [.heic])
        panel.canCreateDirectories = true

        var qualitySlider: NSSlider?
        if ext == "jpeg" {
            let accessory = NSStackView()
            accessory.orientation = .horizontal
            accessory.spacing = 8
            let label = NSTextField(labelWithString: L10n.t("export.quality"))
            let slider = NSSlider(value: exportQuality, minValue: 0.1, maxValue: 1.0, target: nil, action: nil)
            slider.frame = NSRect(x: 0, y: 0, width: 160, height: 22)
            slider.translatesAutoresizingMaskIntoConstraints = false
            slider.widthAnchor.constraint(equalToConstant: 160).isActive = true
            accessory.addArrangedSubview(label)
            accessory.addArrangedSubview(slider)
            accessory.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
            panel.accessoryView = accessory
            qualitySlider = slider
        }
        guard panel.runModal() == .OK, let destURL = panel.url else { return }
        if let qualitySlider { exportQuality = qualitySlider.doubleValue }

        let cg = image.flattened(with: (isMarkupVisible ? canvas.strokes : annotations[url] ?? []))
            ?? image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        guard let cgImage = cg else { return }
        let uti = ext == "jpeg" ? "public.jpeg" : (ext == "png" ? "public.png" : "public.heic")
        guard let dest = CGImageDestinationCreateWithURL(destURL as CFURL, uti as CFString, 1, nil) else {
            NSSound.beep()
            return
        }
        var options: [CFString: Any] = [:]
        if ext == "jpeg" {
            options[kCGImageDestinationLossyCompressionQuality] = exportQuality
        }
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            NSSound.beep()
            return
        }
    }

    // MARK: - Crop

    @objc func beginCrop(_ sender: Any?) {
        guard model.url != nil, !model.isVideo, !isCropping else { return }
        isCropping = true
        cropTargetURL = model.url
        cropOverlay.selection = NSRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9)
        cropOverlay.isHidden = false
        canvas.isHidden = true
        clickGesture?.isEnabled = false
        cropOverlay.frame = imageView.bounds
        cropOverlay.needsDisplay = true
        updateCropHint()
    }

    func cropTouchBegan() {
        // no-op hook for future use
    }

    private func updateCropHint() {
        // Crop hint is shown through the window title while cropping.
        guard isCropping else { return }
        var dims = ""
        if let image = currentImage, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let w = Int((cropOverlay.selection.width * CGFloat(cg.width)).rounded())
            let h = Int((cropOverlay.selection.height * CGFloat(cg.height)).rounded())
            dims = " (\(w) × \(h))"
        }
        view.window?.title = "\(model.url?.lastPathComponent ?? "") — \(L10n.t("hint.crop"))\(dims)"
    }

    func endCrop(apply: Bool) {
        guard isCropping else { return }
        isCropping = false
        let selection = cropOverlay.selection
        cropOverlay.isHidden = true
        clickGesture?.isEnabled = !model.isVideo
        view.window?.title = model.url?.lastPathComponent ?? L10n.t("app.name")
        guard apply, selection.width > 0.005, selection.height > 0.005 else { return }
        guard let url = model.url, let image = currentImage,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let pxW = CGFloat(cgImage.width)
        let pxH = CGFloat(cgImage.height)
        var rect = CGRect(
            x: (selection.minX * pxW).rounded(),
            y: (selection.minY * pxH).rounded(),
            width: (selection.width * pxW).rounded(),
            height: (selection.height * pxH).rounded()
        )
        rect = rect.intersection(CGRect(x: 0, y: 0, width: pxW, height: pxH))
        guard rect.width >= 1, rect.height >= 1, let cropped = cgImage.cropping(to: rect) else { return }
        guard overwriteFile(url, with: cropped) else {
            NSSound.beep()
            return
        }
        refresh()
    }

    // MARK: - Inspector

    @objc func showInfo(_ sender: Any?) {
        guard let url = model.url else { return }
        if let existing = infoPopover, existing.isShown {
            existing.performClose(nil)
            infoPopover = nil
            return
        }
        let anchor: NSView = (sender as? NSView) ?? infoButton
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = makeInfoViewController(for: url)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        infoPopover = popover
    }

    private func makeInfoViewController(for url: URL) -> NSViewController {
        let rows = fileInfoRows(for: url)
        let grid = NSStackView()
        grid.orientation = .vertical
        grid.alignment = .leading
        grid.spacing = 6
        grid.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)

        for (key, value) in rows {
            let keyLabel = NSTextField(labelWithString: key)
            keyLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
            keyLabel.textColor = .secondaryLabelColor
            let valueLabel = NSTextField(labelWithString: value)
            valueLabel.font = NSFont.systemFont(ofSize: 12)
            valueLabel.lineBreakMode = .byTruncatingMiddle
            valueLabel.maximumNumberOfLines = 3
            valueLabel.preferredMaxLayoutWidth = 320
            let row = NSStackView(views: [keyLabel, valueLabel])
            row.orientation = .vertical
            row.alignment = .leading
            row.spacing = 1
            grid.addArrangedSubview(row)
        }

        let controller = NSViewController()
        controller.view = grid
        return controller
    }

    private func fileInfoRows(for url: URL) -> [(String, String)] {
        var rows: [(String, String)] = []
        rows.append((L10n.t("info.name"), url.lastPathComponent))

        let ext = url.pathExtension
        let kind: String
        if let type = UTType(filenameExtension: ext) {
            kind = type.localizedDescription ?? ext.uppercased()
        } else {
            kind = ext.uppercased()
        }
        rows.append((L10n.t("info.kind"), kind))

        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                if let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
                    rows.append((L10n.t("info.dimensions"), "\(w) × \(h)"))
                }
                if let colorModel = props[kCGImagePropertyColorModel] as? String {
                    rows.append((L10n.t("info.colorModel"), colorModel))
                }
                if let depth = props[kCGImagePropertyDepth] as? Int {
                    rows.append((L10n.t("info.depth"), "\(depth) bits"))
                }
            }
        } else if model.isVideo, let asset = try? AVURLAsset(url: url) {
            if let track = asset.tracks(withMediaType: .video).first {
                let size = track.naturalSize.applying(track.preferredTransform)
                rows.append((L10n.t("info.dimensions"), "\(Int(abs(size.width))) × \(Int(abs(size.height)))"))
                rows.append((L10n.t("info.fps"), String(format: "%.2f", track.nominalFrameRate)))
            }
            let duration = asset.duration.seconds
            if duration.isFinite {
                rows.append((L10n.t("info.duration"), String(format: "%.1f s", duration)))
            }
        }

        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) {
            if let size = attrs[.size] as? NSNumber {
                rows.append((L10n.t("info.fileSize"), ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file)))
            }
            if let created = attrs[.creationDate] as? Date {
                rows.append((L10n.t("info.created"), Self.dateFormatter.string(from: created)))
            }
            if let modified = attrs[.modificationDate] as? Date {
                rows.append((L10n.t("info.modified"), Self.dateFormatter.string(from: modified)))
            }
        }
        rows.append((L10n.t("info.path"), url.deletingLastPathComponent().path))
        return rows
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    func handleDroppedURLs(_ urls: [URL]) {
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.routeDroppedURLs(urls, from: self)
        } else if let url = urls.first {
            model.open(url: url)
        }
    }

    // MARK: - File actions

    @objc func revealInFinder(_ sender: Any?) {
        guard let url = model.url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func openWithApplication(_ sender: Any?) {
        guard let url = model.url else { return }
        let alert = NSAlert()
        alert.messageText = L10n.t("alert.openWithTitle")
        alert.informativeText = L10n.t("alert.openWithMessage")
        alert.addButton(withTitle: L10n.t("alert.ok"))
        alert.addButton(withTitle: L10n.t("alert.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = L10n.t("alert.openWithMessage")
        guard panel.runModal() == .OK, let appURL = panel.url else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config, completionHandler: nil)
    }

    // MARK: - Context menu

    @objc func copyPath(_ sender: Any?) {
        guard let url = model.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    @objc func copyName(_ sender: Any?) {
        guard let url = model.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.lastPathComponent, forType: .string)
    }

    @objc func copyCurrentImage(_ sender: Any?) {
        guard let image = currentImage else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
    }

    @objc func toggleFullScreen(_ sender: Any?) {
        view.window?.toggleFullScreen(nil)
    }

    private func handleFullScreenMouseMove() {
        guard fullScreenBarsHidden, let window = view.window, window.styleMask.contains(.fullScreen) else { return }
        guard eventInsideWindow(window) else { return }
        setFullScreenBars(hidden: false)
        let token = UUID()
        barsHideToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, self.barsHideToken == token, let w = self.view.window, w.styleMask.contains(.fullScreen) else { return }
            self.setFullScreenBars(hidden: true)
        }
    }

    private func eventInsideWindow(_ window: NSWindow) -> Bool {
        let p = NSEvent.mouseLocation
        let frame = window.frame
        return frame.contains(p)
    }

    func setFullScreenBars(hidden: Bool) {
        fullScreenBarsHidden = hidden
        layoutBars()
    }

    private func layoutBars() {
        let previewShown = isPreviewVisible && !fullScreenBarsHidden
        let markupShown = isMarkupVisible && !fullScreenBarsHidden
        previewPanel.isHidden = !previewShown
        previewHeightConstraint.constant = previewShown ? thumbHeight + 8 : 0
        markupPanel.isHidden = !markupShown
        markupHeightConstraint.constant = markupShown ? 32 : 0
        barView.isHidden = fullScreenBarsHidden
        barHeightConstraint.constant = fullScreenBarsHidden ? 0 : 28
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        applyZoomLayout()
    }

    // MARK: - Sort

    @objc func setSortOrder(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let order = ViewerModel.SortOrder(rawValue: raw) else { return }
        model.setSortOrder(order)
    }

    @objc func openPanel(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.open(url: url)
    }

    @objc func previous(_ sender: Any?) {
        model.advance(-1)
    }

    @objc func next(_ sender: Any?) {
        model.advance(1)
    }

    @objc func toggleSlideshow(_ sender: Any?) {
        model.toggleSlideshow()
        view.window?.makeFirstResponder(view)
        refresh()
    }

    @objc func rotateLeft(_ sender: Any?) {
        model.rotate(-90)
        refresh()
    }

    @objc func rotateRight(_ sender: Any?) {
        model.rotate(90)
        refresh()
    }

    @objc func deleteCurrent(_ sender: Any?) {
        guard model.url != nil else { return }
        let alert = NSAlert()
        alert.messageText = L10n.t("alert.deleteTitle")
        alert.informativeText = String(format: L10n.t("alert.deleteText"), model.url?.lastPathComponent ?? "")
        alert.addButton(withTitle: L10n.t("alert.deleteButton"))
        alert.addButton(withTitle: L10n.t("alert.cancel"))
        alert.beginSheetModal(for: view.window!) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.model.deleteCurrent()
            self?.refresh()
        }
    }

    @objc func intervalEdited(_ sender: NSComboBox) {
        applyIntervalText()
    }

    private func syncIntervalField() {
        let seconds = model.slideshowInterval
        intervalCombo.stringValue = String(Int(seconds))
    }

    @objc func setIntervalFromMenu(_ sender: NSMenuItem) {
        model.slideshowInterval = TimeInterval(sender.tag)
    }

    @objc func setCustomInterval(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = L10n.t("alert.intervalTitle")
        alert.informativeText = L10n.t("alert.intervalMessage")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        input.stringValue = String(format: "%.0f", model.slideshowInterval)
        alert.accessoryView = input
        alert.addButton(withTitle: L10n.t("alert.ok"))
        alert.addButton(withTitle: L10n.t("alert.cancel"))
        alert.window.initialFirstResponder = input
        guard let window = view.window else { return }
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            guard let seconds = Int(input.stringValue.filter { $0.isNumber }),
                  seconds >= 1, seconds <= 3600 else {
                NSSound.beep()
                return
            }
            self.model.slideshowInterval = TimeInterval(seconds)
        }
    }
}

// MARK: - Key handling

final class ZoomableImageView: NSImageView {
    override var isFlipped: Bool { true }
}

final class KeyCatcher: NSView {
    weak var viewerController: ViewerViewController?

    override var acceptsFirstResponder: Bool { true }

    override func layout() {
        super.layout()
        viewerController?.contentAreaDidResize()
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedURLs(from: sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = droppedURLs(from: sender)
        guard !urls.isEmpty else { return false }
        viewerController?.handleDroppedURLs(urls)
        return true
    }

    private func droppedURLs(from sender: NSDraggingInfo) -> [URL] {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                               options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return [] }
        return urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    override func keyDown(with event: NSEvent) {
        guard let controller = viewerController else { super.keyDown(with: event); return }
        guard !event.modifierFlags.contains(.command) else { super.keyDown(with: event); return }
        switch event.keyCode {
        case 123: // left arrow
            controller.model.advance(-1)
        case 124: // right arrow
            controller.model.advance(1)
        case 49: // space
            controller.toggleSlideshow(nil)
        case 51, 117: // backspace, forward delete
            controller.deleteCurrent(nil)
        default:
            super.keyDown(with: event)
        }
    }
}


/// Scroll view whose vertical wheel input scrolls horizontally (used for the preview strip).
final class HorizontalScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        let deltaX = event.scrollingDeltaX
        let deltaY = event.scrollingDeltaY
        guard deltaY != 0, abs(deltaY) > abs(deltaX) else {
            super.scrollWheel(with: event)
            return
        }
        let clip = contentView
        let maxX = max(0, (documentView?.frame.width ?? 0) - clip.bounds.width)
        guard maxX > 0 else { return }
        let newX = min(max(0, clip.bounds.origin.x - deltaY), maxX)
        clip.scroll(to: NSPoint(x: newX, y: clip.bounds.origin.y))
        reflectScrolledClipView(clip)
    }
}
