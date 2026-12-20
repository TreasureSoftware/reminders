import Foundation
import Testing

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["REMINDERS_LIVE_ACCESS"] == "1"), .redactedFailures)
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

	@Test func bothJSONFlagsGiveTheSameBytesAndNeitherFormWaitsForInput() throws {
		func run(_ arguments: [String]) throws -> ToolRun {
			let input = Pipe()
			defer { try? input.fileHandleForWriting.close() }
			return try BuiltTool.run(arguments, input: input, timeLimit: 90)
		}

		let flag = try run(["lists", "--json"])
		try #require(flag.status == 0, "\(flag.errorOutput)")
		let format = try run(["lists", "--format", "json"])
		let text = try run(["lists"])
		let again = try run(["lists"])

		#expect(format.status == 0)
		#expect(format.output == flag.output)
		#expect(format.errorOutput.isEmpty)
		#expect(text.status == 0)
		#expect(text.output == again.output)
		#expect(!(text.output + flag.output).contains("\u{1B}"))
	}
}
