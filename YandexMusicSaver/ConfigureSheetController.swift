import AppKit
import ScreenSaver

/// Options sheet: a folder of images, or the Yandex Music cache when the folder is cleared.
final class ConfigureSheetController: NSObject {
    let window: NSWindow
    private let pathLabel = NSTextField()
    private var draftPath: String?
    private var draftBookmark: Data?

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 240),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Обложки Яндекс Музыки"
        buildUI()
    }

    func reloadFromDefaults() {
        if let url = SaverPreferences.resolvedFolderURL() {
            draftPath = url.path
            draftBookmark = SaverPreferences.defaults?.data(forKey: SaverPreferences.folderBookmarkKey)
        } else {
            draftPath = nil
            draftBookmark = nil
        }
        updatePathLabel()
    }

    private func buildUI() {
        guard let content = window.contentView else { return }

        let title = NSTextField(labelWithString: "Папка с обложками")
        title.font = NSFont.systemFont(ofSize: 13, weight: .semibold)

        pathLabel.isEditable = false
        pathLabel.isSelectable = true
        pathLabel.isBezeled = true
        pathLabel.bezelStyle = .roundedBezel
        pathLabel.font = NSFont.systemFont(ofSize: 12)
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.cell?.usesSingleLineMode = true

        let choose = NSButton(title: "Выбрать…", target: self, action: #selector(chooseFolder(_:)))
        let reset = NSButton(title: "Сбросить", target: self, action: #selector(resetFolder(_:)))
        choose.bezelStyle = .rounded
        reset.bezelStyle = .rounded
        choose.setContentHuggingPriority(.required, for: .horizontal)
        reset.setContentHuggingPriority(.required, for: .horizontal)
        choose.setContentCompressionResistancePriority(.required, for: .horizontal)
        reset.setContentCompressionResistancePriority(.required, for: .horizontal)

        let hint = NSTextField(wrappingLabelWithString:
            "Если папка не выбрана, заставка берёт обложки из кэша приложения «Яндекс Музыка» на этом Mac. Читаются только локальные файлы изображений — без аккаунта и без сети."
        )
        hint.font = NSFont.systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        hint.maximumNumberOfLines = 4
        hint.preferredMaxLayoutWidth = 520

        let cancel = NSButton(title: "Отмена", target: self, action: #selector(cancel(_:)))
        let ok = NSButton(title: "OK", target: self, action: #selector(confirm(_:)))
        cancel.bezelStyle = .rounded
        ok.bezelStyle = .rounded
        ok.keyEquivalent = "\r"
        cancel.keyEquivalent = "\u{1b}"

        let views = [title, pathLabel, choose, reset, hint, cancel, ok]
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            title.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),

            pathLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
            pathLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            pathLabel.trailingAnchor.constraint(equalTo: choose.leadingAnchor, constant: -8),
            pathLabel.heightAnchor.constraint(equalToConstant: 24),

            choose.centerYAnchor.constraint(equalTo: pathLabel.centerYAnchor),
            choose.trailingAnchor.constraint(equalTo: reset.leadingAnchor, constant: -8),

            reset.centerYAnchor.constraint(equalTo: pathLabel.centerYAnchor),
            reset.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            hint.topAnchor.constraint(equalTo: pathLabel.bottomAnchor, constant: 14),
            hint.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            hint.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            ok.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            ok.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            ok.widthAnchor.constraint(greaterThanOrEqualToConstant: 84),

            cancel.trailingAnchor.constraint(equalTo: ok.leadingAnchor, constant: -8),
            cancel.centerYAnchor.constraint(equalTo: ok.centerYAnchor),
            cancel.widthAnchor.constraint(greaterThanOrEqualToConstant: 84),

            hint.bottomAnchor.constraint(lessThanOrEqualTo: ok.topAnchor, constant: -16)
        ])

        window.setContentSize(NSSize(width: 560, height: 230))
        window.defaultButtonCell = ok.cell as? NSButtonCell
        reloadFromDefaults()
    }

    private func updatePathLabel() {
        if let draftPath {
            pathLabel.stringValue = displayPath(draftPath)
            pathLabel.textColor = .labelColor
        } else {
            pathLabel.stringValue = "Не выбрана — кэш Яндекс Музыки"
            pathLabel.textColor = .secondaryLabelColor
        }
    }

    private func displayPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func dismiss() {
        if let parent = window.sheetParent {
            parent.endSheet(window)
            return
        }
        // Older saver hosts still close the sheet with NSApplication.endSheet.
        let endSheet = NSSelectorFromString("endSheet:")
        if NSApp.responds(to: endSheet) {
            NSApp.perform(endSheet, with: window)
        }
    }

    @objc private func chooseFolder(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Выбрать"
        panel.message = "Выберите папку с обложками альбомов"
        if let draftPath {
            panel.directoryURL = URL(fileURLWithPath: draftPath, isDirectory: true)
        }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.draftPath = url.path
            self.draftBookmark = SaverPreferences.makeBookmark(for: url)
            self.updatePathLabel()
        }
    }

    @objc private func resetFolder(_ sender: Any?) {
        draftPath = nil
        draftBookmark = nil
        updatePathLabel()
    }

    @objc private func confirm(_ sender: Any?) {
        SaverPreferences.save(folderPath: draftPath, bookmark: draftBookmark)
        dismiss()
    }

    @objc private func cancel(_ sender: Any?) {
        reloadFromDefaults()
        dismiss()
    }
}
