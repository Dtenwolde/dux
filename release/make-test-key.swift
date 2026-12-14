// Makes an EdDSA key pair for a check that must not use the release key (release/test-update-local.sh
// files): prints the private key as `sign_update --ed-key-file` reads it, then the public key as
// SUPublicEDKey has it, each base64 on a line of its own. The pair exists only in the check's folder.
//
//   swift make-test-key.swift
import CryptoKit
import Foundation

let key = Curve25519.Signing.PrivateKey()
print(key.rawRepresentation.base64EncodedString())
print(key.publicKey.rawRepresentation.base64EncodedString())
