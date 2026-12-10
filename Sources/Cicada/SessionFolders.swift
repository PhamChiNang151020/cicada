import Foundation

struct SessionFolder: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var name: String
    var sessionIDs: [String]
}

@MainActor
final class SessionFolders: ObservableObject {
    @Published private(set) var folders: [SessionFolder] = []
    @Published var collapsed: Set<String> = []

    private let url: URL
    private var collapsedURL: URL { url.deletingLastPathComponent().appendingPathComponent("folder-collapsed.json") }

    init(supportRoot: URL? = nil) {
        let base = supportRoot ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(DevBuild.supportFolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("folders.json")
        load()
    }

    func create(named name: String) -> SessionFolder {
        let clean = Self.clean(name).isEmpty ? L("未命名文件夹") : Self.clean(name)
        let folder = SessionFolder(id: UUID().uuidString, name: clean, sessionIDs: [])
        folders.append(folder)
        save()
        return folder
    }

    func rename(_ id: String, to name: String) {
        guard let i = index(id) else { return }
        let clean = Self.clean(name)
        guard !clean.isEmpty else { return }
        folders[i].name = clean
        save()
    }

    func delete(_ id: String) {
        folders.removeAll { $0.id == id }
        collapsed.remove(id)
        save()
        saveCollapsed()
    }

    func move(session sessionID: String, to folderID: String?) {
        for i in folders.indices {
            folders[i].sessionIDs.removeAll { $0 == sessionID }
        }
        if let folderID, let i = index(folderID) {
            if !folders[i].sessionIDs.contains(sessionID) {
                folders[i].sessionIDs.insert(sessionID, at: 0)
            }
        }
        save()
    }

    func folderID(containing sessionID: String) -> String? {
        folders.first { $0.sessionIDs.contains(sessionID) }?.id
    }

    func toggleCollapsed(_ id: String) {
        if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
        saveCollapsed()
    }

    func isCollapsed(_ id: String) -> Bool { collapsed.contains(id) }

    func prune(existing sessionIDs: Set<String>) {
        var changed = false
        for i in folders.indices {
            let before = folders[i].sessionIDs
            folders[i].sessionIDs = before.filter { sessionIDs.contains($0) }
            if folders[i].sessionIDs != before { changed = true }
        }
        if changed { save() }
    }

    private func index(_ id: String) -> Int? { folders.firstIndex { $0.id == id } }

    private func load() {
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: url),
           let list = try? decoder.decode([SessionFolder].self, from: data) {
            folders = list
        }
        if let data = try? Data(contentsOf: collapsedURL),
           let ids = try? decoder.decode([String].self, from: data) {
            collapsed = Set(ids)
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(folders) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func saveCollapsed() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(Array(collapsed).sorted()) else { return }
        try? data.write(to: collapsedURL, options: .atomic)
    }

    private static func clean(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
