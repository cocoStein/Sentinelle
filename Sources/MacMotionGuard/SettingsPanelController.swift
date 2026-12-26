import AppKit
import MacMotionGuardCore

/// Settings window opened from the shield menu's Settings item.
/// Later features can add their own section with `addSection(_:)`.
final class SettingsPanelController: NSObject, NSWindowDelegate {
    var onTurnOn: (() -> Void)?
    var onTurnOff: (() -> Void)?
    var onQuit: (() -> Void)?
    var onSettingsSaved: ((SentinelleSettings) -> Void)?

    private let store: SettingsStore
    private let delivery: TelegramBotDelivery
    private let window: NSWindow
    private let laterSections = NSStackView()
    private let tabBody = NSView()
    private let tabControl = NSSegmentedControl(labels: ["Setup", "Settings"], trackingMode: .selectOne, target: nil, action: nil)

    private let statusLabel = NSTextField(labelWithString: "Guard Off")
    private let shieldView = NSImageView()
    private let readyLabel = NSTextField(labelWithString: "")
    private let failureLabel = NSTextField(labelWithString: "")
    private let guardButton = NSButton(title: "Turn Guard Mode On", target: nil, action: nil)
    private let tokenField = RecessedWellSecureField(string: "")
    private let chatStatusLabel = NSTextField(labelWithString: "Chat not connected")
    private let connectButton = NSButton(title: "Connect", target: nil, action: nil)
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Open Sentinelle when I log in", target: nil, action: nil)
    private let launchStatusLabel = NSTextField(labelWithString: "")
    private let notifyGuardStartCheckbox = NSButton(checkboxWithTitle: "Tell my phone when guard starts", target: nil, action: nil)
    private let testAlertButton = NSButton(title: "Send test alert", target: nil, action: nil)
    private let testAlertStatusLabel = NSTextField(labelWithString: "")
    private let messageField = RecessedWellField(string: "")
    private let armingField = RecessedWellField(string: "")
    private let alertWaitField = RecessedWellField(string: "")
    private let repeatWaitField = RecessedWellField(string: "")
    private let saveStatusLabel = NSTextField(labelWithString: "")
    private let waitFieldFormatter = DigitsOnlyFormatter()

    private var setupPane: NSView?
    private var settingsPane: NSView?
    private var tabBodyHeight: NSLayoutConstraint?
    private var guardIsOn = false

    private let contentWidth: CGFloat = 480
    private let cardInset: CGFloat = 12

    init(store: SettingsStore, delivery: TelegramBotDelivery) {
        self.store = store
        self.delivery = delivery
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 560),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        configureWindow()
        buildContent()
        reloadFromStore()
    }

    var isVisible: Bool { window.isVisible }

    func show() {
        reloadFromStore()
        resizeToFitContent()
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window.orderOut(nil)
    }

    func render(
        state: GuardState,
        failure: String?,
        alertAccepted: Bool = false,
        statusText: String? = nil,
        readinessText: String? = nil
    ) {
        guardIsOn = state != .off
        statusLabel.stringValue = statusText ?? Self.statusText(for: state, alertAccepted: alertAccepted)
        applyShield(armed: guardIsOn)
        guardButton.title = guardIsOn ? "Turn Guard Mode Off" : "Turn Guard Mode On"
        if let readinessText, state == .off {
            readyLabel.stringValue = readinessText
            readyLabel.isHidden = false
        } else {
            readyLabel.stringValue = ""
            readyLabel.isHidden = true
        }
        if let failure {
            failureLabel.stringValue = failure
            failureLabel.isHidden = false
        } else {
            failureLabel.stringValue = ""
            failureLabel.isHidden = true
        }
        if window.isVisible {
            resizeToFitContent()
        }
    }

    /// Adds a later feature section below the current settings.
    func addSection(_ view: NSView) {
        laterSections.addArrangedSubview(view)
        laterSections.isHidden = laterSections.arrangedSubviews.isEmpty
        if window.isVisible {
            resizeToFitContent()
        }
    }

    private func configureWindow() {
        window.title = "Sentinelle"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.minSize = NSSize(width: 480, height: 280)
        window.backgroundColor = NSColor(name: nil) { appearance in
            if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                return NSColor(calibratedWhite: 0.11, alpha: 1)
            }
            return NSColor.windowBackgroundColor
        }
    }

    private func buildContent() {
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 14
        root.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        root.translatesAutoresizingMaskIntoConstraints = false

        root.addArrangedSubview(makeHeader())
        root.addArrangedSubview(makeTabSwitch())

        setupPane = makeSetupTab()
        settingsPane = makeSettingsTab()
        tabBody.translatesAutoresizingMaskIntoConstraints = false
        showTab(setup: true)
        root.addArrangedSubview(tabBody)

        laterSections.orientation = .vertical
        laterSections.alignment = .leading
        laterSections.spacing = 12
        laterSections.isHidden = true
        root.addArrangedSubview(laterSections)

        root.addArrangedSubview(makeFooter())

        let container = NSView()
        container.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            root.topAnchor.constraint(equalTo: container.topAnchor),
            root.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
            tabBody.widthAnchor.constraint(equalToConstant: contentWidth),
            armingField.widthAnchor.constraint(equalToConstant: 80),
            alertWaitField.widthAnchor.constraint(equalToConstant: 80),
            repeatWaitField.widthAnchor.constraint(equalToConstant: 80)
        ])
        window.contentView = container
        resizeToFitContent()
    }

    private func resizeToFitContent() {
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        guard let root = window.contentView?.subviews.first else { return }
        let fitting = root.fittingSize
        let width = max(520, ceil(fitting.width))
        let height = max(280, ceil(fitting.height))
        window.setContentSize(NSSize(width: width, height: height))
        window.layoutIfNeeded()
    }

    private func makeHeader() -> NSView {
        statusLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        statusLabel.maximumNumberOfLines = 2
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.preferredMaxLayoutWidth = 430
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        readyLabel.font = .systemFont(ofSize: 12)
        readyLabel.textColor = .secondaryLabelColor
        readyLabel.isHidden = true
        failureLabel.textColor = .systemRed
        failureLabel.font = .systemFont(ofSize: 12)
        failureLabel.isHidden = true
        guardButton.target = self
        guardButton.action = #selector(toggleGuard)
        guardButton.bezelStyle = .rounded
        guardButton.setContentHuggingPriority(.required, for: .horizontal)
        guardButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        let caption = NSTextField(labelWithString: "Guard")
        caption.font = .systemFont(ofSize: 11, weight: .semibold)
        caption.textColor = .secondaryLabelColor

        shieldView.imageScaling = .scaleProportionallyDown
        shieldView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            shieldView.widthAnchor.constraint(equalToConstant: 16),
            shieldView.heightAnchor.constraint(equalToConstant: 16)
        ])
        applyShield(armed: false)

        let captionSpacer = NSView()
        captionSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let captionRow = NSStackView(views: [caption, captionSpacer, guardButton])
        captionRow.orientation = .horizontal
        captionRow.alignment = .centerY
        captionRow.spacing = 12

        let statusRow = NSStackView(views: [shieldView, statusLabel])
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 6

        let statusStack = NSStackView(views: [captionRow, statusRow, readyLabel, failureLabel])
        statusStack.orientation = .vertical
        statusStack.alignment = .leading
        statusStack.spacing = 2
        statusStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            captionRow.widthAnchor.constraint(equalTo: statusStack.widthAnchor),
            statusRow.widthAnchor.constraint(equalTo: statusStack.widthAnchor),
            statusLabel.widthAnchor.constraint(equalTo: statusRow.widthAnchor, constant: -22)
        ])

        return insetCard(title: nil, rows: [cardRow(statusStack, minHeight: 84)])
    }

    private func applyShield(armed: Bool) {
        let name = armed ? "shield.fill" : "shield"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: armed ? "Guard on" : "Guard off")
        image?.isTemplate = true
        shieldView.image = image
        shieldView.contentTintColor = .labelColor
    }

    private func makeTabSwitch() -> NSView {
        tabControl.selectedSegment = 0
        tabControl.segmentStyle = .rounded
        tabControl.target = self
        tabControl.action = #selector(tabChanged)
        tabControl.translatesAutoresizingMaskIntoConstraints = false

        let spacerLeft = NSView()
        spacerLeft.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let spacerRight = NSView()
        spacerRight.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [spacerLeft, tabControl, spacerRight])
        row.orientation = .horizontal
        row.alignment = .centerY
        NSLayoutConstraint.activate([
            row.widthAnchor.constraint(equalToConstant: contentWidth)
        ])
        return row
    }

    private func makeFooter() -> NSView {
        let quitButton = NSButton(title: "Quit Sentinelle", target: self, action: #selector(quitApp))
        quitButton.bezelStyle = .rounded
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [spacer, quitButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        NSLayoutConstraint.activate([
            row.widthAnchor.constraint(equalToConstant: contentWidth)
        ])
        return row
    }

    private func makeSetupTab() -> NSView {
        tokenField.placeholderString = store.hasSavedToken()
            ? "Saved token kept if empty"
            : "Paste bot token"
        chatStatusLabel.font = .systemFont(ofSize: 12)
        connectButton.target = self
        connectButton.action = #selector(connectTelegram)
        connectButton.bezelStyle = .rounded
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(toggleLaunchAtLogin)
        launchStatusLabel.font = .systemFont(ofSize: 12)
        launchStatusLabel.textColor = .secondaryLabelColor
        notifyGuardStartCheckbox.target = self
        notifyGuardStartCheckbox.action = #selector(toggleNotifyGuardStart)
        testAlertButton.target = self
        testAlertButton.action = #selector(sendTestAlert)
        testAlertButton.bezelStyle = .rounded
        testAlertStatusLabel.font = .systemFont(ofSize: 12)
        testAlertStatusLabel.textColor = .secondaryLabelColor

        let tokenBlock = labeledField(title: "Bot token", field: tokenField, placeholder: tokenField.placeholderString ?? "")
        let actionRow = NSStackView(views: [connectButton, testAlertButton, testAlertStatusLabel])
        actionRow.orientation = .horizontal
        actionRow.alignment = .centerY
        actionRow.spacing = 8

        let telegram = insetCard(title: "TELEGRAM", rows: [
            cardRow(tokenBlock, minHeight: 58),
            cardRow(chatStatusLabel, minHeight: 32),
            cardRow(actionRow, minHeight: 40)
        ])
        let startup = insetCard(title: "STARTUP", rows: [
            cardRow(launchAtLoginCheckbox, minHeight: 32),
            cardRow(launchStatusLabel, minHeight: 28),
            cardRow(notifyGuardStartCheckbox, minHeight: 32)
        ])

        let stack = NSStackView(views: [telegram, startup])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func makeSettingsTab() -> NSView {
        let saveButton = NSButton(title: "Save", target: self, action: #selector(saveSettings))
        saveButton.bezelStyle = .rounded
        saveStatusLabel.font = .systemFont(ofSize: 12)
        saveStatusLabel.textColor = .secondaryLabelColor

        let saveRow = NSStackView(views: [saveButton, saveStatusLabel])
        saveRow.orientation = .horizontal
        saveRow.alignment = .centerY
        saveRow.spacing = 8

        let messageBlock = labeledField(title: "Alert message text", field: messageField, placeholder: AlertMessage.defaultText)
        let alerts = insetCard(title: "ALERTS", rows: [
            cardRow(messageBlock, minHeight: 58),
            cardRow(waitRow(title: "Arming wait (seconds)", field: armingField, placeholder: "10"), minHeight: 36),
            cardRow(waitRow(title: "Wait after movement or lid open (seconds)", field: alertWaitField, placeholder: "10"), minHeight: 36),
            cardRow(waitRow(title: "Wait before repeat alert (seconds)", field: repeatWaitField, placeholder: "30"), minHeight: 36),
            cardRow(saveRow, minHeight: 40)
        ])

        let stack = NSStackView(views: [alerts])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func insetCard(title: String?, rows: [NSView]) -> NSView {
        let card = InsetCardView()
        card.translatesAutoresizingMaskIntoConstraints = false

        var arranged: [NSView] = []
        if let title {
            let heading = NSTextField(labelWithString: title)
            heading.font = .systemFont(ofSize: 11, weight: .semibold)
            heading.textColor = .secondaryLabelColor
            arranged.append(cardHeading(heading))
        }
        for (index, row) in rows.enumerated() {
            arranged.append(row)
            if index < rows.count - 1 {
                arranged.append(hairline())
            }
        }

        let stack = NSStackView(views: arranged)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            card.widthAnchor.constraint(equalToConstant: contentWidth),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
        for view in arranged {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        card.setContentHuggingPriority(.required, for: .vertical)
        card.setContentCompressionResistancePriority(.required, for: .vertical)
        return card
    }

    private func cardHeading(_ heading: NSView) -> NSView {
        let wrap = NSView()
        heading.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(heading)
        NSLayoutConstraint.activate([
            heading.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: cardInset),
            heading.trailingAnchor.constraint(lessThanOrEqualTo: wrap.trailingAnchor, constant: -cardInset),
            heading.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 10),
            heading.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -4)
        ])
        return wrap
    }

    private func cardRow(_ content: NSView, minHeight: CGFloat) -> NSView {
        let row = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: cardInset),
            content.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -cardInset),
            content.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            content.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: 8),
            content.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -8),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: minHeight)
        ])
        return row
    }

    private func hairline() -> NSView {
        let wrap = NSView()
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor.separatorColor.cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(line)
        NSLayoutConstraint.activate([
            wrap.heightAnchor.constraint(equalToConstant: 1),
            line.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: cardInset),
            line.trailingAnchor.constraint(equalTo: wrap.trailingAnchor),
            line.topAnchor.constraint(equalTo: wrap.topAnchor),
            line.bottomAnchor.constraint(equalTo: wrap.bottomAnchor)
        ])
        return wrap
    }

    private func showTab(setup: Bool) {
        tabBody.subviews.forEach { $0.removeFromSuperview() }
        guard let pane = setup ? setupPane : settingsPane else { return }
        pane.translatesAutoresizingMaskIntoConstraints = false
        tabBody.addSubview(pane)
        tabBodyHeight?.isActive = false
        let height = tabBody.heightAnchor.constraint(equalTo: pane.heightAnchor)
        tabBodyHeight = height
        NSLayoutConstraint.activate([
            pane.leadingAnchor.constraint(equalTo: tabBody.leadingAnchor),
            pane.trailingAnchor.constraint(equalTo: tabBody.trailingAnchor),
            pane.topAnchor.constraint(equalTo: tabBody.topAnchor),
            pane.bottomAnchor.constraint(equalTo: tabBody.bottomAnchor),
            height
        ])
        tabControl.selectedSegment = setup ? 0 : 1
    }

    @objc private func tabChanged() {
        showTab(setup: tabControl.selectedSegment == 0)
        resizeToFitContent()
    }

    private func reloadFromStore() {
        let settings = store.load()
        tokenField.stringValue = ""
        tokenField.placeholderString = store.hasSavedToken()
            ? "Saved token kept if empty"
            : "Paste bot token"
        messageField.stringValue = settings.alertMessage
        armingField.stringValue = Self.format(settings.armingWaitSeconds, fallback: SentinelleSettings.default.armingWaitSeconds)
        alertWaitField.stringValue = Self.format(settings.alertWaitSeconds, fallback: SentinelleSettings.default.alertWaitSeconds)
        repeatWaitField.stringValue = Self.format(settings.repeatWaitSeconds, fallback: SentinelleSettings.default.repeatWaitSeconds)
        launchAtLoginCheckbox.state = settings.launchAtLogin ? .on : .off
        launchStatusLabel.stringValue = settings.launchAtLogin ? "Opens at login" : "Does not open at login"
        notifyGuardStartCheckbox.state = settings.notifyWhenGuardStarts ? .on : .off
        refreshChatStatus()
        saveStatusLabel.stringValue = ""
        testAlertStatusLabel.stringValue = ""
    }

    private func refreshChatStatus() {
        chatStatusLabel.stringValue = store.isChatConnected() ? "Chat connected" : "Chat not connected"
    }

    @objc private func toggleGuard() {
        if guardIsOn {
            onTurnOff?()
        } else {
            onTurnOn?()
        }
    }

    @objc private func toggleNotifyGuardStart() {
        do {
            var settings = store.load()
            settings.notifyWhenGuardStarts = notifyGuardStartCheckbox.state == .on
            try store.save(settings)
        } catch {
            notifyGuardStartCheckbox.state = store.load().notifyWhenGuardStarts ? .on : .off
        }
    }

    @objc private func sendTestAlert() {
        testAlertButton.isEnabled = false
        testAlertStatusLabel.stringValue = "Sending…"
        delivery.sendTestAlert { [weak self] accepted in
            DispatchQueue.main.async {
                guard let self else { return }
                self.testAlertButton.isEnabled = true
                self.testAlertStatusLabel.stringValue = accepted ? "Test alert sent" : "Test alert failed"
            }
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let enabled = launchAtLoginCheckbox.state == .on
        saveTokenIfNeeded(tokenField.stringValue) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .kept, .saved:
                do {
                    self.tokenField.stringValue = ""
                    var settings = self.store.load()
                    settings.launchAtLogin = enabled
                    try self.store.save(settings)
                    try LaunchAtLogin.setEnabled(enabled)
                    self.launchStatusLabel.stringValue = enabled ? "Opens at login" : "Does not open at login"
                } catch {
                    self.launchAtLoginCheckbox.state = enabled ? .off : .on
                    self.launchStatusLabel.stringValue = "Could not update login item"
                }
            case .rejected:
                self.launchAtLoginCheckbox.state = enabled ? .off : .on
                self.launchStatusLabel.stringValue = "Telegram token problem"
            case .unreachable:
                self.launchAtLoginCheckbox.state = enabled ? .off : .on
                self.launchStatusLabel.stringValue = "Could not check Telegram token"
            case .saveFailed:
                self.launchAtLoginCheckbox.state = enabled ? .off : .on
                self.launchStatusLabel.stringValue = "Could not save token"
            }
        }
    }

    @objc private func connectTelegram() {
        connectButton.isEnabled = false
        chatStatusLabel.stringValue = "Connecting…"
        saveTokenIfNeeded(tokenField.stringValue) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .rejected:
                self.connectButton.isEnabled = true
                self.chatStatusLabel.stringValue = "Telegram token problem"
                return
            case .unreachable:
                self.connectButton.isEnabled = true
                self.chatStatusLabel.stringValue = "Could not check Telegram token"
                return
            case .saveFailed:
                self.connectButton.isEnabled = true
                self.chatStatusLabel.stringValue = "Could not save token"
                return
            case .kept, .saved:
                self.tokenField.stringValue = ""
                self.tokenField.placeholderString = self.store.hasSavedToken()
                    ? "Saved token kept if empty"
                    : "Paste bot token"
            }

            self.delivery.connect { [weak self] result in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.connectButton.isEnabled = true
                    switch result {
                    case .success:
                        self.refreshChatStatus()
                    case .failure(.tokenMissing):
                        self.chatStatusLabel.stringValue = "Save a bot token first"
                    case .failure(.tokenRejected):
                        self.chatStatusLabel.stringValue = "Telegram token problem"
                    case .failure(.tokenUnreachable):
                        self.chatStatusLabel.stringValue = "Could not check Telegram token"
                    case .failure(.chatMissing):
                        self.chatStatusLabel.stringValue = "No private chat yet. Message the bot, then Connect."
                    case .failure(.saveFailed):
                        self.chatStatusLabel.stringValue = "Could not save chat id"
                    }
                }
            }
        }
    }

    @objc private func saveSettings() {
        guard let arming = Self.parseWait(armingField.stringValue),
              let alertWait = Self.parseWait(alertWaitField.stringValue),
              let repeatWait = Self.parseWait(repeatWaitField.stringValue)
        else {
            saveStatusLabel.stringValue = "Waits must be numbers from 1 to 300"
            return
        }

        let message = messageField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = message.isEmpty ? AlertMessage.defaultText : message
        guard AlertMessage.fitsTelegramLimit(message: body) else {
            saveStatusLabel.stringValue = "Alert text is too long"
            return
        }

        saveTokenIfNeeded(tokenField.stringValue) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .rejected:
                self.saveStatusLabel.stringValue = "Telegram token problem"
                return
            case .unreachable:
                self.saveStatusLabel.stringValue = "Could not check Telegram token"
                return
            case .saveFailed:
                self.saveStatusLabel.stringValue = "Could not save token"
                return
            case .kept, .saved:
                break
            }

            do {
                self.tokenField.stringValue = ""
                self.tokenField.placeholderString = self.store.hasSavedToken()
                    ? "Saved token kept if empty"
                    : "Paste bot token"

                var settings = self.store.load()
                settings.alertMessage = body
                settings.armingWaitSeconds = arming
                settings.alertWaitSeconds = alertWait
                settings.repeatWaitSeconds = repeatWait
                try self.store.save(settings)
                self.onSettingsSaved?(settings)
                self.refreshChatStatus()
                self.saveStatusLabel.stringValue = "Saved"
            } catch {
                self.saveStatusLabel.stringValue = "Could not save settings"
            }
        }
    }

    private enum TokenSaveOutcome {
        case kept
        case saved
        case rejected
        case unreachable
        case saveFailed
    }

    /// Empty input keeps the saved token. A new token is written only after Telegram accepts it.
    private func saveTokenIfNeeded(_ raw: String, completion: @escaping (TokenSaveOutcome) -> Void) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.kept)
            return
        }
        delivery.verifyToken(trimmed) { [weak self] check in
            DispatchQueue.main.async {
                guard let self else { return }
                switch check {
                case .accepted:
                    do {
                        try self.store.saveTokenIfProvided(trimmed)
                        completion(.saved)
                    } catch {
                        completion(.saveFailed)
                    }
                case .missing:
                    completion(.kept)
                case .rejected:
                    completion(.rejected)
                case .unreachable:
                    completion(.unreachable)
                }
            }
        }
    }

    @objc private func quitApp() {
        onQuit?()
    }

    private func labeledField(title: String, field: NSTextField, placeholder: String) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        field.placeholderString = placeholder
        field.isEditable = true
        field.translatesAutoresizingMaskIntoConstraints = false
        let stack = NSStackView(views: [label, field])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        field.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func waitRow(title: String, field: NSTextField, placeholder: String) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        field.placeholderString = placeholder
        field.isEditable = true
        field.alignment = .right
        field.formatter = waitFieldFormatter
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [label, spacer, field])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private static func statusText(for state: GuardState, alertAccepted: Bool) -> String {
        switch state {
        case .off: return "Guard Off"
        case .arming: return "Arming"
        case .guarding: return "Guarding"
        case .alertCheck: return "Checking"
        case .watchingAfterFirstAlert, .watchingComplete:
            return alertAccepted ? "Alert sent" : "Checking"
        }
    }

    private static func format(_ value: Double, fallback: Double) -> String {
        let safe = WaitLimits.sanitized(value, fallback: fallback)
        guard let whole = Int(exactly: safe.rounded()) else {
            return String(Int(fallback))
        }
        return String(whole)
    }

    private static func parseWait(_ raw: String) -> Double? {
        guard !raw.isEmpty, raw.unicodeScalars.allSatisfy({ Self.isASCIIDigit($0) }) else { return nil }
        guard let value = Double(raw), WaitLimits.isAllowed(value) else { return nil }
        return value
    }

    private static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 48 && scalar.value <= 57
    }
}

/// Allows only ASCII digits while typing or pasting into a wait field.
private final class DigitsOnlyFormatter: Formatter {
    override func string(for obj: Any?) -> String? {
        if let string = obj as? String { return string }
        if let number = obj as? NSNumber { return number.stringValue }
        return nil
    }

    override func getObjectValue(
        _ obj: AutoreleasingUnsafeMutablePointer<AnyObject?>?,
        for string: String,
        errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) -> Bool {
        obj?.pointee = string as NSString
        return true
    }

    override func isPartialStringValid(
        _ partialString: String,
        newEditingString newString: AutoreleasingUnsafeMutablePointer<NSString?>?,
        errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) -> Bool {
        partialString.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
    }
}

private class RecessedWellField: NSTextField {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        installWell()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        installWell()
    }

    convenience init(string: String) {
        self.init(frame: .zero)
        stringValue = string
    }

    override class var cellClass: AnyClass? {
        get { RecessedWellFieldCell.self }
        set {}
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        size.height = max(size.height, 24)
        return size
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateWellFill()
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        updateWellFill()
        return accepted
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        updateWellFill()
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        updateWellFill()
    }

    fileprivate func installWell() {
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        layer?.borderWidth = 0
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(editorChanged),
            name: NSControl.textDidBeginEditingNotification,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(editorChanged),
            name: NSControl.textDidEndEditingNotification,
            object: self
        )
        updateWellFill()
    }

    @objc private func editorChanged() {
        updateWellFill()
    }

    fileprivate func updateWellFill() {
        let focused = currentEditor() != nil
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Self.wellFill(focused: focused).cgColor
            layer?.borderWidth = 0
        }
    }

    private static func wellFill(focused: Bool) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if dark {
                return NSColor(calibratedWhite: focused ? 0.23 : 0.12, alpha: 1)
            }
            return NSColor(calibratedWhite: focused ? 0.94 : 0.90, alpha: 1)
        }
    }
}

private final class RecessedWellSecureField: NSSecureTextField {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        installWell()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        installWell()
    }

    convenience init(string: String) {
        self.init(frame: .zero)
        stringValue = string
    }

    override class var cellClass: AnyClass? {
        get { RecessedWellSecureFieldCell.self }
        set {}
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        size.height = max(size.height, 24)
        return size
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateWellFill()
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        updateWellFill()
        return accepted
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        updateWellFill()
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        updateWellFill()
    }

    private func installWell() {
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        layer?.borderWidth = 0
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(editorChanged),
            name: NSControl.textDidBeginEditingNotification,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(editorChanged),
            name: NSControl.textDidEndEditingNotification,
            object: self
        )
        updateWellFill()
    }

    @objc private func editorChanged() {
        updateWellFill()
    }

    private func updateWellFill() {
        let focused = currentEditor() != nil
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Self.wellFill(focused: focused).cgColor
            layer?.borderWidth = 0
        }
    }

    private static func wellFill(focused: Bool) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if dark {
                return NSColor(calibratedWhite: focused ? 0.23 : 0.12, alpha: 1)
            }
            return NSColor(calibratedWhite: focused ? 0.94 : 0.90, alpha: 1)
        }
    }
}

private func recessedWellTextRect(for cell: NSTextFieldCell, bounds: NSRect) -> NSRect {
    let horizontalPadding: CGFloat = 8
    var rect = bounds
    rect.origin.x += horizontalPadding
    rect.size.width = max(0, bounds.width - horizontalPadding * 2)

    let font = cell.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
    let sample: NSAttributedString
    if cell.attributedStringValue.length > 0 {
        sample = cell.attributedStringValue
    } else if let placeholder = cell.placeholderAttributedString, placeholder.length > 0 {
        sample = placeholder
    } else {
        sample = NSAttributedString(string: "Ag", attributes: [.font: font])
    }
    let textHeight = min(bounds.height, ceil(max(sample.size().height, font.ascender - font.descender)))
    rect.size.height = textHeight
    rect.origin.y = bounds.origin.y + ((bounds.height - textHeight) / 2).rounded(.down)
    return rect
}

private class RecessedWellFieldCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        recessedWellTextRect(for: self, bounds: rect)
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        recessedWellTextRect(for: self, bounds: rect)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: recessedWellTextRect(for: self, bounds: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: recessedWellTextRect(for: self, bounds: rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }
}

private final class RecessedWellSecureFieldCell: NSSecureTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        recessedWellTextRect(for: self, bounds: rect)
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        recessedWellTextRect(for: self, bounds: rect)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: recessedWellTextRect(for: self, bounds: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: recessedWellTextRect(for: self, bounds: rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }
}

private final class InsetCardView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
        updateBackground()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: NSSize {
        guard let stack = subviews.first else { return super.intrinsicContentSize }
        let fitting = stack.fittingSize
        return NSSize(width: NSView.noIntrinsicMetric, height: fitting.height)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackground()
    }

    private func updateBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Self.cardFill.cgColor
        }
    }

    /// Dark cards match the chosen inset mockup: lighter than the window, with visible rounded edges.
    private static let cardFill = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(calibratedWhite: 0.18, alpha: 1)
        }
        return NSColor(calibratedWhite: 0.97, alpha: 1)
    }
}
