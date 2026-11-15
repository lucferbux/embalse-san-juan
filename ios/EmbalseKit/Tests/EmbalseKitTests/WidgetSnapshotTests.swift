import SwiftUI
import WidgetKit
import XCTest
@testable import EmbalseKit

/// Renders each widget to `build/widget-snapshots` for review with `make widgets`.
/// It asserts that rendering works; how they look still takes a person looking at the images.
@MainActor
final class WidgetSnapshotTests: XCTestCase {
    private let output = Fixture.root.appending(path: "build/widget-snapshots")
    private lazy var now = (try? Fixture.snapshot().live.observedAt.addingTimeInterval(1800)) ?? .now

    // Sizes: the largest iPhones, and the smallest that iOS 18 supports (iPhone SE).
    private let small = CGSize(width: 170, height: 170)
    private let smallest = CGSize(width: 148, height: 148)
    private let medium = CGSize(width: 364, height: 170)
    private let mediumSmallest = CGSize(width: 321, height: 148)
    private let large = CGSize(width: 364, height: 382)
    private let largeSmallest = CGSize(width: 321, height: 324)
    private let extraLarge = CGSize(width: 716, height: 360)

    /// The fixture only spans 2 days, so charts get a believable 90-day curve and the whole chain.
    private func snapshot() throws -> Snapshot {
        var snapshot = try Fixture.snapshot()
        let calendar = Calendar(identifier: .gregorian)
        snapshot.daily = (0..<90).map { offset in
            let date = calendar.date(byAdding: .day, value: offset - 89, to: snapshot.live.observedAt)!
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            let text = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
            return Snapshot.DailyPoint(date: text, volumeHm3: 84 - Double(offset) * 0.19 + sin(Double(offset) / 6))
        }
        return snapshot
    }

    private func render(_ name: String, size: CGSize, scheme: ColorScheme = .light, corner: CGFloat = 22, @ViewBuilder content: () -> some View) throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let view = content()
            .frame(width: size.width, height: size.height)
            .background(scheme == .dark ? Color.black : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .padding(8)
            .background(Color(white: scheme == .dark ? 0.15 : 0.85))
            .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.uiImage)
        try XCTUnwrap(image.pngData()).write(to: output.appending(path: "\(name).png"))
    }

    func testSmall() throws {
        let snapshot = try snapshot()
        try render("small-light", size: small) { SmallWidgetView(snapshot: snapshot, now: now) }
        try render("small-dark", size: small, scheme: .dark) { SmallWidgetView(snapshot: snapshot, now: now) }
        try render("small-smallest", size: smallest) { SmallWidgetView(snapshot: snapshot, now: now) }
    }

    func testSmallAtExtremes() throws {
        var snapshot = try snapshot()
        for percent in [8.0, 30, 62, 97] {
            snapshot.live.percent = percent
            let current = snapshot
            try render("small-\(Int(percent))", size: small) { SmallWidgetView(snapshot: current, now: now) }
        }
    }

    func testSmallWhenStale() throws {
        let snapshot = try snapshot()
        let later = snapshot.live.observedAt.addingTimeInterval(24 * 3600)
        try render("small-stale", size: smallest) { SmallWidgetView(snapshot: snapshot, now: later) }
    }

    func testMedium() throws {
        let snapshot = try snapshot()
        try render("medium-light", size: medium) { MediumWidgetView(snapshot: snapshot, now: now) }
        try render("medium-dark", size: medium, scheme: .dark) { MediumWidgetView(snapshot: snapshot, now: now) }
        try render("medium-smallest", size: mediumSmallest) { MediumWidgetView(snapshot: snapshot, now: now) }
    }

    func testLarge() throws {
        let snapshot = try snapshot()
        try render("large-light", size: large) { LargeWidgetView(snapshot: snapshot, now: now) }
        try render("large-dark", size: large, scheme: .dark) { LargeWidgetView(snapshot: snapshot, now: now) }
        try render("large-smallest", size: largeSmallest) { LargeWidgetView(snapshot: snapshot, now: now) }
    }

    func testExtraLarge() throws {
        let snapshot = try snapshot()
        try render("xl-light", size: extraLarge) { ExtraLargeWidgetView(snapshot: snapshot, now: now) }
    }

    func testTinted() throws {
        let snapshot = try snapshot()
        try render("small-tinted", size: small, scheme: .dark) {
            SmallWidgetView(snapshot: snapshot, now: now)
                .environment(\.widgetRenderingMode, .accented)
                .background(Color(red: 0.1, green: 0.15, blue: 0.3))
        }
        try render("medium-tinted", size: medium, scheme: .dark) {
            MediumWidgetView(snapshot: snapshot, now: now)
                .environment(\.widgetRenderingMode, .accented)
                .background(Color(red: 0.1, green: 0.15, blue: 0.3))
        }
    }

    private func history() throws -> History {
        try FirestoreClient.makeDecoder().decode(History.self, from: Data(contentsOf: Fixture.root.appending(path: "contract/fixtures/history.json")))
    }

    /// For the store's widget image: today's real data, when scripts/store-widgets.sh has saved it to build/store-data.
    /// Rendered in the test run's language, so it matches the screenshots.
    func testStoreWidgets() throws {
        let folder = Fixture.root.appending(path: "build/store-data")
        guard let snapshotData = try? Data(contentsOf: folder.appending(path: "snapshot.json")),
              let historyData = try? Data(contentsOf: folder.appending(path: "history.json")) else {
            throw XCTSkip("No build/store-data")
        }
        let decoder = FirestoreClient.makeDecoder()
        let snapshot = try decoder.decode(Snapshot.self, from: snapshotData)
        let history = try decoder.decode(History.self, from: historyData)
        let now = snapshot.live.observedAt.addingTimeInterval(600)
        try render("store-small", size: small) { SmallWidgetView(snapshot: snapshot, now: now) }
        try render("store-medium", size: medium) { MediumWidgetView(snapshot: snapshot, now: now) }
        try render("store-year", size: medium) { YearWidgetView(snapshot: snapshot, now: now, history: history) }
        try render("store-large", size: large) { LargeWidgetView(snapshot: snapshot, now: now) }
        try render("store-river", size: small) { RiverWidgetView(snapshot: snapshot, now: now) }
        try render("store-comparison", size: large) { ComparisonWidgetView(snapshot: snapshot, history: history) }
        try render("store-small-dark", size: small, scheme: .dark) { SmallWidgetView(snapshot: snapshot, now: now) }
    }

    func testHistory() throws {
        let snapshot = try snapshot()
        let history = try history()
        try render("year-medium-light", size: medium) { YearWidgetView(snapshot: snapshot, now: now, history: history) }
        try render("year-medium-dark", size: medium, scheme: .dark) { YearWidgetView(snapshot: snapshot, now: now, history: history) }
        try render("year-large", size: large) { YearWidgetView(snapshot: snapshot, now: now, history: history) }
        try render("comparison-large", size: large) { ComparisonWidgetView(snapshot: snapshot, history: history) }
        try render("comparison-large-dark", size: large, scheme: .dark) { ComparisonWidgetView(snapshot: snapshot, history: history) }
    }

    func testRiver() throws {
        let snapshot = try snapshot()
        try render("river-small", size: small) { RiverWidgetView(snapshot: snapshot, now: now) }
        try render("river-medium-dark", size: medium, scheme: .dark) { RiverWidgetView(snapshot: snapshot, now: now) }
    }

    func testLockScreen() throws {
        let snapshot = try snapshot()
        try render("lock-circular", size: CGSize(width: 76, height: 76), scheme: .dark, corner: 38) {
            CircularLockWidgetView(snapshot: snapshot)
                .environment(\.widgetRenderingMode, .accented)
        }
        try render("lock-rectangular", size: CGSize(width: 172, height: 76), scheme: .dark, corner: 12) {
            RectangularLockWidgetView(snapshot: snapshot)
                .environment(\.widgetRenderingMode, .accented)
        }
        try render("lock-inline", size: CGSize(width: 240, height: 28), scheme: .dark, corner: 6) {
            InlineLockWidgetView(snapshot: snapshot)
                .environment(\.widgetRenderingMode, .accented)
        }
    }
}
