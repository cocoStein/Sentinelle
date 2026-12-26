import AppKit
import MacMotionGuardCore

final class MenuBarController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "Guard Off", action: nil, keyEquivalent: "")
    private let readyLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let failureLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let turnItem = NSMenuItem(title: "Turn Guard Mode On", action: #selector(toggleGuard), keyEquivalent: "")
    private let settingsItem = NSMenuItem(title: "Settings", action: #selector(openSettings), keyEquivalent: ",")
    private let menu = NSMenu(title: "Sentinelle")
    private let runtime: GuardRuntime
    private let panel: SettingsPanelController
    private let store: SettingsStore
    private let motion: MotionSensing
    private let lid: LidSensing
    private let awake: AwakeAsserting
    private var deliveryFailure: String?
    private var armFailure: String?
    private var awakeFailure: String?
    private var alertAccepted = false
    private var refreshTimer: Timer?
    private var countdownTimer: Timer?
    private var armingStartedAt: Date?
    private var readinessText = "Checking readiness…"
    private let delivery: TelegramBotDelivery

    init(
        runtime: GuardRuntime,
        panel: SettingsPanelController,
        store: SettingsStore,
        motion: MotionSensing,
        lid: LidSensing,
        awake: AwakeAsserting,
        delivery: TelegramBotDelivery
    ) {
        self.runtime = runtime
        self.panel = panel
        self.store = store
        self.motion = motion
        self.lid = lid
        self.awake = awake
        self.delivery = delivery
        super.init()

        statusLine.isEnabled = false
        readyLine.isEnabled = false
        failureLine.isEnabled = false
        failureLine.isHidden = true
        turnItem.target = self
        settingsItem.target = self
        menu.delegate = self
        menu.addItem(statusLine)
        menu.addItem(readyLine)
        menu.addItem(failureLine)
        menu.addItem(turnItem)
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Sentinelle", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        panel.onTurnOn = { [weak self] in
            self?.turnOn()
        }
        panel.onTurnOff = { [weak self] in
            self?.turnOff()
        }
        panel.onQuit = { [weak self] in
            self?.quit()
        }

        installStatusItem()

        runtime.onStateChange = { [weak self] state in
            self?.render(state)
        }
        render(runtime.state)
        refreshReadiness()
    }

    func showDeliveryFailure(_ message: String) {
        deliveryFailure = message
        render(runtime.state)
    }

    func showAlertAccepted() {
        alertAccepted = true
        deliveryFailure = nil
        render(runtime.state)
    }

    @objc private func toggleGuard() {
        if runtime.state == .off {
            turnOn()
        } else {
            turnOff()
        }
    }

    @objc private func openSettings() {
        panel.show()
        refreshReadiness()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshReadiness()
        render(runtime.state)
    }

    private func turnOn() {
        deliveryFailure = nil
        alertAccepted = false
        awakeFailure = nil
        if store.savedToken() == nil {
            armFailure = "Telegram token missing"
            render(.off)
            return
        }
        delivery.verifySavedToken { [weak self] check in
            DispatchQueue.main.async {
                guard let self else { return }
                switch check {
                case .missing:
                    self.armFailure = "Telegram token missing"
                    self.render(.off)
                case .rejected:
                    self.armFailure = "Telegram token problem"
                    self.render(.off)
                case .unreachable:
                    self.armFailure = "Could not check Telegram token"
                    self.render(.off)
                case .accepted:
                    self.finishTurnOn()
                }
            }
        }
    }

    private func finishTurnOn() {
        if let reason = ArmingPreflight.failureReason(
            store: store,
            motion: motion,
            lid: lid,
            awake: awake
        ) {
            armFailure = reason
            render(.off)
            return
        }
        armFailure = nil
        runtime.turnOn()
    }

    private func turnOff() {
        stopAwakeRefresh()
        runtime.turnOff()
        awake.releaseAwake()
    }

    @objc private func quit() {
        stopAwakeRefresh()
        runtime.shutdown()
        awake.releaseAwake()
        NSApp.terminate(nil)
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "Sentinelle"
        item.isVisible = true
        item.menu = menu
        statusItem = item

        guard let button = item.button else { return }
        button.title = ""
        button.imagePosition = .imageOnly
        button.toolTip = "Sentinelle"
        button.setAccessibilityTitle("Sentinelle")
        applyShield(armed: false)
    }

    private func applyShield(armed: Bool) {
        let name = armed ? "shield.fill" : "shield"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Sentinelle")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.title = ""
        statusItem.button?.imagePosition = .imageOnly
    }

    private func render(_ state: GuardState) {
        if state == .off {
            deliveryFailure = nil
            alertAccepted = false
            awakeFailure = nil
            stopAwakeRefresh()
        } else {
            armFailure = nil
            startAwakeRefresh()
        }

        switch state {
        case .off:
            statusLine.title = "Guard Off"
            stopCountdown()
        case .arming:
            if armingStartedAt == nil {
                armingStartedAt = Date()
            }
            statusLine.title = armingStatusText()
            startCountdown()
        case .guarding:
            statusLine.title = "Guarding"
            stopCountdown()
        case .alertCheck:
            statusLine.title = "Checking"
            stopCountdown()
        case .watchingAfterFirstAlert, .watchingComplete:
            statusLine.title = alertAccepted ? "Alert sent" : "Checking"
            stopCountdown()
        }

        let failure = armFailure ?? awakeFailure ?? deliveryFailure
        if let failure {
            failureLine.title = failure
            failureLine.isHidden = false
        } else {
            failureLine.title = ""
            failureLine.isHidden = true
        }

        if state == .off {
            readyLine.title = readinessText
            readyLine.isHidden = false
        } else {
            readyLine.title = ""
            readyLine.isHidden = true
        }

        let guardIsOn = state != .off
        turnItem.title = guardIsOn ? "Turn Guard Mode Off" : "Turn Guard Mode On"
        applyShield(armed: guardIsOn)
        panel.render(
            state: state,
            failure: failure,
            alertAccepted: alertAccepted,
            statusText: statusLine.title,
            readinessText: state == .off ? readinessText : nil
        )
    }

    private func armingStatusText() -> String {
        let wait = store.load().armingWaitSeconds
        let started = armingStartedAt ?? Date()
        let remaining = max(0, Int(ceil(wait - Date().timeIntervalSince(started))))
        return "Arming \(remaining)s"
    }

    private func startCountdown() {
        guard countdownTimer == nil else { return }
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.runtime.state == .arming else { return }
            self.render(.arming)
        }
    }

    private func stopCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        armingStartedAt = nil
    }

    private func refreshReadiness() {
        guard runtime.state == .off else { return }
        if let reason = ArmingPreflight.readinessReason(
            store: store,
            motion: motion,
            lid: lid,
            awake: awake
        ) {
            readinessText = "Not ready — \(reason)"
            render(.off)
            return
        }
        readinessText = "Checking readiness…"
        render(.off)
        delivery.verifySavedToken { [weak self] check in
            DispatchQueue.main.async {
                guard let self, self.runtime.state == .off else { return }
                switch check {
                case .accepted:
                    self.readinessText = "Ready"
                case .missing:
                    self.readinessText = "Not ready — Telegram token missing"
                case .rejected:
                    self.readinessText = "Not ready — Telegram token problem"
                case .unreachable:
                    self.readinessText = "Not ready — Could not check Telegram token"
                }
                self.render(.off)
            }
        }
    }

    private func startAwakeRefresh() {
        guard refreshTimer == nil else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.refreshAwakeHold()
        }
    }

    private func stopAwakeRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func refreshAwakeHold() {
        guard runtime.state != .off else { return }
        if awake.refreshAwake() {
            if awakeFailure != nil {
                awakeFailure = nil
                render(runtime.state)
            }
        } else {
            awakeFailure = "Could not keep Mac awake"
            _ = awake.refreshAwake()
            render(runtime.state)
        }
    }
}
