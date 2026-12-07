import AppKit
import SwiftUI

struct ShortcutSettingsView: View {
    @Environment(ShortcutStore.self) private var shortcuts

    var body: some View {
        Form {
            ForEach(ShortcutGroup.allCases, id: \.self) { group in
                Section(group.rawValue) {
                    ForEach(ShortcutAction.allCases.filter { $0.group == group }, id: \.self) { action in
                        LabeledContent(action.title) {
                            ShortcutRecorder(action: action)
                        }
                    }
                }
            }
            Section("Navigation") {
                LabeledContent("Clear the selection or go back", value: "Esc")
                LabeledContent("Refresh the list", value: "⌘R")
                LabeledContent("Next or previous sidebar tab", value: "⌃Tab")
            }
            Section {
                HStack {
                    Spacer()
                    Button("Restore Defaults") { shortcuts.restoreDefaults() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Shows the key an action is bound to and records a new one when it is clicked.
private struct ShortcutRecorder: View {
    let action: ShortcutAction

    @Environment(ShortcutStore.self) private var shortcuts

    var body: some View {
        RecorderField(text: shortcuts.chord(for: action)?.label ?? "Not set") { chord in
            shortcuts.set(chord, for: action)
        }
        .frame(width: 96, height: 22)
    }
}

private struct RecorderField: NSViewRepresentable {
    let text: String
    let onRecord: (KeyChord) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderView {
        let view = ShortcutRecorderView()
        view.text = text
        view.onRecord = onRecord
        return view
    }

    func updateNSView(_ view: ShortcutRecorderView, context: Context) {
        view.text = text
        view.onRecord = onRecord
    }
}

final class ShortcutRecorderView: NSView {
    var text = "" {
        didSet { needsDisplay = true }
    }
    var onRecord: ((KeyChord) -> Void)?

    private var isRecording = false {
        didSet { needsDisplay = true }
    }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 96, height: 22) }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.25) : NSColor.quaternaryLabelColor)
            .setFill()
        path.fill()

        let label = isRecording ? "Press a key" : text
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium),
            .foregroundColor: isRecording ? NSColor.controlAccentColor : NSColor.labelColor,
        ]
        let size = label.size(withAttributes: attributes)
        let origin = NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)
        label.draw(at: origin, withAttributes: attributes)

        if isRecording {
            NSColor.controlAccentColor.setStroke()
            path.lineWidth = 2
            path.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        guard !event.modifierFlags.contains(.control), let chord = KeyChord(event: event) else {
            // Command and control belong to the menus and the fixed navigation keys, and the key
            // may not be one a shortcut can store.
            NSSound.beep()
            return
        }
        // Escape gives up instead of clearing the action, which the recorder can't show either way.
        guard chord != KeyChord(key: .escape) else {
            stopRecording()
            return
        }
        onRecord?(chord)
        stopRecording()
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        window?.makeFirstResponder(nil)
    }
}
