import AppKit
import MacMotionGuardCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var runtime: GuardRuntime?
    private var menu: MenuBarController?
    private var panel: SettingsPanelController?
    private let store = SettingsStore.shared
    private let motion = SPUAccelerometerMotionSensor()
    private let lid = IOKitLidSensor()
    private let awake = IOPMAwakeAssertion()

    func applicationDidFinishLaunching(_ notification: Notification) {
        ProcessInfo.processInfo.disableAutomaticTermination("Sentinelle stays in the menu bar")
        ProcessInfo.processInfo.disableSuddenTermination()

        let settings = store.load()
        do {
            try LaunchAtLogin.setEnabled(settings.launchAtLogin)
        } catch {
            NSLog("Sentinelle: could not apply launch-at-login setting")
        }
        let delivery = TelegramBotDelivery(store: store)
        let runtime = GuardRuntime(
            clock: SystemGuardClock(),
            motion: motion,
            lid: lid,
            session: MacSessionLockMonitor(),
            awake: awake,
            delivery: delivery,
            timing: settings.timing
        )
        runtime.startMonitoringSession()
        runtime.shouldNotifyGuardStarted = { [weak self] in
            self?.store.load().notifyWhenGuardStarts ?? true
        }
        runtime.onGuardStarted = { [delivery] in
            delivery.sendGuardStarted(at: Date())
        }
        delivery.shouldRetry = { [weak runtime] in
            runtime?.state != .off
        }
        self.runtime = runtime

        let panel = SettingsPanelController(store: store, delivery: delivery)
        panel.onSettingsSaved = { [weak runtime] saved in
            runtime?.updateTiming(saved.timing)
        }
        self.panel = panel

        // The app is installed in /Applications, so MenuBarAgent can host the
        // item during launch. Creating it here keeps it ready before the first
        // status-item snapshot.
        let menu = MenuBarController(
            runtime: runtime,
            panel: panel,
            store: store,
            motion: motion,
            lid: lid,
            awake: awake,
            delivery: delivery
        )
        delivery.onFailure = { [weak menu] message in
            DispatchQueue.main.async {
                menu?.showDeliveryFailure(message)
            }
        }
        delivery.onAccepted = { [weak menu] in
            DispatchQueue.main.async {
                menu?.showAlertAccepted()
            }
        }
        self.menu = menu
    }

    func applicationWillTerminate(_ notification: Notification) {
        runtime?.shutdown()
        awake.releaseAwake()
    }
}
