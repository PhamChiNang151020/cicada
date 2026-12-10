import Foundation
import Testing
@testable import Cicada

@MainActor @Suite struct SessionFoldersTests {
    func folders() -> SessionFolders {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cicada-folders-\(UUID().uuidString)")
        return SessionFolders(supportRoot: root)
    }

    @Test func createRenameDeleteKeepsSessions() {
        let f = folders()
        let a = f.create(named: "Work")
        #expect(f.folders.count == 1)
        f.rename(a.id, to: "Calls")
        #expect(f.folders.first?.name == "Calls")
        f.move(session: "s1", to: a.id)
        f.move(session: "s2", to: a.id)
        #expect(f.folderID(containing: "s1") == a.id)
        f.delete(a.id)
        #expect(f.folders.isEmpty)
        #expect(f.folderID(containing: "s1") == nil)
    }

    @Test func moveBetweenFoldersAndUngroup() {
        let f = folders()
        let a = f.create(named: "A")
        let b = f.create(named: "B")
        f.move(session: "s1", to: a.id)
        f.move(session: "s1", to: b.id)
        #expect(f.folderID(containing: "s1") == b.id)
        #expect(f.folders.first { $0.id == a.id }?.sessionIDs.contains("s1") != true)
        f.move(session: "s1", to: nil)
        #expect(f.folderID(containing: "s1") == nil)
    }

    @Test func pruneDropsMissingSessions() {
        let f = folders()
        let a = f.create(named: "A")
        f.move(session: "keep", to: a.id)
        f.move(session: "gone", to: a.id)
        f.prune(existing: ["keep"])
        #expect(f.folders.first?.sessionIDs == ["keep"])
    }
}
