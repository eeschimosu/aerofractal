import AppKit
import Common
import os

let tapLog = Logger(subsystem: aeroSpaceAppId, category: "tap")

extension CGEventType {
    /// NSEventTypeGesture: trackpad touches. A pinch arrives as this type; `NSEvent(cgEvent:)` decodes it as `.magnify`
    static let gesture = CGEventType(rawValue: 29)!
    /// NSEventTypeMagnify, for sources that post it directly
    static let magnify = CGEventType(rawValue: 30)!
}

/// Installs the real tap. Fakeable: the tap itself is not testable without a window server
@MainActor
protocol EventTapSource: AnyObject {
    /// `callback` returns true to drop the event. False: macOS refused the tap (no Accessibility permission)
    func install(mask: CGEventMask, active: Bool, callback: @escaping @MainActor (CGEventType, CGEvent) -> Bool) -> Bool
    func uninstall()
    func reenable()
}

/// One session-level event tap for gestures, rectangle framing and the green button (v0.5). It exists only while
/// `gestures.enabled` is on and a handler is registered, and it is listen-only unless a handler may consume.
/// Handlers run on the main thread inside the tap callback, so they read cached state only and return at once
@MainActor
final class EventTap {
    static let shared = EventTap(source: CGEventTapSource())
    static let logInterval: Duration = .seconds(60)
    /// `eventSourceUserData` of events a handler posts back (a replayed click): no handler sees them again
    static let replayMarker: Int64 = 0x6166_7270

    enum Disposition: Equatable {
        case pass, consume
    }

    struct Token: Hashable {
        // periphery:ignore - compared through the synthesized Hashable
        fileprivate let id: Int
    }

    private struct Handler {
        let types: Set<CGEventType>
        let consumes: Bool
        let body: @MainActor (CGEvent) -> Disposition
    }

    var isEnabled: @MainActor () -> Bool = { config.gestures.enabled }
    private let source: any EventTapSource
    private var handlers: [(token: Token, handler: Handler)] = []
    private var interruptHandlers: [@MainActor () -> Void] = []
    private var nextId = 0
    /// The mask and mode the installed tap has. Nil: no tap
    private(set) var installed: (mask: CGEventMask, active: Bool)?
    private var lastLog: ContinuousClock.Instant?
    private var retryTask: Task<Void, Never>?
    private var retryAttempt = 0
    var now: @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now }

    init(source: any EventTapSource) {
        self.source = source
    }

    /// `consumes`: the handler may return `.consume`, so the tap must be active (`.defaultTap`) while it is registered
    @discardableResult
    func add(matching types: Set<CGEventType>, consumes: Bool = true, _ handler: @escaping @MainActor (CGEvent) -> Disposition) -> Token {
        nextId += 1
        let token = Token(id: nextId)
        handlers.append((token, Handler(types: types, consumes: consumes, body: handler)))
        sync()
        return token
    }

    /// Runs when the tap goes away or macOS switches it off: events in flight (a gesture's end, a mouse-up) are lost,
    /// so every session that waits for one must end here
    func onInterrupt(_ handler: @escaping @MainActor () -> Void) {
        interruptHandlers.append(handler)
    }

    func remove(_ token: Token) {
        handlers.removeAll { $0.token == token }
        sync()
    }

    /// Installs, re-creates or removes the tap to match the handlers and `gestures.enabled`. Called on config reload
    func sync() {
        let wanted: (mask: CGEventMask, active: Bool)? = isEnabled() && !handlers.isEmpty
            ? (
                handlers.reduce(CGEventMask(0)) { mask, entry in entry.handler.types.reduce(mask) { $0 | (CGEventMask(1) << $1.rawValue) } },
                handlers.contains { $0.handler.consumes },
            )
            : nil
        if wanted?.mask == installed?.mask && wanted?.active == installed?.active { return }
        retryTask?.cancel()
        retryTask = nil
        if installed != nil {
            source.uninstall()
            installed = nil
            interrupt()
        }
        guard let wanted else {
            retryAttempt = 0
            return
        }
        if source.install(mask: wanted.mask, active: wanted.active, callback: { [weak self] type, event in self?.handle(type, event) ?? false }) {
            installed = wanted
            retryAttempt = 0
        } else {
            log("tap refused: no Accessibility permission?")
            scheduleRetry()
        }
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        let delaySeconds = min(30, 2 << min(retryAttempt, 4))
        retryAttempt += 1
        retryTask = Task.startUnstructured { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard let self, !Task.isCancelled, installed == nil else { return }
            sync()
        }
    }

    /// Every handler that matches sees the event in registration order until one consumes it
    func route(_ type: CGEventType, _ event: CGEvent) -> Disposition {
        if event.getIntegerValueField(.eventSourceUserData) == Self.replayMarker { return .pass }
        for (_, handler) in handlers where handler.types.contains(type) {
            if handler.body(event) == .consume { return installed?.active == true ? .consume : .pass }
        }
        return .pass
    }

    /// True: drop the event
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                // macOS turns a slow or interrupted tap off; it must come back or every gesture dies silently
                source.reenable()
                interrupt()
                log("tap re-enabled after \(type == .tapDisabledByTimeout ? "timeout" : "user input")")
                return false
            default:
                return route(type, event) == .consume
        }
    }

    private func interrupt() {
        for handler in interruptHandlers { handler() }
    }

    /// At most once per `logInterval`, so a tap that keeps timing out doesn't flood the log
    private func log(_ message: String) {
        let now = now()
        if let lastLog, now - lastLog < Self.logInterval { return }
        lastLog = now
        tapLog.notice("\(message, privacy: .public)")
    }
}

/// `gestures.enabled` installs or removes the tap, on launch and on every config reload
@MainActor func syncGestures(_ config: Config) {
    if isUnitTest { return } // Never a real tap in the test process
    if config.gestures.enabled { GestureControllers.startOnce() }
    EventTap.shared.sync()
}

/// The real `CGEvent.tapCreate` at the session level, head-inserted so a consumed event reaches no other app
@MainActor
private final class CGEventTapSource: EventTapSource {
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    // periphery:ignore - keeps the callback alive: the tap holds it only as an unretained userInfo pointer
    private var box: CallbackBox?

    private final class CallbackBox {
        let callback: @MainActor (CGEventType, CGEvent) -> Bool
        init(_ callback: @escaping @MainActor (CGEventType, CGEvent) -> Bool) { self.callback = callback }
    }

    func install(mask: CGEventMask, active: Bool, callback: @escaping @MainActor (CGEventType, CGEvent) -> Bool) -> Bool {
        let box = CallbackBox(callback)
        let tap = unsafe CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: active ? .defaultTap : .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo = unsafe userInfo else { return unsafe Unmanaged.passUnretained(event) }
                let box = unsafe Unmanaged<CallbackBox>.fromOpaque(userInfo).takeUnretainedValue()
                // The run loop source is on the main run loop, so the callback runs on the main thread
                let drop = MainActor.assumeIsolated { box.callback(type, event) }
                return drop ? nil : unsafe Unmanaged.passUnretained(event)
            },
            userInfo: unsafe Unmanaged.passUnretained(box).toOpaque(),
        )
        guard let tap else { return false }
        let runLoopSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.runLoopSource = runLoopSource
        self.box = box
        return true
    }

    func uninstall() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        runLoopSource = nil
        box = nil
    }

    func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }
}
