import Foundation
import ObjectiveC

struct ReminderStoreError: Error, Equatable {
	let detail: String
}

struct PrivateMethod {
	enum Result {
		case object
		case boolean
		case integer
		case double
		case nothing

		var typeCodes: Set<String> {
			switch self {
			case .object: ["@"]
			case .boolean: ["B", "c"]
			case .integer: ["q", "Q"]
			case .double: ["d"]
			case .nothing: ["v"]
			}
		}
	}

	let className: String
	let name: String
	let result: Result
	var isOfClass = false

	var description: String { "\(className) \(name)" }

	var isAvailable: Bool {
		guard let type = NSClassFromString(className), let owner = isOfClass ? object_getClass(type) : type else { return false }
		return method(of: owner) != nil
	}

	func objectOfClass() throws -> NSObject {
		guard let target = NSClassFromString(className) as AnyObject as? NSObject else {
			throw ReminderStoreError(detail: "this version of macOS does not have \(description)")
		}
		return try fetched(object(from: target), error: nil)
	}

	func object(from target: NSObject) throws -> NSObject? {
		typealias Call = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return call(target, selector)?.takeUnretainedValue() as? NSObject
	}

	func boolean(from target: NSObject) throws -> Bool {
		typealias Call = @convention(c) (AnyObject, Selector) -> ObjCBool
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return call(target, selector).boolValue
	}

	func fetch(from target: NSObject) throws -> NSObject {
		typealias Call = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		var error: NSError?
		let value = call(target, selector, &error)?.takeUnretainedValue()
		return try fetched(value, error: error)
	}

	func fetch(from target: NSObject, passing argument: AnyObject) throws -> NSObject {
		typealias Call = @convention(c) (AnyObject, Selector, AnyObject, AutoreleasingUnsafeMutablePointer<NSError?>) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		var error: NSError?
		let value = call(target, selector, argument, &error)?.takeUnretainedValue()
		return try fetched(value, error: error)
	}

	func fetch(from target: NSObject, passing first: AnyObject, _ second: AnyObject, _ third: AnyObject) throws -> NSObject {
		typealias Call = @convention(c) (
			AnyObject, Selector, AnyObject, AnyObject, AnyObject, AutoreleasingUnsafeMutablePointer<NSError?>
		) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		var error: NSError?
		let value = call(target, selector, first, second, third, &error)?.takeUnretainedValue()
		return try fetched(value, error: error)
	}

	func object(from target: NSObject, integer: Int, passing argument: AnyObject) throws -> NSObject {
		typealias Call = @convention(c) (AnyObject, Selector, Int, AnyObject) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return try fetched(call(target, selector, integer, argument)?.takeUnretainedValue(), error: nil)
	}

	func object(from target: NSObject, passing argument: AnyObject) throws -> NSObject {
		typealias Call = @convention(c) (AnyObject, Selector, AnyObject) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return try fetched(call(target, selector, argument)?.takeUnretainedValue(), error: nil)
	}

	func object(from target: NSObject, passing first: AnyObject, _ second: AnyObject) throws -> NSObject {
		typealias Call = @convention(c) (AnyObject, Selector, AnyObject, AnyObject) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return try fetched(call(target, selector, first, second)?.takeUnretainedValue(), error: nil)
	}

	func object(from target: NSObject, passing first: AnyObject, _ second: AnyObject, _ third: AnyObject) throws -> NSObject {
		typealias Call = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, AnyObject) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return try fetched(call(target, selector, first, second, third)?.takeUnretainedValue(), error: nil)
	}

	func send(to target: NSObject) throws {
		typealias Call = @convention(c) (AnyObject, Selector) -> Void
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		call(target, selector)
	}

	func send(to target: NSObject, passing argument: AnyObject?) throws {
		typealias Call = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		call(target, selector, argument)
	}

	func send(to target: NSObject, integer: Int) throws {
		typealias Call = @convention(c) (AnyObject, Selector, Int) -> Void
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		call(target, selector, integer)
	}

	func send(to target: NSObject, number: Double) throws {
		typealias Call = @convention(c) (AnyObject, Selector, Double) -> Void
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		call(target, selector, number)
	}

	func send(to target: NSObject, flag: Bool) throws {
		typealias Call = @convention(c) (AnyObject, Selector, ObjCBool) -> Void
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		call(target, selector, ObjCBool(flag))
	}

	func integer(from target: NSObject) throws -> Int {
		typealias Call = @convention(c) (AnyObject, Selector) -> Int
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return call(target, selector)
	}

	func double(from target: NSObject) throws -> Double {
		typealias Call = @convention(c) (AnyObject, Selector) -> Double
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return call(target, selector)
	}

	func object(from target: NSObject, integers first: Int, _ second: Int, passing argument: AnyObject?) throws -> NSObject {
		typealias Call = @convention(c) (AnyObject, Selector, Int, Int, AnyObject?) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return try fetched(call(target, selector, first, second, argument)?.takeUnretainedValue(), error: nil)
	}

	func object(
		from target: NSObject,
		passing first: AnyObject,
		_ second: AnyObject,
		width: Int,
		height: Int
	) throws -> NSObject {
		typealias Call = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, Int, Int) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		return try fetched(call(target, selector, first, second, width, height)?.takeUnretainedValue(), error: nil)
	}

	func newInstance(passing argument: AnyObject, integer: Int) throws -> NSObject {
		typealias Initialize = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject, Int) -> UnsafeMutableRawPointer?
		return try instance { initializer, memory in
			unsafeBitCast(initializer, to: Initialize.self)(memory, selector, argument, integer)
		}
	}

	func newInstance(passing argument: AnyObject, flag: Bool) throws -> NSObject {
		typealias Initialize = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject, ObjCBool) -> UnsafeMutableRawPointer?
		return try instance { initializer, memory in
			unsafeBitCast(initializer, to: Initialize.self)(memory, selector, argument, ObjCBool(flag))
		}
	}

	func confirm(on target: NSObject) throws {
		typealias Call = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>) -> ObjCBool
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		var error: NSError?
		guard call(target, selector, &error).boolValue else {
			throw UnconfirmedChange(detail: error?.localizedDescription ?? "\(description) gave no reason")
		}
	}

	func newInstance(passing argument: AnyObject?) throws -> NSObject {
		typealias Initialize = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject?) -> UnsafeMutableRawPointer?
		return try instance { initializer, memory in
			unsafeBitCast(initializer, to: Initialize.self)(memory, selector, argument)
		}
	}

	private func instance(initialize: (IMP, UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?) throws -> NSObject {
		typealias Allocate = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
		let allocation = NSSelectorFromString("alloc")
		guard let type = NSClassFromString(className), let initializer = method(of: type),
			let allocator = class_getClassMethod(type, allocation),
			let memory = unsafeBitCast(method_getImplementation(allocator), to: Allocate.self)(type, allocation),
			let instance = initialize(method_getImplementation(initializer), memory)
		else {
			throw ReminderStoreError(detail: "this version of macOS does not have \(description)")
		}
		return Unmanaged<NSObject>.fromOpaque(instance).takeRetainedValue()
	}

	func optionalFetch(from target: NSObject, passing argument: AnyObject, absentCode: Int) throws -> NSObject? {
		typealias Call = @convention(c) (AnyObject, Selector, AnyObject, AutoreleasingUnsafeMutablePointer<NSError?>) -> Unmanaged<AnyObject>?
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		var error: NSError?
		guard let value = call(target, selector, argument, &error)?.takeUnretainedValue() else {
			if let error, error.domain != "com.apple.reminderkit" || error.code != absentCode {
				throw ReminderStoreError(detail: error.localizedDescription)
			}
			return nil
		}
		return try fetched(value, error: nil)
	}

	func send(forwardedBy target: NSObject, passing argument: AnyObject) throws {
		try send(to: receiver(behind: target), passing: argument)
	}

	func send(forwardedBy target: NSObject, integer: Int) throws {
		try send(to: receiver(behind: target), integer: integer)
	}

	private func receiver(behind target: NSObject) throws -> NSObject {
		guard let receiver = target.forwardingTarget(for: selector) as? NSObject else {
			throw ReminderStoreError(detail: "this version of macOS does not have \(description)")
		}
		return receiver
	}

	func send(to target: NSObject, placing node: NSObject, atEnd: Bool, under parent: NSObject?) throws {
		typealias Call = @convention(c) (AnyObject, Selector, AnyObject, AnyObject?, ObjCBool, AnyObject?) -> Void
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		call(target, selector, node, nil, ObjCBool(atEnd), parent)
	}

	func newInstance(member: AnyObject, group: AnyObject?, modified: AnyObject) throws -> NSObject {
		typealias Initialize = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject, AnyObject?, ObjCBool, AnyObject)
			-> UnsafeMutableRawPointer?
		return try instance { initializer, memory in
			unsafeBitCast(initializer, to: Initialize.self)(memory, selector, member, group, false, modified)
		}
	}

	private var selector: Selector { NSSelectorFromString(name) }

	private func method(of type: AnyClass) -> Method? {
		guard let method = class_getInstanceMethod(type, selector) else { return nil }
		let returnType = method_copyReturnType(method)
		defer { free(returnType) }
		return result.typeCodes.contains(String(String(cString: returnType).prefix(1))) ? method : nil
	}

	private func implementation(for target: NSObject) throws -> IMP {
		guard target.responds(to: selector), let type = object_getClass(target), let method = method(of: type) else {
			throw ReminderStoreError(detail: "this version of macOS does not have \(description)")
		}
		return method_getImplementation(method)
	}

	private func fetched(_ value: AnyObject?, error: NSError?) throws -> NSObject {
		guard let object = value as? NSObject else {
			throw ReminderStoreError(detail: error?.localizedDescription ?? "\(description) gave no result")
		}
		return object
	}
}
