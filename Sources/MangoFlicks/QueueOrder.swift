import Foundation
import SwiftUI
import AppKit

/// Reordering the queue. The queue runs in exactly the order it's shown: groups top to bottom, videos inside a
/// group top to bottom. A video that's already being worked on stays where it is.
enum QueueMove {
    case top, up, down, bottom
}

extension QueueStore {
    /// The videos a move or drag acts on: the whole selection if `job` is part of it, otherwise just `job`.
    func movingIDs(for job: ConversionJob?) -> Set<ConversionJob.ID> {
        guard let job else { return selectedIDs }
        return selectedIDs.contains(job.id) ? selectedIDs : [job.id]
    }

    /// Moves videos within their group. When the videos are a whole group, the group moves among the groups instead.
    func move(_ ids: Set<ConversionJob.ID>, _ direction: QueueMove) {
        var current = groups
        var wholeGroups: Set<String> = []
        for (i, group) in current.enumerated() {
            let movable = Set(group.jobs.filter { ids.contains($0.id) && !$0.status.isActive }.map(\.id))
            guard !movable.isEmpty else { continue }
            if movable.count == group.jobs.count && current.count > 1 && group.id != "all" {
                wholeGroups.insert(group.id)
                continue
            }
            let reordered = Self.reorder(group.jobs, moving: { movable.contains($0.id) }, direction)
            if reordered.map(\.id) != group.jobs.map(\.id) {
                current[i] = group.with(jobs: reordered)
                if group.id.hasPrefix("show:") { manualGroups.insert(group.id) }
            }
        }
        if !wholeGroups.isEmpty {
            current = Self.reorder(current, moving: { wholeGroups.contains($0.id) }, direction)
        }
        apply(current)
    }

    /// Moves a whole group (a show, Films or Home Videos) among the groups.
    func moveGroup(_ id: String, _ direction: QueueMove) {
        apply(Self.reorder(groups, moving: { $0.id == id }, direction))
    }

    /// List view drag: rows dragged inside one group (offsets as SwiftUI's onMove gives them).
    func move(inGroup groupID: String, from source: IndexSet, to destination: Int) {
        var current = groups
        guard let i = current.firstIndex(where: { $0.id == groupID }) else { return }
        var list = current[i].jobs
        let keep = IndexSet(source.filter { !list[$0].status.isActive })
        guard !keep.isEmpty else { return }
        list.move(fromOffsets: keep, toOffset: destination)
        current[i] = current[i].with(jobs: list)
        if groupID.hasPrefix("show:") { manualGroups.insert(groupID) }
        apply(current)
    }

    /// Grid drag: `dragged` (and the rest of the selection) dropped onto `target`. In the same group the videos
    /// go just before the target; dropped on another group, the dragged video's whole group goes before that group.
    func drop(_ draggedID: ConversionJob.ID, onto target: ConversionJob) {
        guard let dragged = jobs.first(where: { $0.id == draggedID }), dragged.id != target.id else { return }
        var current = groups
        guard let gi = current.firstIndex(where: { $0.jobs.contains { $0.id == dragged.id } }),
              let ti = current.firstIndex(where: { $0.jobs.contains { $0.id == target.id } }) else { return }
        if gi == ti {
            let group = current[gi]
            let moving = movingIDs(for: dragged).filter { id in group.jobs.contains { $0.id == id && !$0.status.isActive } }
            guard !moving.isEmpty, !moving.contains(target.id) else { return }
            var list = group.jobs.filter { !moving.contains($0.id) }
            let at = list.firstIndex { $0.id == target.id } ?? list.count
            list.insert(contentsOf: group.jobs.filter { moving.contains($0.id) }, at: at)
            current[gi] = group.with(jobs: list)
            if group.id.hasPrefix("show:") { manualGroups.insert(group.id) }
        } else {
            let g = current.remove(at: gi)
            current.insert(g, at: ti > gi ? ti - 1 : ti)
        }
        apply(current)
    }

    /// Selection from the list view (several rows with ⌘ or ⇧).
    func select(_ ids: Set<ConversionJob.ID>) {
        selectedIDs = ids
        if let s = selection, ids.contains(s) { return }
        selection = orderedJobs.first { ids.contains($0.id) }?.id
    }

    /// Selection from the grid: a click selects one card, ⌘-click adds or removes one, ⇧-click selects a run.
    func click(_ job: ConversionJob, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) || selectMode {
            var ids = selectedIDs
            if ids.contains(job.id) { ids.remove(job.id) } else { ids.insert(job.id) }
            selectedIDs = ids
            selection = ids.contains(job.id) ? job.id : orderedJobs.first { ids.contains($0.id) }?.id
        } else if modifiers.contains(.shift), let anchor = selection,
                  let a = orderedJobs.firstIndex(where: { $0.id == anchor }),
                  let b = orderedJobs.firstIndex(where: { $0.id == job.id }) {
            selectedIDs = Set(orderedJobs[min(a, b)...max(a, b)].map(\.id))
        } else {
            selectedIDs = [job.id]
            selection = job.id
        }
    }

    /// Selects every video, to edit or move them together.
    func selectAll() {
        let all = visibleIDs.isEmpty ? Set(jobs.map(\.id)) : Set(visibleIDs)
        selectedIDs = all
        if selection == nil || !all.contains(selection!) { selection = orderedJobs.first?.id }
        selectedIDs = all
    }

    /// Can `job` take part in a move?
    func canMove(_ job: ConversionJob) -> Bool { !job.status.isActive && jobs.count > 1 }

    // MARK: Helpers

    private func apply(_ newGroups: [QueueGroup]) {
        let ordered = newGroups.flatMap(\.jobs)
        guard ordered.count == jobs.count, ordered.map(\.id) != jobs.map(\.id) else { return }
        jobs = ordered
        scheduleSave()
    }

    /// Top and bottom keep the moving items in their order; up and down step each block of moving items by one.
    static func reorder<T>(_ items: [T], moving: (T) -> Bool, _ direction: QueueMove) -> [T] {
        switch direction {
        case .top: return items.filter(moving) + items.filter { !moving($0) }
        case .bottom: return items.filter { !moving($0) } + items.filter(moving)
        case .up:
            var a = items
            guard a.count > 1 else { return a }
            for i in 1..<a.count where moving(a[i]) && !moving(a[i - 1]) { a.swapAt(i, i - 1) }
            return a
        case .down:
            var a = items
            guard a.count > 1 else { return a }
            for i in stride(from: a.count - 2, through: 0, by: -1) where moving(a[i]) && !moving(a[i + 1]) { a.swapAt(i, i + 1) }
            return a
        }
    }
}

extension QueueGroup {
    func with(jobs: [ConversionJob]) -> QueueGroup {
        QueueGroup(id: id, title: title, subtitle: subtitle, kind: kind, jobs: jobs)
    }
}
