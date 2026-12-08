import AppKit
import SwiftUI

/// Which screens a key press reaches. Every screen that takes keys registers one handler, and only
/// the one on top handles a press, so a video over a grid takes the keys away from the grid.
enum KeyScope {
    /// Also runs when another screen is on top, like the keys that switch sidebar tabs.
    case global
    /// Runs only while no screen above it takes keys.
    case screen
}

/// One key monitor for the whole app. Screens come and go, and the order AppKit calls several
/// monitors in isn't defined, so the router keeps the order itself.
@MainActor
@Observable
final class KeyRouter {
    private struct Registration {
        let id: UUID
        let scope: KeyScope
        let handle: (KeyChord) -> Bool
    }

    private var registrations: [Registration] = []
    private var monitor: Any?

    func register(scope: KeyScope = .screen, handle: @escaping (KeyChord) -> Bool) -> UUID {
        let id = UUID()
        registrations.append(Registration(id: id, scope: scope, handle: handle))
        start()
        return id
    }

    func unregister(_ id: UUID) {
        registrations.removeAll { $0.id == id }
        guard registrations.isEmpty, let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // The monitor runs on the main thread, and the chord is what the screens act on.
            guard let chord = KeyChord(event: event) else { return event }
            let handled = MainActor.assumeIsolated { self?.handle(chord) ?? false }
            return handled ? nil : event
        }
    }

    private func handle(_ chord: KeyChord) -> Bool {
        // Other windows, like Settings, keep their own keys.
        guard let window = NSApp.keyWindow, MainWindow.isTracked(window) else { return false }
        // Text fields and the shortcut recorder take the keys typed into them.
        if window.firstResponder is NSTextView || window.firstResponder is ShortcutRecorderView { return false }

        for registration in registrations.reversed() where registration.scope == .global {
            if registration.handle(chord) { return true }
        }
        // The screen on top decides, including keys it doesn't use, so nothing below it acts on them.
        return registrations.last { $0.scope == .screen }?.handle(chord) ?? false
    }
}

/// The windows the library lives in, so key handling ignores other windows like Settings.
@MainActor
enum MainWindow {
    private static let windows = NSHashTable<NSWindow>.weakObjects()

    static func track(_ window: NSWindow?) {
        guard let window else { return }
        windows.add(window)
    }

    static func isTracked(_ window: NSWindow) -> Bool {
        windows.contains(window)
    }
}

/// Pushes a library route onto the tab's navigation stack, for opening an item from the keyboard.
struct NavigateAction {
    var push: (any Hashable) -> Void

    func callAsFunction(_ value: some Hashable) {
        push(value)
    }
}

extension EnvironmentValues {
    /// Whether the screen was pushed onto a navigation stack, so Escape leaves it.
    @Entry var dismissesOnEscape = false

    var navigate: NavigateAction {
        get { self[NavigateActionKey.self] }
        set { self[NavigateActionKey.self] = newValue }
    }

    private struct NavigateActionKey: EnvironmentKey {
        nonisolated(unsafe) static let defaultValue = NavigateAction { _ in }
    }
}

private struct KeyHandling: ViewModifier {
    let scope: KeyScope
    let handle: (KeyChord) -> Bool

    @Environment(KeyRouter.self) private var router
    @State private var box = HandlerBox()
    @State private var registration: UUID?

    func body(content: Content) -> some View {
        // The handler reads state that changes while the screen is up, so the router calls the latest
        // one through this box instead of a copy taken when the view appeared.
        box.handle = handle
        return content
            .onAppear {
                guard registration == nil else { return }
                registration = router.register(scope: scope) { [box] chord in box.handle?(chord) ?? false }
            }
            .onDisappear {
                if let registration { router.unregister(registration) }
                registration = nil
            }
    }

    @MainActor
    final class HandlerBox {
        var handle: ((KeyChord) -> Bool)?
    }
}

extension View {
    /// Handles key presses while this view is on screen.
    func handlesKeys(scope: KeyScope = .screen, _ handle: @escaping (KeyChord) -> Bool) -> some View {
        modifier(KeyHandling(scope: scope, handle: handle))
    }
}
