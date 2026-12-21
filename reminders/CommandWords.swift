struct CommandWords {
	private static let optionsWithValue: Set = [
		"--add-tag", "--attach", "--due", "--format", "--from", "--group", "--list", "--location", "--name", "--notes",
		"--parent", "--priority", "--remove-tag", "--repeat", "--repeat-every", "--search", "--section", "--tag",
		"--template", "--title", "--to", "--url",
	]

	static let current = CommandWords(Array(CommandLine.arguments.dropFirst()))

	private(set) var words: [String] = []
	private(set) var leadingOptions: [String] = []
	private(set) var trailingOptions: [String] = []
	private(set) var wantsJSON = false
	private(set) var hasWrongFormat = false
	private(set) var valuesTakenFromNextWord: [(option: String, value: String)] = []

	init(_ arguments: [String]) {
		var remaining = arguments[...]
		while let argument = remaining.popFirst() {
			if argument == "--" {
				words += remaining
				return
			}
			guard argument.hasPrefix("-"), argument.count > 1 else {
				words.append(argument)
				continue
			}
			let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
			let name = parts[0]
			var value = parts.count > 1 ? parts[1] : nil
			let takesDash = ["--location", "--notes", "--search", "--title"].contains(name)
			if value == nil, Self.optionsWithValue.contains(name), takesDash || remaining.first?.hasPrefix("-") == false {
				value = remaining.popFirst()
				if takesDash, let value {
					valuesTakenFromNextWord.append((name, value))
				}
			}
			if words.isEmpty {
				leadingOptions.append(name)
			} else {
				trailingOptions.append(name)
			}
			if name == "--format" {
				hasWrongFormat = hasWrongFormat || value != "json"
			}
			wantsJSON = wantsJSON || name == "--json" || (name == "--format" && value == "json")
		}
	}
}
