enum TagWriteRefusal: Error, Equatable {
	case notATestTag
	case outsideReference
	case ownedSmartListChanged
	case smartListsNotRead
	case unreadableFilter
}

enum TagWriteGuard {
	static func guarded<Result>(
		_ arguments: [String],
		owned: [String: ShownSmartList],
		smartLists read: () throws -> [ShownSmartList],
		write: () throws -> Result
	) throws -> Result {
		if arguments.first == "tags", let verb = arguments.firstIndex(where: { $0 == "rename" || $0 == "delete" }) {
			let named = arguments[(verb + 1)...].filter { !$0.hasPrefix("-") }
			let names = named.compactMap(Tag.name).filter(TestTag.isTestName)
			let needed = arguments[verb] == "rename" ? 2 : 1
			guard named.count == needed, names.count == needed else { throw TagWriteRefusal.notATestTag }
			try requireOwnedReferences(to: names, owned: owned, smartLists: read)
		}
		return try write()
	}

	static func cleanupWrites(of members: [(id: String, tags: [String])]) -> [(id: String, arguments: [String])] {
		members.compactMap { member in
			let names = member.tags.filter(TestTag.isTestName)
			guard !names.isEmpty else { return nil }
			return (member.id, ["edit", member.id] + names.flatMap { ["--remove-tag", $0] })
		}
	}

	private static func requireOwnedReferences(
		to names: [String],
		owned: [String: ShownSmartList],
		smartLists read: () throws -> [ShownSmartList]
	) throws {
		guard let rows = try? read() else { throw TagWriteRefusal.smartListsNotRead }
		guard rows.allSatisfy({ $0.filter != nil }) else { throw TagWriteRefusal.unreadableFilter }
		guard owned.allSatisfy({ id, expected in rows.filter { $0.id == id } == [expected] }),
			rows.allSatisfy({ owned[$0.id] != nil || !TestList.isTestName($0.name) })
		else { throw TagWriteRefusal.ownedSmartListChanged }
		let affected = Set(names.map(Tag.canonical))
		let isReferencedOutside = rows.contains { row in
			owned[row.id] == nil && row.filter?.tags.contains { affected.contains(Tag.canonical($0)) } == true
		}
		guard !isReferencedOutside else { throw TagWriteRefusal.outsideReference }
	}
}
