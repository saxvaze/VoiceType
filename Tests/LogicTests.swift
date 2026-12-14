import AppKit
import XCTest
@testable import VoiceType

final class PressGateTests: XCTestCase {
    let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    func testShortTapRejected() {
        var gate = PressGate()
        gate.press(at: t0)
        XCTAssertFalse(gate.release(at: t0.addingTimeInterval(0.2)))
    }

    func testHoldAccepted() {
        var gate = PressGate()
        gate.press(at: t0)
        XCTAssertTrue(gate.release(at: t0.addingTimeInterval(0.5)))
    }

    func testReleaseWithoutPress() {
        var gate = PressGate()
        XCTAssertFalse(gate.release(at: t0))
    }

    func testRepeatedPressKeepsFirstTimestamp() {
        var gate = PressGate()
        gate.press(at: t0)
        gate.press(at: t0.addingTimeInterval(0.4)) // key auto-repeat
        XCTAssertTrue(gate.release(at: t0.addingTimeInterval(0.5)))
        XCTAssertFalse(gate.release(at: t0.addingTimeInterval(0.6)), "second release has no open press")
    }
}

final class TranscriptAssemblerTests: XCTestCase {
    func testVolatileReplacedThenFinalized() {
        var t = TranscriptAssembler()
        t.add("hel", isFinal: false)
        XCTAssertEqual(t.text, "hel")
        t.add("hello ", isFinal: true)
        t.add("wor", isFinal: false)
        XCTAssertEqual(t.text, "hello wor")
    }

    func testTrimsWhitespace() {
        var t = TranscriptAssembler()
        t.add("  hi there ", isFinal: true)
        XCTAssertEqual(t.text, "hi there")
    }

    func testEmpty() {
        XCTAssertEqual(TranscriptAssembler().text, "")
    }
}

final class PasteboardSnapshotTests: XCTestCase {
    func testSnapshotRestoresMultipleTypes() {
        let pb = NSPasteboard(name: NSPasteboard.Name("voicetype.tests.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let rtf = Data("{\\rtf1 hi}".utf8)
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString("original", forType: .string)
        item.setData(rtf, forType: .rtf)
        pb.writeObjects([item])

        let snapshot = PasteboardSnapshot.capture(pb)
        pb.clearContents()
        pb.setString("dictated", forType: .string)
        snapshot.restore(to: pb)

        XCTAssertEqual(pb.string(forType: .string), "original")
        XCTAssertEqual(pb.data(forType: .rtf), rtf)
    }

    func testEmptyPasteboardRestoresEmpty() {
        let pb = NSPasteboard(name: NSPasteboard.Name("voicetype.tests.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.clearContents()
        let snapshot = PasteboardSnapshot.capture(pb)
        pb.setString("dictated", forType: .string)
        snapshot.restore(to: pb)
        XCTAssertNil(pb.string(forType: .string))
    }
}

final class PasteboardOrderTests: XCTestCase {
    func testSnapshotPreservesTypeOrder() {
        let pb = NSPasteboard(name: NSPasteboard.Name("voicetype.tests.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let types: [NSPasteboard.PasteboardType] = [.rtf, .html, .string, .init("com.example.a"), .init("com.example.b"), .init("com.example.c")]
        pb.clearContents()
        let item = NSPasteboardItem()
        for type in types { item.setData(Data(type.rawValue.utf8), forType: type) }
        pb.writeObjects([item])
        let before = pb.pasteboardItems!.first!.types

        let snapshot = PasteboardSnapshot.capture(pb)
        pb.clearContents()
        pb.setString("dictated", forType: .string)
        snapshot.restore(to: pb)

        XCTAssertEqual(pb.pasteboardItems!.first!.types, before)
    }
}

@MainActor
final class SerialJobQueueTests: XCTestCase {
    func testJobsRunInOrderWithoutOverlap() async {
        let queue = SerialJobQueue()
        var log: [String] = []
        queue.enqueue {
            log.append("1 start")
            try? await Task.sleep(for: .milliseconds(150))
            log.append("1 end")
        }
        queue.enqueue {
            log.append("2 start")
            log.append("2 end")
        }
        await queue.drain()
        XCTAssertEqual(log, ["1 start", "1 end", "2 start", "2 end"])
    }
}
