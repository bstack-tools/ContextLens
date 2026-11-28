import Foundation

/// A sample takes one event/label pair. A newer event survives an older sample's commit.
package struct CaptureEvents {
    package struct Click: Equatable {
        fileprivate let id = UUID()
        package let caption: String
        package let label: String?
    }

    private var generation: UUID?
    package private(set) var pending: Click?
    package init() {}

    package mutating func begin() -> UUID {
        let id = UUID()
        generation = id
        pending = nil
        return id
    }

    package func isCurrent(_ id: UUID) -> Bool { generation == id }

    package mutating func end(_ id: UUID) {
        guard isCurrent(id) else { return }
        generation = nil
        pending = nil
    }

    package mutating func record(caption: String, label: String?, generation: UUID) {
        guard isCurrent(generation) else { return }
        pending = Click(caption: caption, label: label)
    }

    package mutating func consume(_ click: Click?, generation: UUID) {
        guard isCurrent(generation), pending == click else { return }
        pending = nil
    }
}
