import Foundation
import ObjectiveC

struct ReminderStoreError: Error, Equatable {
	let detail: String
}

struct PrivateMethod {
	enum Result {
		case object
		case boolean
		case nothing

		var typeCodes: Set<String> {
			switch self {
			case .object: ["@"]
			case .boolean: ["B", "c"]
			case .nothing: ["v"]
			}
		}
	}

	let className: String
	let name: String
	let result: Result

	var description: String { "\(className) \(name)" }

	var isAvailable: Bool {
		guard let type = NSClassFromString(className) else { return false }
		return method(of: type) != nil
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

	func send(to target: NSObject) throws {
		typealias Call = @convention(c) (AnyObject, Selector) -> Void
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		call(target, selector)
	}

	func send(to target: NSObject, passing argument: AnyObject) throws {
		typealias Call = @convention(c) (AnyObject, Selector, AnyObject) -> Void
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		call(target, selector, argument)
	}

	func confirm(on target: NSObject) throws {
		typealias Call = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>) -> ObjCBool
		let call = unsafeBitCast(try implementation(for: target), to: Call.self)
		var error: NSError?
		guard call(target, selector, &error).boolValue else {
			throw UnconfirmedChange(detail: error?.localizedDescription ?? "\(description) gave no reason")
		}
	}

	func newInstance(passing argument: AnyObject) throws -> NSObject {
		typealias Allocate = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
		typealias Initialize = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject) -> UnsafeMutableRawPointer?
		let allocation = NSSelectorFromString("alloc")
		guard let type = NSClassFromString(className), let initializer = method(of: type),
			let allocator = class_getClassMethod(type, allocation),
			let memory = unsafeBitCast(method_getImplementation(allocator), to: Allocate.self)(type, allocation),
			let instance = unsafeBitCast(method_getImplementation(initializer), to: Initialize.self)(memory, selector, argument)
		else {
			throw ReminderStoreError(detail: "this version of macOS does not have \(description)")
		}
		return Unmanaged<NSObject>.fromOpaque(instance).takeRetainedValue()
	}

	private var selector: Selector { NSSelectorFromString(name) }

	private func method(of type: AnyClass) -> Method? {
		guard let method = class_getInstanceMethod(type, selector) else { return nil }
		let returnType = method_copyReturnType(method)
		defer { free(returnType) }
		return result.typeCodes.contains(String(String(cString: returnType).prefix(1))) ? method : nil
	}

	private func implementation(for target: NSObject) throws -> IMP {
		guard target.responds(to: selector), let method = method(of: type(of: target)) else {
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
