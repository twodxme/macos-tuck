// Tuck's update signing key (Ed25519, like Sparkle's): the release zip is
// signed with the private key, and Tuck checks the signature with the
// public key built into it before installing an update.
//
//   swift scripts/update-key.swift generate      -> prints a new key pair
//   UPDATE_SIGNING_KEY=... swift scripts/update-key.swift sign build/Tuck.zip
//                                               -> writes build/Tuck.zip.sig
//
// The private key goes in the UPDATE_SIGNING_KEY repository secret (and
// somewhere safe offline); the public key in Updater.updatePublicKey.
// Replacing the key means every installed Tuck stops accepting updates
// until people install one by hand, so keep it.
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(1)
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "generate":
  let key = Curve25519.Signing.PrivateKey()
  print("private (UPDATE_SIGNING_KEY secret): \(key.rawRepresentation.base64EncodedString())")
  print("public (Updater.updatePublicKey):    \(key.publicKey.rawRepresentation.base64EncodedString())")
case "sign":
  guard let path = args.dropFirst().first else { fail("usage: sign <file>") }
  guard let encoded = ProcessInfo.processInfo.environment["UPDATE_SIGNING_KEY"],
        let raw = Data(base64Encoded: encoded.trimmingCharacters(in: .whitespacesAndNewlines)),
        let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
    fail("UPDATE_SIGNING_KEY isn't a base64 Ed25519 private key")
  }
  let file = URL(fileURLWithPath: path)
  guard let data = try? Data(contentsOf: file) else { fail("can't read \(path)") }
  let signature = try key.signature(for: data)
  guard key.publicKey.isValidSignature(signature, for: data) else { fail("signature didn't verify") }
  try (signature.base64EncodedString() + "\n").write(to: file.appendingPathExtension("sig"), atomically: true, encoding: .utf8)
  print("wrote \(path).sig")
default:
  fail("usage: update-key.swift generate | sign <file>")
}
