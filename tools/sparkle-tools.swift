#!/usr/bin/env swift
import CryptoKit
import Foundation

// Signing and appcast tooling for Sparkle, using Ed25519 keys from CryptoKit so
// no external tools or keychain items are needed.

let repoURL = "https://github.com/SeriousBug/mac-player-for-nebula"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func readPrivateKey(_ path: String) -> Curve25519.Signing.PrivateKey {
    guard let encoded = try? String(contentsOfFile: path, encoding: .utf8),
          let data = Data(base64Encoded: encoded.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data)
    else { fail("Cannot read an Ed25519 private key at \(path)") }
    return key
}

func signature(of path: String, key: Curve25519.Signing.PrivateKey) -> (signature: String, length: Int) {
    guard let data = FileManager.default.contents(atPath: path) else { fail("Cannot read \(path)") }
    guard let signature = try? key.signature(for: data) else { fail("Signing \(path) failed") }
    return (signature.base64EncodedString(), data.count)
}

func plistValue(_ key: String, in app: String) -> String {
    let path = app + "/Contents/Info.plist"
    guard let plist = NSDictionary(contentsOfFile: path), let value = plist[key] as? String else {
        fail("\(path) has no \(key)")
    }
    return value
}

func xmlEscaped(_ string: String) -> String {
    string
        .replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

func paddedToThreeParts(_ version: String) -> String {
    let parts = version.split(separator: ".")
    return parts.count >= 3 ? version : version + String(repeating: ".0", count: 3 - parts.count)
}

func appcastItem(app: String, diskImage: String, key: Curve25519.Signing.PrivateKey) -> String {
    let shortVersion = plistValue("CFBundleShortVersionString", in: app)
    let version = plistValue("CFBundleVersion", in: app)
    let minimumSystem = paddedToThreeParts(plistValue("LSMinimumSystemVersion", in: app))
    let signed = signature(of: diskImage, key: key)
    let downloadURL = "\(repoURL)/releases/download/v\(shortVersion)/PlayerForNebula.dmg"
    let date = Date.formattedRFC822(Date.now)

    return [
        "<item>",
        "    <title>Version \(shortVersion)</title>",
        "    <link>\(repoURL)/releases/tag/v\(shortVersion)</link>",
        "    <sparkle:version>\(version)</sparkle:version>",
        "    <sparkle:shortVersionString>\(shortVersion)</sparkle:shortVersionString>",
        "    <sparkle:minimumSystemVersion>\(minimumSystem)</sparkle:minimumSystemVersion>",
        "    <pubDate>\(date)</pubDate>",
        "    <enclosure url=\"\(xmlEscaped(downloadURL))\" sparkle:edSignature=\"\(signed.signature)\" length=\"\(signed.length)\" type=\"application/octet-stream\" />",
        "</item>",
    ]
    .map { "        " + $0 }
    .joined(separator: "\n")
}

func itemVersion(of item: String) -> String? {
    item.firstMatch(of: #/<sparkle:version>([^<]+)</#).map { String($0.output.1) }
}

func addToAppcast(appcast path: String, app: String, diskImage: String, key: Curve25519.Signing.PrivateKey) {
    guard let appcast = try? String(contentsOfFile: path, encoding: .utf8) else { fail("Cannot read \(path)") }
    let item = appcastItem(app: app, diskImage: diskImage, key: key)
    let version = plistValue("CFBundleVersion", in: app)

    let marker = "<!-- releases -->"
    guard let markerRange = appcast.range(of: marker) else { fail("\(path) is missing its \(marker) marker") }
    let head = appcast[..<markerRange.upperBound]
    let tail = String(appcast[markerRange.upperBound...])

    let existingItems = tail.matches(of: #/\s*<item>[\s\S]*?</item>/#).map { String($0.output) }
    let keptItems = existingItems
        .filter { itemVersion(of: $0) != version }
        .map { "        " + $0.trimmingCharacters(in: .whitespacesAndNewlines) }

    var rest = tail
    for existing in existingItems {
        rest = rest.replacingOccurrences(of: existing, with: "")
    }

    let items = ([item] + keptItems).joined(separator: "\n")
    let updated = String(head) + "\n" + items + "\n" + rest.drop(while: \.isNewline)

    try! updated.write(toFile: path, atomically: true, encoding: .utf8)
    print(existingItems.count == keptItems.count ? "Added version \(version) to \(path)" : "Replaced the \(version) item in \(path)")
}

extension Date {
    static func formattedRFC822(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter.string(from: date)
    }
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    fail("""
        Usage:
          sparkle-tools.swift generate-key <private-key-path>   Prints the public key for SUPublicEDKey
          sparkle-tools.swift sign <private-key-path> <file>    Prints enclosure attributes for a file
          sparkle-tools.swift appcast <private-key-path> <appcast-path> <dmg-path> <app-path>
        """)
}

switch arguments[1] {
case "generate-key":
    guard arguments.count == 3 else { fail("generate-key takes a private key path") }
    let key = Curve25519.Signing.PrivateKey()
    let path = arguments[2]
    try! key.rawRepresentation.base64EncodedString().write(toFile: path, atomically: true, encoding: .utf8)
    try! FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "sign":
    guard arguments.count == 4 else { fail("sign takes a private key path and a file") }
    let signed = signature(of: arguments[3], key: readPrivateKey(arguments[2]))
    print("sparkle:edSignature=\"\(signed.signature)\" length=\"\(signed.length)\"")
case "appcast":
    guard arguments.count == 6 else { fail("appcast takes a private key path, an appcast path, a dmg path and an app path") }
    addToAppcast(
        appcast: arguments[3],
        app: arguments[5],
        diskImage: arguments[4],
        key: readPrivateKey(arguments[2])
    )
default:
    fail("Unknown command \(arguments[1])")
}
