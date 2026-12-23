//
//  Wire.swift
//  Loot Wars
//
//  The match's own types packed small enough to send twenty times a second
//  (party mode, Dec 2026).
//
//  A Codable coder that writes values one after another with no names: both
//  phones run the same version of the game (others never find each other),
//  so both know what comes next. Whole numbers take as few bytes as they need,
//  and every Double goes as a Float - a hundred-thousandth of a tile is plenty.
//  Names are only written for an enum's case, and each only once a message.
//
//  Two things do not go through it: an array of optionals (Inventory, the one
//  that has one, says how it is packed itself) and a dictionary keyed by plain
//  Int or String, which Swift writes as if it were a struct - send an array.
//

import Foundation

nonisolated enum Wire {

    enum Failure: Error { case tooShort, badValue }

    static func pack<T: Encodable>(_ value: T) -> [UInt8] {
        let sink = WireSink()
        do { try value.encode(to: sink) } catch { return [] }
        return sink.bytes
    }

    static func unpack<T: Decodable>(_ type: T.Type, from bytes: [UInt8]) throws -> T {
        try T(from: WireSource(bytes))
    }
}

// MARK: - Writing

private nonisolated final class WireSink: Encoder {
    var bytes: [UInt8] = []
    private var names: [String: Int] = [:]

    var codingPath: [CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Label: CodingKey>(keyedBy type: Label.Type) -> KeyedEncodingContainer<Label> {
        KeyedEncodingContainer(WireKeyedSink<Label>(sink: self))
    }
    func unkeyedContainer() -> UnkeyedEncodingContainer { WireListSink(sink: self) }
    func singleValueContainer() -> SingleValueEncodingContainer { WireOneSink(sink: self) }

    func number(_ value: UInt64) {
        var left = value
        while left >= 0x80 {
            bytes.append(UInt8(left & 0x7F) | 0x80)
            left >>= 7
        }
        bytes.append(UInt8(left))
    }

    /// Small either side of nought.
    func signed(_ value: Int64) { number(UInt64(bitPattern: (value << 1) ^ (value >> 63))) }

    func float(_ value: Float) {
        let bits = value.bitPattern
        for shift in [0, 8, 16, 24] as [UInt32] { bytes.append(UInt8((bits >> shift) & 0xFF)) }
    }

    func text(_ value: String) {
        let letters = Array(value.utf8)
        number(UInt64(letters.count))
        bytes.append(contentsOf: letters)
    }

    /// An enum's case: a number, with the name itself the first time.
    func name(_ value: String) {
        if let known = names[value] { return number(UInt64(known)) }
        number(UInt64(names.count))
        names[value] = names.count
        text(value)
    }

    func write<T: Encodable>(_ value: T) throws {
        switch value {
        case let value as Bool: bytes.append(value ? 1 : 0)
        case let value as Int: signed(Int64(value))
        case let value as Double: float(Float(value))
        case let value as Float: float(value)
        case let value as String: text(value)
        case let value as UInt64: number(value)
        case let value as UInt8: bytes.append(value)
        case let value as Int8: bytes.append(UInt8(bitPattern: value))
        // Not used by anything yet. Without this they would go round for ever.
        case is Int16, is Int32, is Int64, is UInt, is UInt16, is UInt32: throw Wire.Failure.badValue
        default: try value.encode(to: self)
        }
    }

    func write<T: Encodable>(ifPresent value: T?) throws {
        bytes.append(value == nil ? 0 : 1)
        if let value { try write(value) }
    }
}

private nonisolated struct WireKeyedSink<Label: CodingKey>: KeyedEncodingContainerProtocol {
    let sink: WireSink
    var codingPath: [CodingKey] { [] }

    mutating func encodeNil(forKey key: Label) throws { throw Wire.Failure.badValue }
    mutating func encode<T: Encodable>(_ value: T, forKey key: Label) throws { try sink.write(value) }

    mutating func encodeIfPresent<T: Encodable>(_ value: T?, forKey key: Label) throws { try sink.write(ifPresent: value) }
    mutating func encodeIfPresent(_ value: Bool?, forKey key: Label) throws { try sink.write(ifPresent: value) }
    mutating func encodeIfPresent(_ value: Int?, forKey key: Label) throws { try sink.write(ifPresent: value) }
    mutating func encodeIfPresent(_ value: Double?, forKey key: Label) throws { try sink.write(ifPresent: value) }
    mutating func encodeIfPresent(_ value: String?, forKey key: Label) throws { try sink.write(ifPresent: value) }

    /// Only an enum's case asks for one of these.
    mutating func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type, forKey key: Label) -> KeyedEncodingContainer<Nested> {
        sink.name(key.stringValue)
        return KeyedEncodingContainer(WireKeyedSink<Nested>(sink: sink))
    }
    mutating func nestedUnkeyedContainer(forKey key: Label) -> UnkeyedEncodingContainer { WireListSink(sink: sink) }
    mutating func superEncoder() -> Encoder { sink }
    mutating func superEncoder(forKey key: Label) -> Encoder { sink }
}

/// How many, then each: the count is filled in as they come.
private nonisolated struct WireListSink: UnkeyedEncodingContainer {
    let sink: WireSink
    private let start: Int
    private(set) var count = 0
    var codingPath: [CodingKey] { [] }

    init(sink: WireSink) {
        self.sink = sink
        start = sink.bytes.count
        sink.bytes.append(0)
        sink.bytes.append(0)
    }

    private mutating func counted() {
        count += 1
        sink.bytes[start] = UInt8(count & 0xFF)
        sink.bytes[start + 1] = UInt8((count >> 8) & 0xFF)
    }

    mutating func encodeNil() throws { throw Wire.Failure.badValue }
    mutating func encode<T: Encodable>(_ value: T) throws {
        counted()
        try sink.write(value)
    }
    mutating func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type) -> KeyedEncodingContainer<Nested> {
        counted()
        return KeyedEncodingContainer(WireKeyedSink<Nested>(sink: sink))
    }
    mutating func nestedUnkeyedContainer() -> UnkeyedEncodingContainer {
        counted()
        return WireListSink(sink: sink)
    }
    mutating func superEncoder() -> Encoder { sink }
}

private nonisolated struct WireOneSink: SingleValueEncodingContainer {
    let sink: WireSink
    var codingPath: [CodingKey] { [] }
    mutating func encodeNil() throws { throw Wire.Failure.badValue }
    mutating func encode<T: Encodable>(_ value: T) throws { try sink.write(value) }
}

// MARK: - Reading

private nonisolated final class WireSource: Decoder {
    private let bytes: [UInt8]
    private var at = 0
    private var names: [String] = []

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    var codingPath: [CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Label: CodingKey>(keyedBy type: Label.Type) throws -> KeyedDecodingContainer<Label> {
        KeyedDecodingContainer(WireKeyedSource<Label>(source: self))
    }
    func unkeyedContainer() throws -> UnkeyedDecodingContainer {
        let low = Int(try byte()), high = Int(try byte())
        return WireListSource(source: self, total: low | (high << 8))
    }
    func singleValueContainer() throws -> SingleValueDecodingContainer { WireOneSource(source: self) }

    func byte() throws -> UInt8 {
        guard at < bytes.count else { throw Wire.Failure.tooShort }
        defer { at += 1 }
        return bytes[at]
    }

    func number() throws -> UInt64 {
        var value: UInt64 = 0, shift: UInt64 = 0
        while true {
            let next = try byte()
            guard shift < 64 else { throw Wire.Failure.badValue }
            value |= UInt64(next & 0x7F) << shift
            if next < 0x80 { return value }
            shift += 7
        }
    }

    func signed() throws -> Int64 {
        let value = try number()
        return Int64(bitPattern: value >> 1) ^ -Int64(bitPattern: value & 1)
    }

    func float() throws -> Float {
        var bits: UInt32 = 0
        for shift in [0, 8, 16, 24] as [UInt32] { bits |= UInt32(try byte()) << shift }
        return Float(bitPattern: bits)
    }

    func text() throws -> String {
        let length = Int(clamping: try number())
        guard length <= bytes.count - at else { throw Wire.Failure.tooShort }
        defer { at += length }
        return String(decoding: bytes[at..<(at + length)], as: UTF8.self)
    }

    /// The case coming next. Looked at without moving on, because an enum asks
    /// which one it is and then opens it.
    func peekName() -> String? {
        let start = at, known = names.count
        defer { at = start; names.removeLast(names.count - known) }
        return try? name()
    }

    func name() throws -> String {
        let index = Int(clamping: try number())
        if index < names.count { return names[index] }
        guard index == names.count else { throw Wire.Failure.badValue }
        let value = try text()
        names.append(value)
        return value
    }

    func read<T: Decodable>(_ type: T.Type) throws -> T {
        let value: Any
        if type == Bool.self { value = try byte() != 0
        } else if type == Int.self { value = Int(try signed())
        } else if type == Double.self { value = Double(try float())
        } else if type == Float.self { value = try float()
        } else if type == String.self { value = try text()
        } else if type == UInt64.self { value = try number()
        } else if type == UInt8.self { value = try byte()
        } else if type == Int8.self { value = Int8(bitPattern: try byte())
        } else { return try T(from: self) }
        guard let found = value as? T else { throw Wire.Failure.badValue }
        return found
    }

    func readIfPresent<T: Decodable>(_ type: T.Type) throws -> T? {
        try byte() == 0 ? nil : try read(type)
    }
}

private nonisolated struct WireKeyedSource<Label: CodingKey>: KeyedDecodingContainerProtocol {
    let source: WireSource
    var codingPath: [CodingKey] { [] }

    /// Only an enum asks: the case it is.
    var allKeys: [Label] { source.peekName().flatMap { Label(stringValue: $0) }.map { [$0] } ?? [] }
    func contains(_ key: Label) -> Bool { true }
    func decodeNil(forKey key: Label) throws -> Bool { false }
    func decode<T: Decodable>(_ type: T.Type, forKey key: Label) throws -> T { try source.read(type) }

    func decodeIfPresent<T: Decodable>(_ type: T.Type, forKey key: Label) throws -> T? { try source.readIfPresent(type) }
    func decodeIfPresent(_ type: Bool.Type, forKey key: Label) throws -> Bool? { try source.readIfPresent(type) }
    func decodeIfPresent(_ type: Int.Type, forKey key: Label) throws -> Int? { try source.readIfPresent(type) }
    func decodeIfPresent(_ type: Double.Type, forKey key: Label) throws -> Double? { try source.readIfPresent(type) }
    func decodeIfPresent(_ type: String.Type, forKey key: Label) throws -> String? { try source.readIfPresent(type) }

    func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type, forKey key: Label) throws -> KeyedDecodingContainer<Nested> {
        guard try source.name() == key.stringValue else { throw Wire.Failure.badValue }
        return KeyedDecodingContainer(WireKeyedSource<Nested>(source: source))
    }
    func nestedUnkeyedContainer(forKey key: Label) throws -> UnkeyedDecodingContainer { try source.unkeyedContainer() }
    func superDecoder() throws -> Decoder { source }
    func superDecoder(forKey key: Label) throws -> Decoder { source }
}

private nonisolated struct WireListSource: UnkeyedDecodingContainer {
    let source: WireSource
    let total: Int
    private(set) var currentIndex = 0
    var codingPath: [CodingKey] { [] }
    var count: Int? { total }
    var isAtEnd: Bool { currentIndex >= total }

    init(source: WireSource, total: Int) {
        self.source = source
        self.total = total
    }

    mutating func decodeNil() throws -> Bool { false }
    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T {
        currentIndex += 1
        return try source.read(type)
    }
    mutating func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type) throws -> KeyedDecodingContainer<Nested> {
        currentIndex += 1
        return KeyedDecodingContainer(WireKeyedSource<Nested>(source: source))
    }
    mutating func nestedUnkeyedContainer() throws -> UnkeyedDecodingContainer {
        currentIndex += 1
        return try source.unkeyedContainer()
    }
    mutating func superDecoder() throws -> Decoder { source }
}

private nonisolated struct WireOneSource: SingleValueDecodingContainer {
    let source: WireSource
    var codingPath: [CodingKey] { [] }
    func decodeNil() -> Bool { false }
    func decode<T: Decodable>(_ type: T.Type) throws -> T { try source.read(type) }
}
