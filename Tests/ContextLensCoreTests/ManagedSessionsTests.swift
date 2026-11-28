import XCTest
@testable import ContextLensCore

final class ManagedSessionsTests: XCTestCase {
    func testRetentionPreservesActiveAliasAndRequiresManagedDirectoryForDeletion() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: root) }
        let base = root.appendingPathComponent("managed")
        let active = base.appendingPathComponent("active", isDirectory: true)
        let expired = base.appendingPathComponent("expired")
        let external = root.appendingPathComponent("external")
        let older = Date(timeIntervalSince1970: 1_700_000_000)
        for folder in [active, expired, external] {
            try SessionStore.save(Session(id: folder.lastPathComponent, createdAt: older), to: folder)
        }
        let outsideLink = base.appendingPathComponent("external")
        let activeAlias = root.appendingPathComponent("alias")
        try manager.createSymbolicLink(at: outsideLink, withDestinationURL: external)
        try manager.createSymbolicLink(at: activeAlias, withDestinationURL: active)
        XCTAssertThrowsError(try ManagedSessions.removeExpired(in: base, active: root.appendingPathComponent("missing"), before: Date()))
        XCTAssertTrue(manager.fileExists(atPath: expired.path))
        XCTAssertEqual(try ManagedSessions.removeExpired(in: base, active: activeAlias, before: Date()), 1)
        XCTAssertTrue(manager.fileExists(atPath: active.path))
        XCTAssertFalse(manager.fileExists(atPath: expired.path))
        XCTAssertThrowsError(try ManagedSessions.delete(outsideLink, id: "external", in: base))
        XCTAssertTrue(manager.fileExists(atPath: external.path))
        try ManagedSessions.delete(active, id: "active", in: base)
        XCTAssertFalse(manager.fileExists(atPath: active.path))
    }
}
