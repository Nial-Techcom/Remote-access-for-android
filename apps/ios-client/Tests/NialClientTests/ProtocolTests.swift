import XCTest
@testable import NialClient

/// Vérifie le client contre les vecteurs de test partagés avec le serveur (docs/protocole/vecteurs.json).
final class ProtocolTests: XCTestCase {
    private func vectors() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("vecteurs.json")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func envelope() throws -> (Envelope, String, [String: Any]) {
        let v = try vectors()
        let cmd = try XCTUnwrap(v["commande"] as? [String: Any])
        let raw = try JSONSerialization.data(withJSONObject: try XCTUnwrap(cmd["enveloppe"]))
        return (try JSONDecoder().decode(Envelope.self, from: raw), try XCTUnwrap(cmd["serverPublicKeySpkiB64"] as? String), cmd)
    }

    func testChaineDeSignatureIdentiqueAuServeur() throws {
        let (e, _, cmd) = try envelope()
        XCTAssertEqual(Proto.signingString(e), cmd["signingString"] as? String)
        XCTAssertEqual(Proto.sha256Hex(Data(e.payload.utf8)), cmd["payloadSha256"] as? String)
    }

    func testSignatureValideAcceptee() throws {
        let (e, key, _) = try envelope()
        XCTAssertTrue(Proto.verify(e, serverKeyB64: key))
    }

    func testFalsificationsRefusees() throws {
        let (e, key, _) = try envelope()
        var x = e; x.payload = "{\"level\":1}"; XCTAssertFalse(Proto.verify(x, serverKeyB64: key))
        x = e; x.type = "playback.pause"; XCTAssertFalse(Proto.verify(x, serverKeyB64: key))
        x = e; x.seq = 8; XCTAssertFalse(Proto.verify(x, serverKeyB64: key))
        x = e; x.deviceId = "autre"; XCTAssertFalse(Proto.verify(x, serverKeyB64: key))
        x = e; x.sig = "AAAA"; XCTAssertFalse(Proto.verify(x, serverKeyB64: key))
        x = e; x.sig = "%%%"; XCTAssertFalse(Proto.verify(x, serverKeyB64: key))
    }

    func testMauvaiseCleRefusee() throws {
        let (e, _, _) = try envelope()
        XCTAssertFalse(Proto.verify(e, serverKeyB64: "MCowBQYDK2VwAyEAGb9ECWmEzf6FQbrBZ9w7lshQhqowtrbLDFw4rXAxZuE="))
    }

    func testChaineDAuthentification() throws {
        let a = try XCTUnwrap(try vectors()["authentificationAppareil"] as? [String: Any])
        let s = Proto.authString(deviceId: a["deviceId"] as! String, nonce: a["nonce"] as! String, ts: (a["ts"] as! NSNumber).int64Value)
        XCTAssertEqual(s, a["signingString"] as? String)
    }

    func testHttpsObligatoire() throws {
        XCTAssertEqual(try Api.normalize(" https://nial.exemple.fr/ "), "https://nial.exemple.fr")
        XCTAssertThrowsError(try Api.normalize("http://nial.exemple.fr"))
    }
}
