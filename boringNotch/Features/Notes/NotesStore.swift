//
//  NotesStore.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Notes, kept on this Mac only. What they say never gets into a log.
//

import Foundation

struct QuickNote: Codable, Equatable, Identifiable {
    let id: UUID
    var text: String
    let created: Date
    var edited: Date
}

@MainActor
final class NotesStore: ObservableObject {
    static let shared = NotesStore(file: .inContainer("notes.json"))

    static let undoDuration: Duration = .seconds(8)

    /// The last one written first.
    @Published private(set) var notes: [QuickNote] = []
    /// The one just deleted, for as long as it can be brought back.
    @Published private(set) var deleted: QuickNote?

    private let file: JSONFile<[QuickNote]>
    private let now: () -> Date
    /// Until it was read, the file must not be written over.
    private var isLoaded = false
    private var undoTask: Task<Void, Never>?

    init(file: JSONFile<[QuickNote]>, now: @escaping () -> Date = { .now }) {
        self.file = file
        self.now = now
    }

    func load() {
        guard !isLoaded else { return }
        do {
            notes = try file.load() ?? []
            isLoaded = true
        } catch {
            Log.app.error("Could not read the notes: \((error as NSError).code, privacy: .public)")
        }
    }

    /// - Returns: Whether it is on disk. If not nothing has changed, and the
    ///   text is still the caller's.
    @discardableResult
    func add(_ text: String) -> Bool {
        let date = now()
        return change { $0.insert(QuickNote(id: UUID(), text: text, created: date, edited: date), at: 0) }
    }

    /// Also when it was deleted meanwhile: then it is a new one.
    @discardableResult
    func edit(_ id: UUID, text: String) -> Bool {
        load()
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return add(text) }
        let date = now()
        return change {
            $0[index].text = text
            $0[index].edited = date
        }
    }

    func delete(_ id: UUID) {
        guard let note = notes.first(where: { $0.id == id }), change({ $0.removeAll { $0.id == id } }) else { return }
        deleted = note
        undoTask?.cancel()
        undoTask = Task { [weak self] in
            try? await Task.sleep(for: Self.undoDuration)
            guard !Task.isCancelled else { return }
            self?.deleted = nil
        }
    }

    func undoDelete() {
        guard let note = deleted else { return }
        let isBack = change { notes in
            notes.insert(note, at: notes.firstIndex { $0.created < note.created } ?? notes.count)
        }
        guard isBack else { return }
        undoTask?.cancel()
        deleted = nil
    }

    private func change(_ body: (inout [QuickNote]) -> Void) -> Bool {
        load()
        guard isLoaded else { return false }
        var changed = notes
        body(&changed)
        do {
            try file.save(changed)
        } catch {
            Log.app.error("Could not save the notes: \((error as NSError).code, privacy: .public)")
            return false
        }
        notes = changed
        return true
    }
}
