import AppKit

enum AppLanguage: String, CaseIterable {
    case system
    case english = "en"
    case russian = "ru"
}

enum L10n {
    private static let defaultsKey = "AppLanguage"
    static let didChangeNotification = Notification.Name("QuMeV.languageDidChange")

    static var language: AppLanguage {
        get {
            if let raw = UserDefaults.standard.string(forKey: defaultsKey),
               let lang = AppLanguage(rawValue: raw) {
                return lang
            }
            // Default to Russian on a fresh install; "System" remains selectable in Settings.
            return .russian
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
            NotificationCenter.default.post(name: didChangeNotification, object: nil)
        }
    }

    static var effectiveLanguage: AppLanguage {
        switch language {
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("ru") ? .russian : .english
        case .english, .russian:
            return language
        }
    }

    static var isRussian: Bool { effectiveLanguage == .russian }

    static func t(_ key: String) -> String {
        (isRussian ? ru[key] : en[key]) ?? en[key] ?? key
    }

    static var englishKeys: Set<String> { Set(en.keys) }
    static var russianKeys: Set<String> { Set(ru.keys) }
    static func englishValue(_ key: String) -> String? { en[key] }
    static func russianValue(_ key: String) -> String? { ru[key] }

    private static let en: [String: String] = [
        "app.name": "QuMeV",
        "menu.about": "About QuMeV",
        "menu.quit": "Quit QuMeV",
        "menu.file": "File",
        "menu.open": "Open…",
        "menu.newWindow": "New Window",
        "menu.openInNewWindow": "Open in New Window…",
        "menu.closeWindow": "Close Window",
        "menu.revealInFinder": "Show in Finder",
        "menu.openWith": "Open With…",
        "menu.copyImage": "Copy Image",
        "menu.copyPath": "Copy Path",
        "menu.copyName": "Copy File Name",
        "export.quality": "Quality:",
        "menu.fullscreen": "Enter Full Screen",
        "menu.sort": "Sort",
        "menu.openRecent": "Open Recent",
        "menu.noRecent": "No Recent Files",
        "menu.clearRecent": "Clear Menu",
        "menu.crop": "Crop Image",
        "menu.exportAs": "Export As",
        "hint.crop": "Drag to select, Enter to apply, Esc to cancel",
        "sort.name": "Name",
        "sort.dateModified": "Date Modified",
        "sort.size": "Size",
        "sort.ext": "Extension",
        "alert.openWithTitle": "Open With",
        "alert.openWithMessage": "Choose an application to open the current file:",
        "menu.edit": "Edit",
        "menu.view": "View",
        "menu.slideshow": "Slideshow",
        "menu.previous": "Previous",
        "menu.next": "Next",
        "menu.toggleSlideshow": "Toggle Slideshow",
        "menu.rotateLeft": "Rotate Left",
        "menu.rotateRight": "Rotate Right",
        "menu.delete": "Delete",
        "menu.seconds": "%d Seconds",
        "menu.custom": "Custom…",
        "menu.shuffle": "Shuffle",
        "menu.repeat": "Repeat",
        "menu.undo": "Undo",
        "menu.redo": "Redo",
        "menu.markup": "Markup",
        "menu.inspector": "Inspector",
        "menu.settings": "Settings…",
        "menu.window": "Window",
        "menu.minimize": "Minimize",
        "menu.zoom": "Zoom",
        "menu.bringAllToFront": "Bring All to Front",
        "menu.nextWindow": "Next Window",
        "menu.help": "Help",
        "shortcut.prevNext": "Previous / Next file",
        "shortcut.slideshow": "Start / pause slideshow",
        "shortcut.escape": "Cancel crop / close markup / inline text",
        "shortcut.delete": "Move current file to Trash",
        "shortcut.undoRedo": "Undo / Redo",
        "shortcut.copy": "Copy image to clipboard",
        "shortcut.reveal": "Show in Finder",
        "shortcut.openWith": "Open With…",
        "shortcut.crop": "Crop image",
        "shortcut.newWindow": "New window / Open in new window",
        "shortcut.closeQuit": "Close window / Quit",
        "shortcut.settings": "Settings",
        "shortcut.fullscreen": "Toggle full screen",
        "shortcut.nextWindow": "Next window",
        "shortcut.doubleClick": "Toggle full screen",
        "shortcut.doubleClickKey": "Double-click (video/image)",
        "shortcut.seek": "Seek −5s / +5s",
        "shortcut.seekKey": "Fullscreen video: ←/→",
        "shortcut.loupeKey": "Loupe tool",
        "shortcut.loupe": "Click: zoom +10%, Right-click: −10%, Scroll: smooth zoom, Drag: pan",
        "menu.shortcuts": "Keyboard Shortcuts",
        "about.credits": "Fast photo & video viewer with slideshow, markup and loupe.\n\nCreated by darkibis",
        "action.openMedia": "Open Media…",
        "action.previous": "Previous",
        "action.next": "Next",
        "action.rotateLeft": "Rotate Left (90°)",
        "action.rotateRight": "Rotate Right (90°)",
        "action.zoomIn": "Zoom In (15%)",
        "action.zoomOut": "Zoom Out (15%)",
        "action.actualSize": "Actual Size",
        "action.togglePreview": "Toggle Preview Strip",
        "action.markup": "Markup",
        "action.info": "File Info",
        "action.slideshow": "Start / Pause Slideshow",
        "action.delete": "Move to Trash",
        "action.interval": "Slideshow Interval (seconds)",
        "action.draw": "Draw",
        "action.line": "Line",
        "action.arrow": "Arrow",
        "action.rectangle": "Rectangle",
        "action.ellipse": "Ellipse",
        "action.text": "Text",
        "action.loupe": "Loupe (scroll to change magnification)",
        "action.color": "Stroke Color",
        "action.textColor": "Text Color",
        "action.font": "Font",
        "action.fontSize": "Font Size",
        "action.lineWidth": "Line Width",
        "action.undo": "Undo Last Action",
        "action.redo": "Redo Action",
        "action.clear": "Clear All",
        "action.done": "Save Markup to File",
        "action.thumbnail": "Open this file",
        "alert.deleteTitle": "Move to Trash?",
        "alert.deleteText": "“%@” will be moved to the Trash.",
        "alert.deleteButton": "Move to Trash",
        "alert.cancel": "Cancel",
        "alert.textTitle": "Add Text",
        "alert.textMessage": "Enter text to place on the image:",
        "alert.ok": "OK",
        "alert.intervalTitle": "Slideshow Interval",
        "alert.intervalMessage": "Enter interval in whole seconds (1–3600):",
        "info.name": "Name",
        "info.kind": "Kind",
        "info.dimensions": "Dimensions",
        "info.colorModel": "Color Model",
        "info.depth": "Depth",
        "info.fps": "FPS",
        "info.duration": "Duration",
        "info.fileSize": "File Size",
        "info.created": "Created",
        "info.modified": "Modified",
        "info.path": "Path",
        "settings.title": "Settings",
        "settings.language": "Language",
        "settings.slideshow": "Slideshow",
        "settings.theme": "Theme",
        "settings.themeSystem": "System",
        "settings.themeLight": "Light",
        "settings.themeDark": "Dark",
        "settings.zoomStep": "Zoom Step",
        "settings.defaultInterval": "Default Interval",
        "settings.secondsShort": "sec",
        "settings.showPreview": "Show preview strip by default",
        "settings.shuffle": "Random order",
        "settings.repeat": "Repeat",
        "settings.crossfade": "Fade transitions",
        "settings.languageSystem": "System",
        "settings.languageEnglish": "English",
        "settings.languageRussian": "Русский",
        "settings.close": "Close",
        "placeholder.title": "QuMeV",
    ]

    private static let ru: [String: String] = [
        "app.name": "QuMeV",
        "menu.about": "О программе QuMeV",
        "menu.quit": "Завершить QuMeV",
        "menu.file": "Файл",
        "menu.open": "Открыть…",
        "menu.newWindow": "Новое окно",
        "menu.openInNewWindow": "Открыть в новом окне…",
        "menu.closeWindow": "Закрыть окно",
        "menu.revealInFinder": "Показать в Finder",
        "menu.openWith": "Открыть с помощью…",
        "menu.copyImage": "Скопировать изображение",
        "menu.copyPath": "Скопировать путь",
        "menu.copyName": "Скопировать имя файла",
        "export.quality": "Качество:",
        "menu.fullscreen": "Во весь экран",
        "menu.sort": "Сортировка",
        "menu.openRecent": "Открыть недавние",
        "menu.noRecent": "Нет недавних файлов",
        "menu.clearRecent": "Очистить меню",
        "menu.crop": "Обрезать изображение",
        "menu.exportAs": "Экспортировать как",
        "hint.crop": "Выделите область, Enter — применить, Esc — отмена",
        "sort.name": "По имени",
        "sort.dateModified": "По дате изменения",
        "sort.size": "По размеру",
        "sort.ext": "По расширению",
        "alert.openWithTitle": "Открыть с помощью",
        "alert.openWithMessage": "Выберите приложение для открытия текущего файла:",
        "menu.edit": "Правка",
        "menu.view": "Вид",
        "menu.slideshow": "Слайд-шоу",
        "menu.previous": "Предыдущее",
        "menu.next": "Следующее",
        "menu.toggleSlideshow": "Вкл/выкл слайд-шоу",
        "menu.rotateLeft": "Повернуть влево",
        "menu.rotateRight": "Повернуть вправо",
        "menu.delete": "Удалить",
        "menu.seconds": "%d секунд",
        "menu.custom": "Своё значение…",
        "menu.shuffle": "Случайный порядок",
        "menu.repeat": "Повторять",
        "menu.undo": "Отменить",
        "menu.redo": "Повторить",
        "menu.markup": "Разметка",
        "menu.inspector": "Инспектор",
        "menu.settings": "Настройки…",
        "menu.window": "Окно",
        "menu.minimize": "Свернуть",
        "menu.zoom": "Масштабировать",
        "menu.bringAllToFront": "Все на передний план",
        "menu.nextWindow": "Следующее окно",
        "menu.help": "Справка",
        "shortcut.prevNext": "Предыдущий / следующий файл",
        "shortcut.slideshow": "Запуск / пауза слайд-шоу",
        "shortcut.escape": "Отмена кадрирования / закрыть разметку / ввод текста",
        "shortcut.delete": "Переместить текущий файл в корзину",
        "shortcut.undoRedo": "Отменить / Повторить",
        "shortcut.copy": "Скопировать изображение в буфер",
        "shortcut.reveal": "Показать в Finder",
        "shortcut.openWith": "Открыть с помощью…",
        "shortcut.crop": "Обрезать изображение",
        "shortcut.newWindow": "Новое окно / Открыть в новом окне",
        "shortcut.closeQuit": "Закрыть окно / Выход",
        "shortcut.settings": "Настройки",
        "shortcut.fullscreen": "Полноэкранный режим",
        "shortcut.nextWindow": "Следующее окно",
        "shortcut.doubleClick": "Полноэкранный режим",
        "shortcut.doubleClickKey": "Двойной клик (видео/фото)",
        "shortcut.seek": "Перемотка −5с / +5с",
        "shortcut.seekKey": "Видео во весь экран: ←/→",
        "shortcut.loupeKey": "Инструмент «Лупа»",
        "shortcut.loupe": "Клик: +10%, Правый клик: −10%, Колесо: плавный зум, Перетаскивание: панорама",
        "menu.shortcuts": "Горячие клавиши",
        "about.credits": "Быстрый просмотр фото и видео со слайд-шоу, разметкой и лупой.\n\nСоздано darkibis",
        "action.openMedia": "Открыть медиа…",
        "action.previous": "Предыдущее",
        "action.next": "Следующее",
        "action.rotateLeft": "Повернуть влево (90°)",
        "action.rotateRight": "Повернуть вправо (90°)",
        "action.zoomIn": "Увеличить (15%)",
        "action.zoomOut": "Уменьшить (15%)",
        "action.actualSize": "Реальный размер",
        "action.togglePreview": "Панель превью",
        "action.markup": "Разметка",
        "action.info": "Информация о файле",
        "action.slideshow": "Запустить / приостановить слайд-шоу",
        "action.delete": "Переместить в корзину",
        "action.interval": "Интервал слайд-шоу (секунды)",
        "action.draw": "Рисование",
        "action.line": "Линия",
        "action.arrow": "Стрелка",
        "action.rectangle": "Прямоугольник",
        "action.ellipse": "Эллипс",
        "action.text": "Текст",
        "action.loupe": "Лупа (колёсико — увеличение)",
        "action.color": "Цвет штриха",
        "action.textColor": "Цвет текста",
        "action.font": "Шрифт",
        "action.fontSize": "Размер текста",
        "action.lineWidth": "Толщина линии",
        "action.undo": "Отменить действие",
        "action.redo": "Повторить действие",
        "action.clear": "Очистить всё",
        "action.done": "Сохранить разметку в файл",
        "action.thumbnail": "Открыть этот файл",
        "alert.deleteTitle": "Переместить в корзину?",
        "alert.deleteText": "«%@» будет перемещён в корзину.",
        "alert.deleteButton": "В корзину",
        "alert.cancel": "Отменить",
        "alert.textTitle": "Добавить текст",
        "alert.textMessage": "Введите текст для размещения на изображении:",
        "alert.ok": "OK",
        "alert.intervalTitle": "Интервал слайд-шоу",
        "alert.intervalMessage": "Введите интервал в целых секундах (1–3600):",
        "info.name": "Имя",
        "info.kind": "Тип",
        "info.dimensions": "Размеры",
        "info.colorModel": "Цветовая модель",
        "info.depth": "Глубина",
        "info.fps": "Кадры/с",
        "info.duration": "Длительность",
        "info.fileSize": "Размер файла",
        "info.created": "Создан",
        "info.modified": "Изменён",
        "info.path": "Путь",
        "settings.title": "Настройки",
        "settings.language": "Язык",
        "settings.slideshow": "Слайд-шоу",
        "settings.theme": "Тема",
        "settings.themeSystem": "Системная",
        "settings.themeLight": "Светлая",
        "settings.themeDark": "Тёмная",
        "settings.zoomStep": "Шаг масштаба",
        "settings.defaultInterval": "Интервал по умолчанию",
        "settings.secondsShort": "сек",
        "settings.showPreview": "Показывать превью по умолчанию",
        "settings.shuffle": "Случайный порядок",
        "settings.repeat": "Повторять",
        "settings.crossfade": "Плавные переходы",
        "settings.languageSystem": "Системный",
        "settings.languageEnglish": "English",
        "settings.languageRussian": "Русский",
        "settings.close": "Закрыть",
        "placeholder.title": "QuMeV",
    ]
}

extension NSView {
    func setTooltip(_ key: String) {
        toolTip = L10n.t(key)
    }
}

final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private let titleLabel = NSTextField(labelWithString: "")
    private let languagePopup = NSPopUpButton()
    private let languageLabel = NSTextField(labelWithString: "")
    private let themePopup = NSPopUpButton()
    private let themeLabel = NSTextField(labelWithString: "")
    private let zoomPopup = NSPopUpButton()
    private let zoomLabel = NSTextField(labelWithString: "")
    private let intervalPopup = NSPopUpButton()
    private let intervalLabel = NSTextField(labelWithString: "")
    private let previewCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let slideshowLabel = NSTextField(labelWithString: "")
    private let shuffleCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let repeatCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let crossfadeCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let closeButton = NSButton(title: "", target: nil, action: nil)

    private let zoomSteps = [5, 10, 15, 20, 25, 50]
    private let intervals = [3, 5, 10, 15, 30]

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.t("settings.title")
        super.init(window: window)
        buildUI()
        NotificationCenter.default.addObserver(forName: L10n.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshLocalization()
        }
    }

    required init?(coder: NSCoder) { nil }

    private func labeledRow(_ label: NSTextField, _ control: NSView) -> NSStackView {
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.spacing = 12
        label.widthAnchor.constraint(equalToConstant: 150).isActive = true
        label.alignment = .right
        return row
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        content.wantsLayer = true

        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        slideshowLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)

        for (popup, action) in [
            (languagePopup, #selector(languageChanged(_:))),
            (themePopup, #selector(themeChanged(_:))),
            (zoomPopup, #selector(zoomStepChanged(_:))),
            (intervalPopup, #selector(defaultIntervalChanged(_:))),
        ] {
            popup.target = self
            popup.action = action
        }
        for checkbox in [previewCheckbox, shuffleCheckbox, repeatCheckbox, crossfadeCheckbox] {
            checkbox.target = self
            checkbox.action = #selector(checkboxChanged(_:))
        }

        closeButton.bezelStyle = .rounded
        closeButton.target = self
        closeButton.action = #selector(closeSettings(_:))

        let stack = NSStackView(views: [
            titleLabel,
            labeledRow(languageLabel, languagePopup),
            labeledRow(themeLabel, themePopup),
            labeledRow(zoomLabel, zoomPopup),
            labeledRow(intervalLabel, intervalPopup),
            previewCheckbox,
            slideshowLabel,
            shuffleCheckbox,
            repeatCheckbox,
            crossfadeCheckbox,
            closeButton,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        refreshLocalization()
    }

    private func refreshLocalization() {
        window?.title = L10n.t("settings.title")
        titleLabel.stringValue = L10n.t("settings.title")
        languageLabel.stringValue = L10n.t("settings.language")
        themeLabel.stringValue = L10n.t("settings.theme")
        zoomLabel.stringValue = L10n.t("settings.zoomStep")
        intervalLabel.stringValue = L10n.t("settings.defaultInterval")
        previewCheckbox.title = L10n.t("settings.showPreview")
        slideshowLabel.stringValue = L10n.t("settings.slideshow")
        shuffleCheckbox.title = L10n.t("settings.shuffle")
        repeatCheckbox.title = L10n.t("settings.repeat")
        crossfadeCheckbox.title = L10n.t("settings.crossfade")
        closeButton.title = L10n.t("settings.close")

        languagePopup.removeAllItems()
        languagePopup.addItems(withTitles: [
            L10n.t("settings.languageSystem"),
            L10n.t("settings.languageEnglish"),
            L10n.t("settings.languageRussian"),
        ])
        switch L10n.language {
        case .system: languagePopup.selectItem(at: 0)
        case .english: languagePopup.selectItem(at: 1)
        case .russian: languagePopup.selectItem(at: 2)
        }

        themePopup.removeAllItems()
        themePopup.addItems(withTitles: [
            L10n.t("settings.themeSystem"),
            L10n.t("settings.themeLight"),
            L10n.t("settings.themeDark"),
        ])
        switch UserDefaults.standard.string(forKey: "AppTheme") ?? "system" {
        case "light": themePopup.selectItem(at: 1)
        case "dark": themePopup.selectItem(at: 2)
        default: themePopup.selectItem(at: 0)
        }

        zoomPopup.removeAllItems()
        zoomPopup.addItems(withTitles: zoomSteps.map { "\($0)%" })
        let currentZoom = UserDefaults.standard.double(forKey: "ZoomStepPercent")
        let zoomValue = Int(currentZoom > 0 ? currentZoom : 15)
        zoomPopup.selectItem(at: zoomSteps.firstIndex(of: zoomValue) ?? zoomSteps.firstIndex(of: 15) ?? 2)

        intervalPopup.removeAllItems()
        intervalPopup.addItems(withTitles: intervals.map { "\($0) " + L10n.t("settings.secondsShort") })
        let currentInterval = ViewerModel.defaultSlideshowInterval
        intervalPopup.selectItem(at: intervals.firstIndex(of: Int(currentInterval)) ?? 0)

        let defaults = UserDefaults.standard
        previewCheckbox.state = (defaults.object(forKey: "PreviewVisibleDefault") == nil ? true : defaults.bool(forKey: "PreviewVisibleDefault")) ? .on : .off
        shuffleCheckbox.state = defaults.bool(forKey: ViewerModel.Pref.shuffleKey) ? .on : .off
        repeatCheckbox.state = (defaults.object(forKey: ViewerModel.Pref.repeatKey) == nil ? true : defaults.bool(forKey: ViewerModel.Pref.repeatKey)) ? .on : .off
        crossfadeCheckbox.state = (defaults.object(forKey: ViewerModel.Pref.crossfadeKey) == nil ? true : defaults.bool(forKey: ViewerModel.Pref.crossfadeKey)) ? .on : .off
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        switch sender.indexOfSelectedItem {
        case 1: L10n.language = .english
        case 2: L10n.language = .russian
        default: L10n.language = .system
        }
    }

    @objc private func themeChanged(_ sender: NSPopUpButton) {
        let value: String
        switch sender.indexOfSelectedItem {
        case 1: value = "light"
        case 2: value = "dark"
        default: value = "system"
        }
        UserDefaults.standard.set(value, forKey: "AppTheme")
        AppDelegate.applyTheme()
    }

    @objc private func zoomStepChanged(_ sender: NSPopUpButton) {
        let idx = sender.indexOfSelectedItem
        guard zoomSteps.indices.contains(idx) else { return }
        UserDefaults.standard.set(Double(zoomSteps[idx]), forKey: "ZoomStepPercent")
    }

    @objc private func defaultIntervalChanged(_ sender: NSPopUpButton) {
        let idx = sender.indexOfSelectedItem
        guard intervals.indices.contains(idx) else { return }
        UserDefaults.standard.set(Double(intervals[idx]), forKey: "DefaultSlideshowInterval")
    }

    @objc private func checkboxChanged(_ sender: NSButton) {
        let defaults = UserDefaults.standard
        defaults.set(previewCheckbox.state == .on, forKey: "PreviewVisibleDefault")
        defaults.set(shuffleCheckbox.state == .on, forKey: ViewerModel.Pref.shuffleKey)
        defaults.set(repeatCheckbox.state == .on, forKey: ViewerModel.Pref.repeatKey)
        defaults.set(crossfadeCheckbox.state == .on, forKey: ViewerModel.Pref.crossfadeKey)
    }

    @objc private func closeSettings(_ sender: Any?) {
        window?.close()
    }

    override func showWindow(_ sender: Any?) {
        refreshLocalization()
        window?.center()
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
    }
}


final class ShortcutsWindowController: NSWindowController {
    static let shared = ShortcutsWindowController()

    private let titleLabel = NSTextField(labelWithString: "")
    private let textView = NSTextView()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 460),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)
        buildUI()
        NotificationCenter.default.addObserver(forName: L10n.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshLocalization()
        }
    }

    required init?(coder: NSCoder) { nil }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(titleLabel)

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = NSFont.systemFont(ofSize: 12)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.frame = NSRect(x: 0, y: 0, width: 400, height: 400)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = textView
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(scroll)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
        ])
        refreshLocalization()
    }

    private func refreshLocalization() {
        window?.title = L10n.t("menu.shortcuts")
        titleLabel.stringValue = L10n.t("menu.shortcuts")
        let lines: [(String, String)] = [
            ("← / →", L10n.t("shortcut.prevNext")),
            ("Space", L10n.t("shortcut.slideshow")),
            ("Esc", L10n.t("shortcut.escape")),
            ("Delete / ⌫", L10n.t("shortcut.delete")),
            ("⌘Z / ⇧⌘Z", L10n.t("shortcut.undoRedo")),
            ("⌘C", L10n.t("shortcut.copy")),
            ("⌘R", L10n.t("shortcut.reveal")),
            ("⌥⌘ + Open", L10n.t("shortcut.openWith")),
            ("⌘K", L10n.t("shortcut.crop")),
            ("⌘N / ⇧⌘O", L10n.t("shortcut.newWindow")),
            ("⌘W / ⌘Q", L10n.t("shortcut.closeQuit")),
            ("⌘, ", L10n.t("shortcut.settings")),
            ("⌃⌘F", L10n.t("shortcut.fullscreen")),
            ("⌘`", L10n.t("shortcut.nextWindow")),
            (L10n.t("shortcut.doubleClickKey"), L10n.t("shortcut.doubleClick")),
            (L10n.t("shortcut.seekKey"), L10n.t("shortcut.seek")),
            (L10n.t("shortcut.loupeKey"), L10n.t("shortcut.loupe")),
        ]
        let text = NSMutableAttributedString()
        for (key, desc) in lines {
            let keyAttr = NSAttributedString(string: key, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
            ])
            let descAttr = NSAttributedString(string: "   \(desc)\n", attributes: [
                .font: NSFont.systemFont(ofSize: 12),
            ])
            text.append(keyAttr)
            text.append(descAttr)
        }
        textView.textStorage?.setAttributedString(text)
    }

    override func showWindow(_ sender: Any?) {
        refreshLocalization()
        window?.center()
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
    }
}
