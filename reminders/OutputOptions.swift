import ArgumentParser

enum OutputFormat: String, ExpressibleByArgument, CaseIterable {
	case json
}

struct OutputOptions: ParsableArguments {
	@Flag(help: "Print JSON.")
	var json = false

	@Option(help: "Print in this format. 'json' is the same as --json.")
	var format: OutputFormat?

	var wantsJSON: Bool { json || format == .json }
}
