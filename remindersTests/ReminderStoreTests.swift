import Foundation
import Testing

private final class Stored: NSObject {
	@objc dynamic var name: NSString = ""
}

private final class Watcher: NSObject {
	private(set) var changes = 0

	override func observeValue(
		forKeyPath keyPath: String?,
		of object: Any?,
		change: [NSKeyValueChangeKey: Any]?,
		context: UnsafeMutableRawPointer?
	) {
		changes += 1
	}
}

struct ReminderStoreTests {
	@Test func thisMacHasEveryPrivateCallTheStoreUses() {
		#expect(ReminderStore.unavailableCalls().isEmpty)
	}

	@Test func aPrivateSetterTellsTheObserversOfTheObject() throws {
		let stored = Stored()
		let watcher = Watcher()
		stored.addObserver(watcher, forKeyPath: "name", options: [], context: nil)
		defer { stored.removeObserver(watcher, forKeyPath: "name") }
		let setName = PrivateMethod(className: NSStringFromClass(Stored.self), name: "setName:", result: .nothing)

		try setName.send(to: stored, passing: "new" as NSString)

		#expect(stored.name == "new")
		#expect(watcher.changes == 1)
	}
}
