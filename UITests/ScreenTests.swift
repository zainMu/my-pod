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

    /// A line of a list, by the start of its text.
    func row(_ name: String) -> XCUIElement { app.cells.containing(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch }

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

        // Only the player of iOS shows outside the app.
        XCUIDevice.shared.press(.home); sleep(6)
        picture("10-outside")
        let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        phone.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0)).press(forDuration: 0.05, thenDragTo: phone.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.9)))
        sleep(2)
        picture("11-lock-screen")
    }

    /// Swiping the app away in the app switcher has to end it at once.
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

final class PageTests: ScreenTests {
    func testFirstLaunch() {
        launch("-empty")
        let start = app.buttons["start"]
        XCTAssert(start.waitForExistence(timeout: 20))
        XCTAssertFalse(app.tabBars.buttons["بودكاست"].exists)
        XCTAssertFalse(app.tabBars.buttons["يوتيوب"].exists)
        sleep(1); picture("13-first")
        start.tap()
        XCTAssert(app.buttons["اختيار ملفات"].waitForExistence(timeout: 8))
        sleep(1); picture("14-empty")
    }

    func testSettings() {
        launch()
        app.buttons["الإعدادات"].firstMatch.tap(); sleep(1)
        picture("15-settings")
    }

    func testSearch() {
        launch()
        app.tabBars.buttons["بحث"].firstMatch.tap()
        let field = app.searchFields.firstMatch
        XCTAssert(field.waitForExistence(timeout: 8))
        picture("16-search")
        field.tap()
        field.typeText("الأيام")
        XCTAssert(app.staticTexts["الفصل الثاني"].waitForExistence(timeout: 8), "the files of a folder must be found by its name")
        sleep(1); picture("17-found")
    }
}

final class PlaylistTests: ScreenTests {
    private func titles() -> [String] {
        let names = ["01 مقدمة في الشبكات", "02 طبقات النموذج المرجعي", "03 العناوين والتوجيه"]
        return names.filter { app.staticTexts[$0].exists }.sorted { app.staticTexts[$0].firstMatch.frame.minY < app.staticTexts[$1].firstMatch.frame.minY }.map { String($0.prefix(2)) }
    }

    func testPlaylist() {
        launch()
        tab("قوائم التشغيل")
        XCTAssert(app.staticTexts["قبل النوم"].firstMatch.waitForExistence(timeout: 8)); sleep(1)
        picture("30-playlists")

        app.buttons["قائمة جديدة"].firstMatch.tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssert(name.waitForExistence(timeout: 8))
        name.tap()
        name.typeText("للطريق")
        picture("31-name")
        app.alerts.buttons["حفظ"].tap()

        let add = app.buttons["إضافة ملفات"].firstMatch
        XCTAssert(add.waitForExistence(timeout: 8), "the new playlist must open")
        XCTAssert(app.navigationBars["للطريق"].exists)
        add.tap()
        let all = app.buttons["تحديد الكل"]
        XCTAssert(all.firstMatch.waitForExistence(timeout: 8))
        app.staticTexts["01 مقدمة في الشبكات"].firstMatch.tap()
        app.staticTexts["02 طبقات النموذج المرجعي"].firstMatch.tap()
        app.staticTexts["03 العناوين والتوجيه"].firstMatch.tap()
        sleep(1); picture("32-choose")
        app.buttons["addChosen"].firstMatch.tap()
        XCTAssert(app.buttons["playAll"].waitForExistence(timeout: 8))
        sleep(1); picture("33-playlist")
        XCTAssertEqual(titles(), ["01", "02", "03"])

        app.buttons["تعديل"].firstMatch.tap(); sleep(1)
        picture("34-order")
        /// Drags a line by its handle. 0 is the top edge of the other line, 1 its bottom edge.
        func drag(_ name: String, to other: String, _ y: Double) {
            func handle(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS 'ترتيب' AND label CONTAINS %@", name)).firstMatch }
            let line = app.cells.containing(.staticText, identifier: other).firstMatch
            handle(name).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.6, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: 0.073, dy: y)), withVelocity: .slow, thenHoldForDuration: 0.5)
            sleep(1)
        }
        drag("02 طبقات النموذج المرجعي", to: "01 مقدمة في الشبكات", 0.3)
        XCTAssertEqual(titles(), ["02", "01", "03"])
        drag("02 طبقات النموذج المرجعي", to: "01 مقدمة في الشبكات", 0.7)
        XCTAssertEqual(titles(), ["01", "02", "03"])
        drag("03 العناوين والتوجيه", to: "01 مقدمة في الشبكات", 0.3)
        picture("35-moved")
        XCTAssertEqual(titles(), ["03", "01", "02"])
        app.buttons["تم"].firstMatch.tap(); sleep(1)

        // It plays in that order.
        app.staticTexts["03 العناوين والتوجيه"].firstMatch.tap(); sleep(2)
        app.buttons["miniPlayer"].firstMatch.tap()
        XCTAssert(app.buttons["lists"].waitForExistence(timeout: 8))
        app.buttons["lists"].tap(); sleep(1)
        picture("36-queue")
        XCTAssertEqual(titles().filter { $0 != "03" }, ["01", "02"])
    }

    /// From the menu of a file, while the player is in front.
    func testAddingFromThePlayer() {
        launch("-play")
        XCTAssert(app.buttons["continue"].waitForExistence(timeout: 20))
        app.buttons["miniPlayer"].firstMatch.tap()
        XCTAssert(app.buttons["playPause"].waitForExistence(timeout: 8)); sleep(1)
        app.buttons["خيارات"].firstMatch.tap()
        app.buttons["إضافة إلى قائمة تشغيل"].firstMatch.tap(); sleep(1)
        picture("37-menu")
        app.buttons["قائمة جديدة"].firstMatch.tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssert(name.waitForExistence(timeout: 8), "the name must be asked for over the player")
        name.tap()
        name.typeText("مراجعة")
        app.alerts.buttons["حفظ"].tap(); sleep(1)
        closePlayer()
        tab("قوائم التشغيل")
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'مراجعة'")).firstMatch.waitForExistence(timeout: 8))
        picture("38-made")
    }
}

/// Does something with several files at once.
final class SelectionTests: ScreenTests {
    private func choose(_ button: String, _ choice: String) {
        app.buttons[button].firstMatch.tap()
        let line = app.buttons[choice].firstMatch
        XCTAssert(line.waitForExistence(timeout: 8), "\(choice) must be in the menu"); sleep(1)
        if choice == "مجلد جديد" { picture("41-folders") }
        line.tap()
    }

    private func expectTitle(_ title: String) { XCTAssert(app.navigationBars[title].waitForExistence(timeout: 8), "the title must be \(title)") }

    private func expect(_ name: String, holds count: String) {
        let line = app.cells.containing(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", name, count)).firstMatch
        XCTAssert(line.waitForExistence(timeout: 8), "\(name) must hold \(count)")
    }

    private func name(_ text: String) {
        let field = app.alerts.textFields.firstMatch
        XCTAssert(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText(text)
        app.alerts.buttons["حفظ"].tap()
    }

    func testPlaylistsAndFolders() {
        launch()
        tab("مكتبتي")
        XCTAssert(row("كتاب الأيام").waitForExistence(timeout: 20))
        app.buttons["تحديد"].firstMatch.tap()
        expectTitle("حدّد الملفات")
        XCTAssertFalse(app.buttons["removeChosen"].firstMatch.isEnabled)
        // A folder stands for its files.
        row("كتاب الأيام").tap()
        row("ملاحظات اجتماع الثلاثاء").tap()
        expectTitle("3 ملفات"); sleep(1)
        picture("40-chosen")
        choose("إضافة لقائمة", "قبل النوم")
        expectTitle("مكتبتي")
        tab("قوائم التشغيل")
        expect("قبل النوم", holds: "5 ملفات")

        tab("مكتبتي")
        app.buttons["تحديد"].firstMatch.tap()
        row("مقابلة عن العمل الحر").tap()
        row("ملاحظات اجتماع الثلاثاء").tap()
        expectTitle("ملفان")
        choose("نقل لمجلد", "مجلد جديد")
        name("متفرقات")
        expect("متفرقات", holds: "ملفان"); sleep(1)
        picture("42-moved")

        // Moving everything away closes the folder.
        row("متفرقات").tap()
        expectTitle("متفرقات")
        app.buttons["تحديد"].firstMatch.tap()
        app.buttons["تحديد الكل"].firstMatch.tap()
        expectTitle("ملفان"); sleep(1)
        picture("43-folder")
        choose("نقل لمجلد", "كتاب الأيام")
        expectTitle("مكتبتي")
        expect("كتاب الأيام", holds: "4 ملفات")
        XCTAssertFalse(row("متفرقات").exists)
        tab("قوائم التشغيل")
        expect("قبل النوم", holds: "5 ملفات")
    }

    func testDeletingAndMovingWhilePlaying() {
        launch("-play")
        XCTAssert(app.buttons["continue"].waitForExistence(timeout: 20))
        tab("مكتبتي")
        row("محاضرات الشبكات").tap()
        expectTitle("محاضرات الشبكات")
        app.buttons["تحديد"].firstMatch.tap()
        row("02 طبقات النموذج المرجعي").tap()
        row("03 العناوين والتوجيه").tap()
        expectTitle("ملفان")
        app.buttons["removeChosen"].firstMatch.tap()
        let delete = app.buttons.matching(NSPredicate(format: "label == 'حذف' AND identifier != 'removeChosen'")).firstMatch
        XCTAssert(delete.waitForExistence(timeout: 8)); sleep(1)
        picture("44-delete")
        delete.tap()
        expectTitle("محاضرات الشبكات")
        XCTAssert(row("02 طبقات النموذج المرجعي").waitForNonExistence(timeout: 8))
        XCTAssert(row("01 مقدمة في الشبكات").exists)

        app.buttons["تحديد"].firstMatch.tap()
        row("01 مقدمة في الشبكات").tap()
        expectTitle("ملف واحد")
        choose("نقل لمجلد", "مجلد جديد")
        name("شبكات")
        expect("شبكات", holds: "ملف واحد")
        // It still plays, from where it was.
        app.buttons["miniPlayer"].firstMatch.tap()
        let scrubber = app.otherElements["scrubber"].firstMatch
        XCTAssert(scrubber.waitForExistence(timeout: 8)); sleep(2)
        picture("45-still-playing")
        let before = scrubber.value as? String
        // The text starts with an invisible mark for its direction.
        let minute = before.flatMap { Int($0.drop { !$0.isNumber }.prefix { $0.isNumber }) } ?? 0
        XCTAssertGreaterThanOrEqual(minute, 5, "it started at 5:12 and is at \(before ?? "nothing")")
        sleep(3)
        XCTAssertNotEqual(before, scrubber.value as? String, "it must go on playing")
    }

    func testRemovingFromAPlaylist() {
        launch()
        tab("قوائم التشغيل")
        XCTAssert(row("قبل النوم").waitForExistence(timeout: 20))
        row("قبل النوم").tap()
        app.buttons["تعديل"].firstMatch.tap()
        row("الفصل الثاني").tap()
        row("مقابلة عن العمل الحر").tap()
        expectTitle("ملفان"); sleep(1)
        picture("46-playlist")
        app.buttons["removeChosen"].firstMatch.tap()
        expectTitle("قبل النوم")
        XCTAssert(row("الفصل الثاني").waitForNonExistence(timeout: 8))
        XCTAssert(row("02 طبقات النموذج المرجعي").exists)
        tab("مكتبتي")
        XCTAssert(row("مقابلة عن العمل الحر").waitForExistence(timeout: 8), "the file itself stays")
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
