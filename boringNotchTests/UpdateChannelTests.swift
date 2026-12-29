//
//  UpdateChannelTests.swift
//  boringNotchTests
//

import Foundation
import XCTest
@testable import boringNotch

final class UpdateChannelTests: XCTestCase {
    func testOnlyBetaAllowsBetaItems() {
        XCTAssertEqual(UpdateChannel.stable.allowedSparkleChannels, [])
        XCTAssertEqual(UpdateChannel.beta.allowedSparkleChannels, ["beta"])
    }

    func testNightlyIsGone() {
        XCTAssertEqual(UpdateChannel.allCases, [.stable, .beta])
        XCTAssertNil(UpdateChannel(rawValue: "dev"))
    }

    func testBundleReadsKintiFeed() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let feed = try XCTUnwrap(info["SUFeedURL"] as? String)
        XCTAssertTrue(feed.hasPrefix("https://raw.githubusercontent.com/lucsducks/kinti/"))
        let key = try XCTUnwrap(info["SUPublicEDKey"] as? String)
        XCTAssertEqual(Data(base64Encoded: key)?.count, 32)
        XCTAssertEqual(info["SUEnableInstallerLauncherService"] as? Bool, true)
    }
}
