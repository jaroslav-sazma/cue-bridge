import Foundation
import Testing

@Suite("JSON nesting limit")
struct JsonNestingTests {
    @Test("a body nested 64 levels deep, the root counted, is read; 65 is malformed")
    func tcpLimit() throws {
        #expect(try Self.next(Self.bye(arrays: BridgeProtocol.maxNesting - 1)) == .message(.bye(reason: nil)))
        #expect(throws: TcpFrameError.malformed("nesting")) {
            try Self.next(Self.bye(arrays: BridgeProtocol.maxNesting))
        }
    }

    @Test("an unknown type nested past the limit is malformed, not ignored")
    func unknownTypeTooDeep() throws {
        let arrays = BridgeProtocol.maxNesting
        let body = #"{"type":"future","x":"# + String(repeating: "{\"y\":", count: arrays) + "1"
            + String(repeating: "}", count: arrays) + "}"
        #expect(throws: TcpFrameError.malformed("nesting")) { try Self.next(body) }
    }

    @Test("half a million open brackets are refused at once, without a crash")
    func veryDeep() {
        let body = #"{"type":"bye","x":"# + String(repeating: "[", count: 500_000)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            #expect(throws: TcpFrameError.malformed("nesting")) { try Self.next(body) }
        }
        #expect(elapsed < .seconds(1))
    }

    @Test("brackets inside strings do not count, nor do escaped quotes end them")
    func strings() throws {
        let brackets = String(repeating: "[{", count: 100)
        let reason = #"\"\#(brackets)\\\"\#(brackets)"#
        let body = #"{"type":"bye","reason":"\#(reason)"}"#
        #expect(try Self.next(body) == .message(.bye(reason: "\"\(brackets)\\\"\(brackets)")))
    }

    @Test("an escaped backslash ends its string, so the brackets after it count")
    func escapedBackslash() {
        let arrays = BridgeProtocol.maxNesting
        let body = #"{"type":"bye","reason":"\\","x":"# + String(repeating: "[", count: arrays)
            + String(repeating: "]", count: arrays) + "}"
        #expect(throws: TcpFrameError.malformed("nesting")) { try Self.next(body) }
    }

    @Test("a signal's plaintext nested past the limit is invalid; one at it is read")
    func signal() {
        func ping(arrays: Int) -> SignalInterpretation {
            let json = #"{"x":"# + String(repeating: "[", count: arrays) + String(repeating: "]", count: arrays) + "}"
            return Signal.interpret(type: 9, plaintext: Data(json.utf8), direction: .phoneToMac)
        }
        #expect(ping(arrays: BridgeProtocol.maxNesting - 1) == .valid(.ping))
        #expect(ping(arrays: BridgeProtocol.maxNesting) == .invalid)
    }

    @Test("the scanner counts the root as the first level")
    func scanner() {
        #expect(JsonNesting.isWithinLimit(Data("{}".utf8)))
        #expect(JsonNesting.isWithinLimit(Data(String(repeating: "[", count: 64).utf8)))
        #expect(!JsonNesting.isWithinLimit(Data(String(repeating: "[", count: 65).utf8)))
        #expect(JsonNesting.isWithinLimit(Data(("\"" + String(repeating: "[", count: 65) + "\"").utf8)))
    }

    private static func bye(arrays: Int) -> String {
        #"{"type":"bye","x":"# + String(repeating: "[", count: arrays) + String(repeating: "]", count: arrays) + "}"
    }

    private static func next(_ body: String) throws -> TcpFrameEvent? {
        var frame = Data()
        frame.appendUInt32(UInt32(body.utf8.count))
        frame.append(Data(body.utf8))
        var decoder = TcpFrameDecoder()
        decoder.append(frame)
        return try decoder.next()
    }
}
