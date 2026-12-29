import XCTest

/// Walks through the app the way a user would and keeps a picture of every screen.
class ScreenTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    func launch(_ arguments: String...) {
        app.launchArguments = ["-demo"] + arguments
        app.launch()
    }

    func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func closePlayer() {
        app.buttons["closePlayer"].tap()
        XCTAssert(app.buttons["closePlayer"].waitForNonExistence(timeout: 8), "the player must close")
    }

    func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }
}

final class ListeningTests: ScreenTests {
    func testListening() {
        launch("-play")
        XCTAssert(app.buttons["continue"].waitForExistence(timeout: 20))
        sleep(2)
        picture("01-home")
        tab("مكتبتي"); sleep(1)
        picture("02-library")
        app.staticTexts["محاضرات الشبكات"].firstMatch.tap(); sleep(1)
        picture("03-folder")

        app.buttons["miniPlayer"].firstMatch.tap()
        let play = app.buttons["playPause"]
        XCTAssert(play.waitForExistence(timeout: 8))
        sleep(2)
        picture("04-player")
        let scrubber = app.otherElements["scrubber"].firstMatch
        let before = scrubber.value as? String
        sleep(3)
        XCTAssertNotEqual(before, scrubber.value as? String, "the position must move while playing")

        app.buttons["speed"].tap(); sleep(1)
        picture("05-speed")
        app.buttons["إغلاق"].firstMatch.tap(); sleep(1)
        app.buttons["lists"].tap(); sleep(1)
        picture("06-queue")
        app.buttons["الفصول"].firstMatch.tap(); sleep(1)
        picture("07-chapters")
        app.buttons["إغلاق"].firstMatch.tap(); sleep(1)

        app.buttons["sleep"].tap()
        XCTAssert(app.buttons["startSleep"].waitForExistence(timeout: 5)); sleep(1)
        picture("08-sleep")
        app.buttons["startSleep"].tap(); sleep(1)
        app.buttons["sleep"].tap()
        XCTAssert(app.buttons["cancelSleep"].waitForExistence(timeout: 5)); sleep(1)
        picture("09-sleep-running")
        app.buttons["إغلاق"].firstMatch.tap(); sleep(1)

        closePlayer()

        // The Dynamic Island: small first, then open.
        XCUIDevice.shared.press(.home); sleep(6)
        picture("10-island")
        let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        phone.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.03)).press(forDuration: 1.5); sleep(1)
        picture("11-island-open")
    }

    /// Swiping the app away in the app switcher has to end it at once and take its card with it.
    func testSwipingAway() {
        launch("-play")
        XCTAssert(app.buttons["continue"].waitForExistence(timeout: 20))
        XCUIDevice.shared.press(.home); sleep(3)
        let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func point(_ y: Double) -> XCUICoordinate { phone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)) }
        point(0.995).press(forDuration: 0.05, thenDragTo: point(0.55), withVelocity: .slow, thenHoldForDuration: 1.2)
        sleep(2)
        picture("21-switcher")
        point(0.55).press(forDuration: 0.05, thenDragTo: point(0.05), withVelocity: .fast, thenHoldForDuration: 0)
        let closed = app.wait(for: .notRunning, timeout: 6)
        sleep(2)
        picture("22-closed")
        XCTAssert(closed, "the app must close at once")
    }

    func testSleepTimerStopsPlayback() {
        launch("-play", "-sleep", "0.15")
        let card = app.staticTexts["توقّف بمؤقت النوم"]
        XCTAssert(card.waitForExistence(timeout: 40))
        XCTAssertEqual(app.buttons["continue"].label, "أكمل")
        picture("12-slept")
    }
}

final class OnlineTests: ScreenTests {
    func testPodcasts() {
        launch()
        tab("بودكاست"); sleep(8)
        picture("13-podcasts")
        let first = app.scrollViews.buttons.firstMatch
        guard first.waitForExistence(timeout: 20) else { return XCTFail("no podcasts") }
        first.tap(); sleep(8)
        picture("14-show")
    }

    func testSettingsAndLight() {
        launch()
        app.buttons["الإعدادات"].firstMatch.tap(); sleep(1)
        picture("15-settings")
    }
}

/// Adds recordings through the Files app. The workflow puts them there, in "نظرية التطور", and says so in `FILES`.
final class FilesTests: ScreenTests {
    /// A file or folder in the Files window, by the start of its name.
    private func entry(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ OR identifier BEGINSWITH %@", name, name)).firstMatch
    }

    /// Opens the Files window and goes to the recordings.
    private func openFiles(_ button: String) throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["FILES"] == nil, "no recordings in the Files app")
        launch()
        tab("مكتبتي")
        app.buttons["إضافة"].firstMatch.tap()
        app.buttons[button].firstMatch.tap()
        // It starts with the recent files, in the app's own folder, or where it was left.
        let folder = entry("نظرية التطور"), phone = entry("On My iPhone")
        let browse = app.tabBars["DOC.browsingModeTabBar"].buttons["Browse"]
        let back = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].buttons["BackButton"]
        XCTAssert(browse.waitForExistence(timeout: 20))
        for _ in 0..<6 where !folder.waitForExistence(timeout: 4) {
            if !browse.isSelected { browse.tap() } else if phone.exists, phone.isHittable { phone.tap() } else if back.exists { back.tap() }
        }
        folder.tap()
    }

    private func finish(_ name: String) {
        app.buttons.matching(NSPredicate(format: "label IN {'Open', 'فتح'}")).firstMatch.tap()
        XCTAssert(app.staticTexts["أُضيف 3 ملفات."].waitForExistence(timeout: 20), "the files must be added")
        app.buttons["حسنًا"].firstMatch.tap()
        let folder = app.buttons.matching(NSPredicate(format: "label CONTAINS 'نظرية التطور'")).firstMatch
        XCTAssert(folder.waitForExistence(timeout: 8))
        sleep(1); picture(name)
    }

    func testAddingFiles() throws {
        try openFiles("ملفات")
        for number in ["01 - نظرية", "02 - نظرية", "03 - نظرية"] {
            XCTAssert(entry(number).waitForExistence(timeout: 30), "\(number) must be in the list")
            entry(number).tap()
        }
        picture("25-picker")
        finish("26-added")
    }

    func testAddingAFolder() throws {
        try openFiles("مجلد كامل")
        XCTAssert(entry("01 - نظرية").waitForExistence(timeout: 30))
        picture("27-folder")
        finish("28-added")
    }
}

final class YouTubeTests: ScreenTests {
    func testYouTube() {
        launch("-search", "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        let link = app.buttons["playLink"].firstMatch
        XCTAssert(link.waitForExistence(timeout: 15))
        picture("16-link")
        link.tap()
        XCTAssert(app.buttons["closePlayer"].waitForExistence(timeout: 8), "the player must open without waiting for YouTube")
        sleep(14)
        picture("17-video")
        closePlayer()
        sleep(1); picture("18-floating")
        // An open search hides the other tabs behind the home button.
        app.buttons["الرئيسية"].firstMatch.tap(); sleep(1)
        tab("يوتيوب"); sleep(2)
        picture("19-youtube")
    }

    /// A video picked on the YouTube site inside the app.
    func testPickingFromTheSite() {
        launch("-site", "https://m.youtube.com/watch?v=dQw4w9WgXcQ")
        XCTAssert(app.tabBars.buttons["يوتيوب"].waitForExistence(timeout: 15))
        tab("يوتيوب")
        app.buttons["تصفّح يوتيوب"].firstMatch.tap()
        let pick = app.buttons["استمع في MY Pod"].firstMatch
        XCTAssert(pick.waitForExistence(timeout: 30))
        XCTAssert(app.webViews.links.firstMatch.waitForExistence(timeout: 60), "the site must show")
        sleep(3); picture("23-site")
        pick.tap()
        XCTAssert(app.buttons["closePlayer"].waitForExistence(timeout: 10), "the player must open after the site closes")
        sleep(5); picture("24-picked")
    }

    func testChannel() {
        launch("-search", "@TED")
        let link = app.buttons["فتح القناة أو القائمة"].firstMatch
        XCTAssert(link.waitForExistence(timeout: 15))
        link.tap(); sleep(10)
        picture("20-channel")
    }
}
