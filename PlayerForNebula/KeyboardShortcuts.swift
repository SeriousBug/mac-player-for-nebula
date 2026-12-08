import AppKit
import SwiftUI

/// A key plus the modifiers a shortcut can carry. Control is only there so the fixed ⌃Tab tab
/// switching can travel through the same model; the shortcut recorder refuses it.
struct KeyChord: Hashable, Codable, Sendable, CustomStringConvertible {
    var key: Key
    var shift = false
    var option = false
    var control = false

    /// The stored form, like `"h"`, `"space"` or `"shift+arrowright"`.
    var description: String {
        [(shift ? "shift" : nil), (option ? "option" : nil), (control ? "control" : nil), key.rawValue]
            .compactMap { $0 }
            .joined(separator: "+")
    }

    /// How the chord reads in Settings, like `⇧←`.
    var label: String {
        (control ? "⌃" : "") + (shift ? "⇧" : "") + (option ? "⌥" : "") + key.label
    }

    init(key: Key, shift: Bool = false, option: Bool = false, control: Bool = false) {
        self.key = key
        self.shift = shift
        self.option = option
        self.control = control
    }

    init?(_ description: String) {
        var parts = description.split(separator: "+").map(String.init)
        guard let name = parts.popLast() else { return nil }
        var modifiers: Set<String> = []
        for part in parts {
            guard ["shift", "option", "control"].contains(part) else { return nil }
            modifiers.insert(part)
        }
        guard let key = Key(rawValue: name) else { return nil }
        self.init(
            key: key,
            shift: modifiers.contains("shift"),
            option: modifiers.contains("option"),
            control: modifiers.contains("control")
        )
    }

    /// The chord for a key press, or nil for a key a shortcut can't use or one pressed with command,
    /// which belongs to the menus.
    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.contains(.command), let key = Key(event: event) else { return nil }
        self.init(
            key: key,
            shift: flags.contains(.shift),
            option: flags.contains(.option),
            control: flags.contains(.control)
        )
    }

    init(from decoder: Decoder) throws {
        let description = try decoder.singleValueContainer().decode(String.self)
        guard let chord = KeyChord(description) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "\(description) is not a key chord"))
        }
        self = chord
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

extension KeyChord {
    /// The keys a shortcut can be bound to, named the way the stored form spells them.
    struct Key: RawRepresentable, Hashable, Sendable {
        let rawValue: String

        init?(rawValue: String) {
            guard Self.known.contains(rawValue) else { return nil }
            self.rawValue = rawValue
        }

        static let space = Key(rawValue: "space")!
        static let escape = Key(rawValue: "escape")!
        static let returnKey = Key(rawValue: "return")!
        static let arrowLeft = Key(rawValue: "arrowleft")!
        static let arrowRight = Key(rawValue: "arrowright")!
        static let arrowUp = Key(rawValue: "arrowup")!
        static let arrowDown = Key(rawValue: "arrowdown")!

        static let known: Set<String> = {
            var names = Set("abcdefghijklmnopqrstuvwxyz0123456789".map(String.init))
            names.formUnion([
                "space", "escape", "return", "tab", "delete",
                "arrowleft", "arrowright", "arrowup", "arrowdown",
                ",", ".", "/", "[", "]", "-", "=", ";", "'",
            ])
            return names
        }()

        var label: String {
            switch rawValue {
            case "space": "Space"
            case "escape": "Esc"
            case "return": "Return"
            case "tab": "Tab"
            case "delete": "Delete"
            case "arrowleft": "←"
            case "arrowright": "→"
            case "arrowup": "↑"
            case "arrowdown": "↓"
            default: rawValue.uppercased()
            }
        }

        /// Reads the key by its hardware code where the code is stable across layouts, and by the
        /// character it types for letters, which move between keyboard layouts.
        init?(event: NSEvent) {
            switch Int(event.keyCode) {
            case 49: self = .space
            case 53: self = .escape
            case 36: self = .returnKey
            case 48: self = Self.named("tab")
            case 51: self = Self.named("delete")
            case 123: self = .arrowLeft
            case 124: self = .arrowRight
            case 125: self = .arrowDown
            case 126: self = .arrowUp
            case 18: self = Self.named("1")
            case 19: self = Self.named("2")
            case 20: self = Self.named("3")
            case 21: self = Self.named("4")
            case 23: self = Self.named("5")
            case 22: self = Self.named("6")
            case 26: self = Self.named("7")
            case 28: self = Self.named("8")
            case 25: self = Self.named("9")
            case 29: self = Self.named("0")
            case 43: self = Self.named(",")
            case 47: self = Self.named(".")
            case 44: self = Self.named("/")
            case 33: self = Self.named("[")
            case 30: self = Self.named("]")
            case 27: self = Self.named("-")
            case 24: self = Self.named("=")
            case 41: self = Self.named(";")
            case 39: self = Self.named("'")
            default:
                guard let character = event.charactersIgnoringModifiers?.lowercased().first, character.isLetter,
                      let key = Key(rawValue: String(character))
                else { return nil }
                self = key
            }
        }
    }
}

enum ShortcutGroup: String, CaseIterable {
    case playback = "Playback"
    case lists = "Lists"
}

/// The kinds of screens that take list keys.
enum ShortcutScope {
    case player
    case videoGrid
    case podcastGrid
}

enum ShortcutAction: String, CaseIterable, Codable, Sendable {
    case playPause
    case seekForward5
    case seekBack5
    case seekForward10
    case seekBack10
    case volumeUp
    case volumeDown
    case mute
    case frameForward
    case frameBack
    case toggleSubtitles
    case toggleFullScreen
    case moveLeft
    case moveDown
    case moveUp
    case moveRight
    case openSelected
    case toggleWatchLater
    case toggleSaved

    var title: String {
        switch self {
        case .playPause: "Play / Pause"
        case .seekForward5: "Seek Forward 5 Seconds"
        case .seekBack5: "Seek Back 5 Seconds"
        case .seekForward10: "Seek Forward 10 Seconds"
        case .seekBack10: "Seek Back 10 Seconds"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .mute: "Mute"
        case .frameForward: "Next Frame"
        case .frameBack: "Previous Frame"
        case .toggleSubtitles: "Toggle Subtitles"
        case .toggleFullScreen: "Toggle Full Screen"
        case .moveLeft: "Move Left"
        case .moveDown: "Move Down"
        case .moveUp: "Move Up"
        case .moveRight: "Move Right"
        case .openSelected: "Open the Selected Item"
        case .toggleWatchLater: "Add or Remove from Watch Later"
        case .toggleSaved: "Add or Remove from Saved Episodes"
        }
    }

    var group: ShortcutGroup {
        switch self {
        case .moveLeft, .moveDown, .moveUp, .moveRight, .openSelected, .toggleWatchLater, .toggleSaved: .lists
        default: .playback
        }
    }

    /// The screens that act on the action. Two actions can share a key as long as no screen
    /// shows both, which is how `s` adds to watch later on videos and saves podcast episodes.
    var scopes: Set<ShortcutScope> {
        switch self {
        case .moveLeft, .moveDown, .moveUp, .moveRight, .openSelected: [.videoGrid, .podcastGrid]
        case .toggleWatchLater: [.videoGrid]
        case .toggleSaved: [.podcastGrid]
        default: [.player]
        }
    }

    var defaultChord: KeyChord {
        switch self {
        case .playPause: KeyChord(key: .space)
        case .seekForward5: KeyChord(key: .arrowRight)
        case .seekBack5: KeyChord(key: .arrowLeft)
        case .seekForward10: KeyChord(key: .named("l"))
        case .seekBack10: KeyChord(key: .named("h"))
        case .volumeUp: KeyChord(key: .named("k"))
        case .volumeDown: KeyChord(key: .named("j"))
        case .mute: KeyChord(key: .named("m"))
        case .frameForward: KeyChord(key: .named("."))
        case .frameBack: KeyChord(key: .named(","))
        case .toggleSubtitles: KeyChord(key: .named("c"))
        case .toggleFullScreen: KeyChord(key: .named("f"))
        case .moveLeft: KeyChord(key: .named("h"))
        case .moveDown: KeyChord(key: .named("j"))
        case .moveUp: KeyChord(key: .named("k"))
        case .moveRight: KeyChord(key: .named("l"))
        case .openSelected: KeyChord(key: .returnKey)
        case .toggleWatchLater: KeyChord(key: .named("s"))
        case .toggleSaved: KeyChord(key: .named("s"))
        }
    }
}

extension KeyChord.Key {
    static func named(_ name: String) -> Self {
        guard let key = Self(rawValue: name) else { preconditionFailure("\(name) is not a known key") }
        return key
    }
}

/// The keys bound to each action. Actions with no binding of their own use their default,
/// and an action whose key was taken by another one is left unset until it is given a new key.
@MainActor
@Observable
final class ShortcutStore {
    private(set) var bindings: [ShortcutAction: KeyChord?] = [:]

    private static let unboundValue = "none"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        for action in ShortcutAction.allCases {
            guard let stored = defaults.string(forKey: Self.key(for: action)) else { continue }
            if stored == Self.unboundValue {
                bindings.updateValue(nil, forKey: action)
            } else if let chord = KeyChord(stored) {
                bindings[action] = chord
            }
        }
    }

    func chord(for action: ShortcutAction) -> KeyChord? {
        bindings[action] ?? action.defaultChord
    }

    /// The action a key press is bound to on a screen, if any.
    func action(for chord: KeyChord, on scope: ShortcutScope) -> ShortcutAction? {
        ShortcutAction.allCases.first { $0.scopes.contains(scope) && self.chord(for: $0) == chord }
    }

    func set(_ chord: KeyChord?, for action: ShortcutAction) {
        if let chord {
            for (other, binding) in bindings
            where other != action && other.scopes.isDisjoint(with: action.scopes) == false && binding == chord {
                bindings.updateValue(nil, forKey: other)
            }
            bindings[action] = chord
        } else {
            bindings.updateValue(nil, forKey: action)
        }
        save()
    }

    func restoreDefaults() {
        bindings = [:]
        for action in ShortcutAction.allCases {
            defaults.removeObject(forKey: Self.key(for: action))
        }
    }

    private func save() {
        for action in ShortcutAction.allCases {
            if let binding = bindings[action] {
                defaults.set(binding?.description ?? Self.unboundValue, forKey: Self.key(for: action))
            } else {
                defaults.removeObject(forKey: Self.key(for: action))
            }
        }
    }

    private static func key(for action: ShortcutAction) -> String {
        "shortcuts.\(action.rawValue)"
    }
}
