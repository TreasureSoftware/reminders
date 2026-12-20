import Foundation
import Testing

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["REMINDERS_LIVE_ACCESS"] == "1"))
struct LiveListsTests {
	@Test func theBuiltToolReadsTheRealListsTheSameWayTwice() throws {
		let first = try BuiltTool.run(["lists", "--json"], timeLimit: 90)
		try #require(first.status == 0, "\(first.errorOutput)")
		let second = try BuiltTool.run(["lists", "--json"], timeLimit: 90)

		#expect(second.status == 0)
		#expect(first.output == second.output)
		#expect(first.errorOutput.isEmpty)

		let rows = try #require(try JSONSerialization.jsonObject(with: Data(first.output.utf8)) as? [[String: Any]])
		#expect(!rows.isEmpty)
		var seen: Set<String> = []
		for row in rows {
			let id = try #require(row["id"] as? String)
			#expect(UUID(uuidString: id) != nil)
			#expect(seen.insert(id).inserted)
			#expect((row["name"] as? String)?.isEmpty == false)
			#expect(row["url"] as? String == "x-apple-reminderkit://REMCDList/\(id)/contents")
			#expect(try #require(row["incompleteCount"] as? Int) >= 0)
			#expect(row["group"] is NSNull || row["group"] is [String: String])
		}
	}
}
