import AppKit
import AVKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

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
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "QuMeV"
        // Seamless title bar: the backdrop runs under it, the photo starts just below.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Chrome.backdrop
        window.isRestorable = false
        window.contentViewController = controller
        window.minSize = ViewerViewController.minimumWindowSize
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
