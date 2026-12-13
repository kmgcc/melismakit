import XCTest
import MelismaModel
import MelismaTTML

final class MelismaTTMLTests: XCTestCase {
    func testDecodesBodyDurationIntoMediaDurationAndOmitsPlaceholderTitle() throws {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://itunes.apple.com/lyric-ttml-extensions" itunes:timing="Word">
          <body dur="04:15.000">
            <div>
              <p begin="00:01.000" end="00:04.000" itunes:key="L1">
                <span begin="00:01.000" end="00:02.000">Hel</span><span begin="00:02.000" end="00:04.000">lo</span>
              </p>
            </div>
          </body>
        </tt>
        """
        let doc = try TTMLDecoder().decode(xml)
        XCTAssertNil(doc.title)
        XCTAssertNil(doc.resolvedTitle)
        XCTAssertEqual(doc.mediaDuration ?? -1, 255.0, accuracy: 0.001)
        XCTAssertEqual(doc.declaredTimingMode, .word)
        XCTAssertEqual(doc.reliableLyricEndTime ?? -1, 4.0, accuracy: 0.001)
        XCTAssertEqual(doc.groups.first?.main.sourceID, "L1")
    }

    func testSecurityBoundariesRejectOversizedDeepNestingAndDoctype() {
        let tinyDecoder = TTMLDecoder(options: TTMLDecoderOptions(maximumInputBytes: 1024))
        let oversized = Data(repeating: 0x20, count: 2048)
        XCTAssertThrowsError(try tinyDecoder.decode(oversized)) { error in
            XCTAssertEqual(error as? TTMLDecodingError, .inputTooLarge(byteCount: 2048, limit: 1024))
        }

        let doctype = """
        <?xml version="1.0"?>
        <!DOCTYPE tt [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
        <tt xmlns="http://www.w3.org/ns/ttml"><body><p begin="0s" end="1s">&xxe;</p></body></tt>
        """
        XCTAssertThrowsError(try TTMLDecoder().decode(doctype)) { error in
            XCTAssertEqual(error as? TTMLDecodingError, .externalEntitiesDisallowed)
        }

        let shallowDecoder = TTMLDecoder(options: TTMLDecoderOptions(maximumElementDepth: 8))
        let deep = "<tt xmlns=\"http://www.w3.org/ns/ttml\"><body>"
            + String(repeating: "<div>", count: 12)
            + "<p begin=\"0s\" end=\"1s\">hi</p>"
            + String(repeating: "</div>", count: 12)
            + "</body></tt>"
        XCTAssertThrowsError(try shallowDecoder.decode(deep)) { error in
            XCTAssertEqual(error as? TTMLDecodingError, .nestingTooDeep(limit: 8))
        }
    }

    func testDecodeAsyncHonorsCancellation() async {
        let task = Task<LyricsDocument, Error> {
            withUnsafeCurrentTask { $0?.cancel() }
            let xml = "<tt xmlns=\"http://www.w3.org/ns/ttml\"><body><p begin=\"0s\" end=\"1s\">hi</p></body></tt>"
            return try await TTMLDecoder().decodeAsync(Data(xml.utf8))
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation error")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSidecarIndexRetainsPerKeyOrderAndBackgroundTranslations() throws {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <head><metadata><translations>
            <translation xml:lang="de">
              <text for="B">zwei</text><text for="A">eins<span ttm:role="x-bg">Echo</span></text>
            </translation>
            <translation xml:lang="en"><text for="missing">skip</text><text for="A">one</text></translation>
          </translations></metadata></head>
          <body>
            <p xml:id="A" begin="1s" end="2s">First<span ttm:role="x-bg">echo</span></p>
            <p xml:id="B" begin="2s" end="3s">Second</p>
          </body>
        </tt>
        """
        let groups = try TTMLDecoder().decode(xml).groups
        XCTAssertEqual(groups.first?.main.translations.map(\.text), ["eins", "one"])
        XCTAssertEqual(groups.first?.background?.translations.map(\.text), ["Echo"])
        XCTAssertEqual(groups.last?.main.translations.map(\.text), ["zwei"])
    }

    func testEmptyFrameComponentThrowsInsteadOfIndexingMissingValue() {
        let xml = #"<tt xmlns="http://www.w3.org/ns/ttml"><body><p begin="00:00:01:" end="2s">bad</p></body></tt>"#
        XCTAssertThrowsError(try TTMLDecoder().decode(xml))
    }
}
