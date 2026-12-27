// The key that signs the updates. The app holds only its public half, and installs nothing else.
//
//   swift scripts/update-key.swift create       makes the key and prints its public half
//   swift scripts/update-key.swift sign FILE    writes FILE.sig, to publish beside FILE
//
// The private half stays in the Keychain of this Mac, under the name below. macOS asks for the password every
// time something reads it. Keep a copy in a password manager: without it, the apps already installed refuse
// every new version.

import CryptoKit
import Foundation
import Security

let name = "Shortcut Launcher update key"
let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: name, kSecAttrAccount: "ed25519"]

func stop(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func explain(_ status: OSStatus) -> String {
    SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
}

func create() {
    guard SecItemCopyMatching(item as CFDictionary, nil) == errSecItemNotFound else {
        stop("There is already a key. A new one would make the installed apps refuse the updates.")
    }
    // No program is trusted, not even this one.
    var access: SecAccess?
    let prepared = SecAccessCreate(name as CFString, [] as CFArray, &access)
    guard prepared == errSecSuccess, let access else { stop(explain(prepared)) }
    let key = Curve25519.Signing.PrivateKey()
    var new = item
    new[kSecAttrLabel] = name
    new[kSecAttrAccess] = access
    new[kSecValueData] = Data(key.rawRepresentation.base64EncodedString().utf8)
    let added = SecItemAdd(new as CFDictionary, nil)
    guard added == errSecSuccess else { stop(explain(added)) }
    print(key.publicKey.rawRepresentation.base64EncodedString())
}

func sign(_ file: URL) throws {
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../Sources/ShortcutCore/AppUpdate.swift")
    var query = item
    query[kSecReturnData] = true
    var found: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &found)
    guard status == errSecSuccess, let secret = found as? Data else { stop(explain(status)) }
    guard let raw = Data(base64Encoded: secret), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        stop("What is in the Keychain is not a key.")
    }
    guard try String(contentsOf: source, encoding: .utf8).contains("\"\(key.publicKey.rawRepresentation.base64EncodedString())\"") else {
        stop("The app has the public half of another key.")
    }
    let signature = try key.signature(for: Data(contentsOf: file)).base64EncodedString()
    try Data((signature + "\n").utf8).write(to: file.appendingPathExtension("sig"))
    print("Signed \(file.lastPathComponent)")
}

switch CommandLine.arguments.dropFirst().first {
case "create": create()
case "sign" where CommandLine.arguments.count == 3: try sign(URL(fileURLWithPath: CommandLine.arguments[2]))
default: stop("Usage: swift scripts/update-key.swift create | sign FILE")
}
