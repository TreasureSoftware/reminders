import Foundation
import os

enum OwnershipRefusal: Error, Equatable {
	case stopped
	case notRevalidated
	case reminderSet
	case reminderContent
	case unstableRead
	case existingObject
	case foreignContent
	case copyDiffers
	case unreportedCopy
	case unprovenTemplate
	case smartListChanged
	case ambiguousFixture
	case brokenRelationship
	case sourceDiffers
}

enum TemplateSource {
	static func shape(
		of read: ShownList,
		listID: String,
		owned: [String: ShownReminder],
		sections: [String: String]
	) throws -> TemplateShape {
		let ids = read.reminders.compactMap(\.id)
		let expected = owned.filter { $0.value.list.id == listID }
		let names = Dictionary(read.sections.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
		guard ids.count == read.reminders.count, Set(ids).count == ids.count, ids.count == expected.count,
			read.reminders.allSatisfy({ expected[$0.id ?? ""] == $0 }),
			read.sections.count == sections.count, names == sections
		else { throw OwnershipRefusal.sourceDiffers }
		return try TemplateShape(read)
	}
}

extension ShownList {
	var listsEachSubtaskOnce: Bool {
		reminders.allSatisfy { parent in
			parent.subtaskIDs.sorted() == reminders.filter { $0.parentID == parent.id }.compactMap(\.id).sorted()
		}
	}
}

final class WriteGate: Sendable {
	static let live = WriteGate()

	private let stopped = OSAllocatedUnfairLock(initialState: false)

	var isStopped: Bool { stopped.withLock { $0 } }

	func stop() {
		stopped.withLock { $0 = true }
	}

	func authorize(_ arguments: [String], revalidate: (() throws -> Void)?) throws {
		guard Self.isMutation(arguments) else { return }
		guard !isStopped else { throw OwnershipRefusal.stopped }
		guard let revalidate else {
			stop()
			throw OwnershipRefusal.notRevalidated
		}
		do {
			try revalidate()
		} catch {
			stop()
			throw error
		}
		guard !isStopped else { throw OwnershipRefusal.stopped }
	}

	static func isMutation(_ arguments: [String]) -> Bool {
		guard let command = arguments.first, !arguments.contains("--dry-run"), !arguments.contains("--help") else {
			return false
		}
		switch command {
		case "show", "selection", "help":
			return false
		case "lists", "groups", "sections", "tags", "smart-lists", "templates", "attachments":
			return arguments.dropFirst().first.map { !$0.hasPrefix("-") } ?? false
		default:
			return !command.hasPrefix("-")
		}
	}

	func abandon(_ ledger: Ledger) throws {
		stop()
		try ledger.halt()
	}

	func requireOpen() throws {
		guard !isStopped else { throw OwnershipRefusal.stopped }
	}

	func finish(done: Bool, _ ledger: Ledger) throws {
		if !done {
			try abandon(ledger)
		}
	}
}

enum OwnedReminders {
	static func require(
		_ after: [String: ShownReminder],
		follows before: [String: ShownReminder],
		changing: Set<String> = [],
		adding: Set<String> = [],
		removing: Set<String> = []
	) throws {
		let expected = Set(before.keys).union(adding).subtracting(removing)
		guard adding.isDisjoint(with: before.keys), Set(after.keys) == expected else { throw OwnershipRefusal.reminderSet }
		guard after.allSatisfy({ id, member in changing.contains(id) || adding.contains(id) || before[id] == member }) else {
			throw OwnershipRefusal.reminderContent
		}
	}

	static func family(of ids: Set<String>, in members: [String: ShownReminder]) -> Set<String> {
		let children = members.values.filter { $0.parentID.map(ids.contains) ?? false }.compactMap(\.id)
		let grown = ids.union(children)
		return grown == ids ? ids : family(of: grown, in: members)
	}

	static func completedCopies(
		in after: [String: ShownReminder],
		since before: [String: ShownReminder],
		of targets: Set<String>,
		reported: Set<String>
	) throws -> Set<String> {
		let new = Set(after.keys).subtracting(before.keys)
		guard new.isSubset(of: reported) else { throw OwnershipRefusal.unreportedCopy }
		var originals = targets.compactMap { before[$0] }.filter { $0.repeatRule != nil && !$0.completed }
		for id in new {
			guard let copy = after[id], let index = originals.firstIndex(where: { copy.isCompletedCopy(of: $0) }) else {
				throw OwnershipRefusal.copyDiffers
			}
			originals.remove(at: index)
		}
		return new
	}
}

private extension ShownReminder {
	func isCompletedCopy(of original: ShownReminder) -> Bool {
		completed && repeatRule == nil && list == original.list && parentID == original.parentID
			&& section == original.section && title == original.title && due == original.due && notes == original.notes
			&& priority == original.priority && flagged == original.flagged && link == original.link
			&& location == original.location && tags == original.tags && fields.attachments == original.fields.attachments
	}
}

enum CopyProof {
	static func require(
		_ made: ShownList,
		again: ShownList,
		listID: String,
		matches shape: TemplateShape,
		existing: Set<String>
	) throws {
		guard made == again else { throw OwnershipRefusal.unstableRead }
		let members = Set(made.reminders.compactMap(\.id))
		let sections = Set(made.sections.map(\.id))
		guard members.count == made.reminders.count, sections.count == made.sections.count,
			members.isDisjoint(with: sections)
		else { throw OwnershipRefusal.foreignContent }
		guard members.union(sections).isDisjoint(with: existing) else { throw OwnershipRefusal.existingObject }
		let isClosed = made.reminders.allSatisfy { member in
			member.list.id == listID && !member.completed && (member.parentID.map(members.contains) ?? true)
				&& (member.section.map { sections.contains($0.id) } ?? true)
		}
		guard isClosed, made.listsEachSubtaskOnce else { throw OwnershipRefusal.foreignContent }
		guard try TemplateShape(made) == shape else { throw OwnershipRefusal.copyDiffers }
	}
}

enum TagOperation {
	case rename(old: String, new: String)
	case delete(String)

	init?(_ arguments: [String]) {
		guard arguments.first == "tags" else { return nil }
		let names = arguments.dropFirst(2).filter { !$0.hasPrefix("-") }.compactMap(Tag.name).map(Tag.canonical)
		switch (arguments.dropFirst().first, names.count) {
		case ("rename", 2): self = .rename(old: names[0], new: names[1])
		case ("delete", 1): self = .delete(names[0])
		default: return nil
		}
	}

	func allows(_ tags: [String], after known: [String]) -> Bool {
		if tags.sorted() == known.sorted() {
			return true
		}
		switch self {
		case let .rename(old, new):
			guard known.contains(where: { Tag.canonical($0) == old }) else { return false }
			let followed = known.map { Tag.canonical($0) == old ? new : $0 }
			let isMerge = old != new && known.contains { Tag.canonical($0) == new }
			let candidates = isMerge ? [followed, known.filter { Tag.canonical($0) != old }] : [followed]
			let spelled = { (names: [String]) in names.map { Tag.canonical($0) == new ? new : $0 }.sorted() }
			return candidates.contains { spelled($0) == spelled(tags) }
		case let .delete(name):
			return tags.sorted() == known.filter { Tag.canonical($0) != name }.sorted()
		}
	}
}

enum OwnedSmartLists {
	static func update(
		_ expected: inout [String: ShownSmartList],
		after arguments: [String],
		gate: WriteGate,
		read: () throws -> [ShownSmartList]
	) throws {
		do {
			expected = try accept(try read(), follows: expected, after: TagOperation(arguments))
		} catch {
			gate.stop()
			throw error
		}
	}

	static func accept(
		_ now: [ShownSmartList],
		follows expected: [String: ShownSmartList],
		after operation: TagOperation? = nil
	) throws -> [String: ShownSmartList] {
		guard now.count == expected.count, Set(now.map(\.id)) == Set(expected.keys) else {
			throw OwnershipRefusal.smartListChanged
		}
		let isAccepted = now.allSatisfy { row in
			guard let known = expected[row.id], let filter = row.filter, let before = known.filter else { return false }
			guard row.name == known.name, row.url == known.url, filter.due == before.due, filter.flagged == before.flagged,
				filter.listIDs == before.listIDs
			else { return false }
			return filter.tags == before.tags || operation?.allows(filter.tags, after: before.tags) == true
		}
		guard isAccepted else { throw OwnershipRefusal.smartListChanged }
		return Dictionary(uniqueKeysWithValues: now.map { ($0.id, $0) })
	}
}

struct OwnedTemplate {
	let name: String
	let source: TemplateShape
	var isProven = false

	func requireProven() throws {
		guard isProven else { throw OwnershipRefusal.unprovenTemplate }
	}
}
