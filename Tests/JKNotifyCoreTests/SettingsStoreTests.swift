import Foundation

final class SettingsStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "jk-notify-settings-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testDefaultsWhenNothingSaved() {
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), .default)
    }

    func testRoundTrip() {
        let store = SettingsStore(defaults: defaults)
        var settings = Settings(opacity: 0.7, pollIntervalSeconds: 30, soundEnabled: false,
                                notifyOnlyFailures: true, alwaysOnByDefault: true)
        store.save(settings)
        XCTAssertEqual(store.load(), settings)

        settings.soundEnabled = true
        store.save(settings)
        XCTAssertEqual(store.load().soundEnabled, true)
    }

    func testOpacityIsClampedOnLoad() {
        let store = SettingsStore(defaults: defaults)
        store.save(Settings(opacity: 5.0))      // out of range high
        XCTAssertEqual(store.load().opacity, 1.0)
        store.save(Settings(opacity: 0.05))     // out of range low
        XCTAssertEqual(store.load().opacity, 0.3)
    }

    func testInvalidPollIntervalFallsBack() {
        let store = SettingsStore(defaults: defaults)
        store.save(Settings(pollIntervalSeconds: 7))   // not a valid choice
        XCTAssertEqual(store.load().pollIntervalSeconds, 5)
    }

    func testEmptySoundNameFallsBack() {
        let store = SettingsStore(defaults: defaults)
        store.save(Settings(soundName: ""))
        XCTAssertEqual(store.load().soundName, "Glass")
    }

    func testSoundNameRoundTrips() {
        let store = SettingsStore(defaults: defaults)
        store.save(Settings(soundName: "Submarine"))
        XCTAssertEqual(store.load().soundName, "Submarine")
    }

    func testOpaqueOnHoverRoundTrips() {
        let store = SettingsStore(defaults: defaults)
        XCTAssertTrue(Settings.default.opaqueOnHover, "opaque-on-hover is on by default")
        store.save(Settings(opaqueOnHover: false))
        XCTAssertEqual(store.load().opaqueOnHover, false)
    }

    /// Persisted data from an older build won't have the newer keys; decoding must fill
    /// them with defaults rather than discarding every saved setting.
    func testMissingKeysFallBackToDefaultsWithoutWipingOthers() throws {
        // Simulate an older settings blob that predates `opaqueOnHover`.
        let legacyJSON = #"{"opacity":0.6,"pollIntervalSeconds":10,"soundEnabled":false,"soundName":"Hero","notifyOnlyFailures":true,"alwaysOnByDefault":true}"#
        defaults.set(Data(legacyJSON.utf8), forKey: "jk-notify.settings")

        let loaded = SettingsStore(defaults: defaults).load()
        XCTAssertEqual(loaded.opacity, 0.6, "existing settings survive the upgrade")
        XCTAssertEqual(loaded.soundName, "Hero")
        XCTAssertEqual(loaded.notifyOnlyFailures, true)
        XCTAssertEqual(loaded.opaqueOnHover, true, "missing key takes the default")
    }
}
