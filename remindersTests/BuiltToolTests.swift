import Foundation
import Security
import Testing

@Suite(.serialized)
struct BuiltToolTests {
	@Test func embedsThePropertyListThatNamesTheReminderAccess() throws {
		let information = try #require(CFBundleCopyInfoDictionaryForURL(BuiltTool.url as CFURL) as? [String: Any])

		#expect(information["CFBundleIdentifier"] as? String == "io.decoding.reminders")
		#expect(information["CFBundleName"] as? String == "reminders")
		#expect((information["NSRemindersFullAccessUsageDescription"] as? String)?.isEmpty == false)
	}

	@Test func isSignedByTheTeamUnderTheToolIdentifier() throws {
		var code: SecStaticCode?
		#expect(SecStaticCodeCreateWithPath(BuiltTool.url as CFURL, [], &code) == errSecSuccess)
		let staticCode = try #require(code)
		#expect(SecStaticCodeCheckValidity(staticCode, [], nil) == errSecSuccess)

		var copied: CFDictionary?
		let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
		#expect(SecCodeCopySigningInformation(staticCode, flags, &copied) == errSecSuccess)
		let signing = try #require(copied as? [String: Any])

		#expect(signing[kSecCodeInfoIdentifier as String] as? String == "io.decoding.reminders")
		#expect(signing[kSecCodeInfoTeamIdentifier as String] as? String == "7PVPPBLE8V")
	}

	@Test func printsHelpAndStopsWithNoArguments() throws {
		let run = try BuiltTool.run([])

		#expect(run.status == 0)
		#expect(run.output.contains("USAGE: reminders"))
		#expect(run.output.contains("lists"))
		#expect(run.errorOutput.isEmpty)
	}

	@Test func refusesAnUnknownOptionWithExitCodeOne() throws {
		let run = try BuiltTool.run(["lists", "--nope"])

		#expect(run.status == 1)
		#expect(run.output.isEmpty)
		#expect(run.errorOutput.contains("--nope"))
	}
}
