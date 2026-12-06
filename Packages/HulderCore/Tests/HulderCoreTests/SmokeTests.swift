import Foundation
import Testing
@testable import HulderCore

@Test func bundleIdentifierMatchesTheProject() throws {
    let project = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "project.yml")
    let text = try String(contentsOf: project, encoding: .utf8)
    let line = try #require(text.split(separator: "\n").first { $0.contains("PRODUCT_BUNDLE_IDENTIFIER:") })
    let value = line.split(separator: ":", maxSplits: 1)[1].trimmingCharacters(in: .whitespaces)
    #expect(value == HulderCore.bundleID)
}
