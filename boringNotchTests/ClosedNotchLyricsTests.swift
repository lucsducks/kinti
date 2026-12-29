//
//  ClosedNotchLyricsTests.swift
//  boringNotchTests
//

import XCTest

@testable import boringNotch

final class ClosedNotchLyricsTests: XCTestCase {
    func testShowsTheCurrentLineUntilTheNextOneStarts() {
        let step = ClosedNotchLyricStep(position: 12, rate: 1, lineStart: 10, lineEnd: 15)
        XCTAssertEqual(step.action, .show)
        XCTAssertEqual(step.wait ?? 0, 3, accuracy: 0.001)
    }

    func testFasterPlaybackShortensTheWait() {
        let step = ClosedNotchLyricStep(position: 12, rate: 1.5, lineStart: 10, lineEnd: 15)
        XCTAssertEqual(step.wait ?? 0, 2, accuracy: 0.001)
    }

    func testLastLineStaysWithoutAnotherWait() {
        let step = ClosedNotchLyricStep(position: 200, rate: 1, lineStart: 190, lineEnd: nil)
        XCTAssertEqual(step.action, .show)
        XCTAssertNil(step.wait)
    }

    func testIntroClearsTheRowOnlyWhenTheFirstLineIsFarAway() {
        XCTAssertEqual(ClosedNotchLyricStep(position: 0, rate: 1, lineStart: 14, lineEnd: 18).action, .clear)
        XCTAssertEqual(ClosedNotchLyricStep(position: 13.5, rate: 1, lineStart: 14, lineEnd: 18).action, .keep)
    }

    func testAlwaysWaitsSoTheLoopCannotSpin() {
        let step = ClosedNotchLyricStep(position: 15, rate: 1, lineStart: 10, lineEnd: 15)
        XCTAssertGreaterThanOrEqual(step.wait ?? 0, 0.05)
        let stopped = ClosedNotchLyricStep(position: 12, rate: 0, lineStart: 10, lineEnd: 15)
        XCTAssertTrue((stopped.wait ?? 0).isFinite)
    }

    func testAdapterPayloadUsesMicroseconds() throws {
        let json = #"{"diff":false,"payload":{"title":"Song","durationMicros":215500000,"elapsedTimeMicros":1250000,"timestampEpochMicros":1798500000123456}}"#
        let payload = try JSONDecoder().decode(NowPlayingUpdate.self, from: Data(json.utf8)).payload
        XCTAssertEqual(payload.durationMicros, 215_500_000)
        XCTAssertEqual(payload.elapsedTimeMicros, 1_250_000)
        XCTAssertEqual(payload.timestampEpochMicros, 1_798_500_000_123_456)
    }
}
