import Cocoa
import os.log

private let log = OSLog(subsystem: "app.middleshot", category: "app")

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBarController?
    private let menuBarStats = MenuBarStatsController()
    private var listener: MagicMouseListener?
    private var detector: GestureDetector?
    private var actionHandler: ActionHandler?
    private var mouseTap: MouseClickTap?
    private var deviceWatcher: DeviceWatcher?
    private var wakeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        os_log("MiddleShot launching", log: log, type: .info)
        // A second copy (a stale login item for build/, a double-click on the
        // other bundle) would install a second event tap and answer every
        // gesture twice. The one already running wins.
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if let running = others.first {
            os_log("Another MiddleShot is running (pid %d, %{public}@) — quitting this copy",
                   log: log, type: .info, running.processIdentifier, running.bundleURL?.path ?? "?")
            NSApp.terminate(nil)
            return
        }
        PermissionHelper.ensureAccessibility()
        PermissionHelper.ensureInputMonitoring()
        PermissionHelper.ensureScreenRecording()

        let actionHandler = ActionHandler()
        let detector = GestureDetector(actionHandler: actionHandler)
        let clipboardHistory = ClipboardHistory(actionHandler: actionHandler)
        // Async: the picker is a menu, and popping it up blocks until it
        // closes — not something to do in the middle of handling a frame.
        detector.onHoldBegan = { DispatchQueue.main.async { clipboardHistory.showPicker() } }
        detector.onHoldEnded = { clipboardHistory.releasePicker() }
        actionHandler.onPaste = { clipboardHistory.queuePasted() }
        clipboardHistory.apply()
        let listener = MagicMouseListener()
        listener.onFrame = { frame in
            detector.ingest(frame: frame)
        }
        listener.start()

        let mouseTap = MouseClickTap()
        mouseTap.shouldIntercept = { [weak listener] in
            (listener?.currentMouseFingerCount ?? 0) >= GestureDetector.mouseFingerCount
        }
        mouseTap.onIntercept = {
            actionHandler.postMiddleClickAtCursor()
            detector.clickConsumed()
        }
        mouseTap.onPhysicalClick = {
            detector.physicalClick()
        }
        mouseTap.isDragging = { actionHandler.isDragging }
        actionHandler.fingersOnMouse = { [weak listener] in listener?.currentMouseFingerCount ?? 0 }
        actionHandler.onDragReleased = { detector.dragReleased() }
        mouseTap.start()

        let reload: () -> Void = { [weak listener] in
            listener?.stop()
            listener?.start()
        }

        // Wake recovery runs two paths in parallel:
        //
        //   1. Staggered reloads at 1.5s / 4s / 8s after wake. Covers the
        //      device that survives sleep without re-matching in IOKit
        //      (typically the built-in trackpad — its AppleMultitouchDevice
        //      service stays present, so no notification fires, but the MT
        //      handles can be stale until the framework finishes its own
        //      post-wake settling).
        //
        //   2. DeviceWatcher (IOKit kIOMatchedNotification on
        //      AppleMultitouchDevice). Covers devices that tear down and
        //      re-register, most importantly Magic Mouse — Bluetooth
        //      reconnect time is variable and routinely exceeds the 8s
        //      window above.
        //
        // Both call into the same idempotent reload(); a duplicate during
        // the overlap window is harmless.
        self.wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in
            os_log("System wake — staggered MT re-enumeration",
                   log: log, type: .info)
            for delay in [1.5, 4.0, 8.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: reload)
            }
        }

        let deviceWatcher = DeviceWatcher()
        deviceWatcher.onDeviceAppeared = {
            os_log("DeviceWatcher reload", log: log, type: .info)
            reload()
        }
        deviceWatcher.start()

        self.actionHandler = actionHandler
        self.detector = detector
        self.listener = listener
        self.mouseTap = mouseTap
        self.deviceWatcher = deviceWatcher
        let statusBar = StatusBarController(menuBarStats: menuBarStats, clipboardHistory: clipboardHistory,
                                            onReloadDevices: reload)
        self.statusBar = statusBar
        // Created after MiddleShot's own item, so it sits to its left.
        menuBarStats.onOpenDashboard = { [weak statusBar] in statusBar?.showDashboard() }
        menuBarStats.onOpenSafeToClean = { [weak statusBar] in statusBar?.showSafeToClean() }
        menuBarStats.cleanupSummary = { [weak statusBar] in statusBar?.cleanupSummary }
        menuBarStats.apply()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        deviceWatcher?.stop()
        listener?.stop()
        mouseTap?.stop()
    }
}
