import ArgumentParser

enum OutputFormat: String, ExpressibleByArgument, CaseIterable {
	case json
}

struct OutputOptions: ParsableArguments {
	@Flag(help: "Print JSON.")
	var json = false

	@Option(help: "Print in this format. 'json' is the same as --json.")
	var format: OutputFormat?

	func reporting(_ body: () throws -> Void) throws {
		do {
			try body()
		} catch {
			let failure = CommandFailure(error)
			failure.report(asJSON: wantsJSON)
			throw ExitCode(failure.exitCode)
		}
	}

	func printUnlessEmpty(json: @autoclosure () throws -> String, text: @autoclosure () throws -> String) throws {
		let shown = wantsJSON ? try json() : try text()
		if !shown.isEmpty {
			print(shown)
		}
	}

	var wantsJSON: Bool { json || format == .json || CommandWords.current.wantsJSON }
}
