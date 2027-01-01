import XCTest

/// Drives the real app. Only the AI provider is fake, and the camera returns a drawn picture.
/// The long time limits are for new simulators, where the first system sheet opens slowly.
@MainActor
final class CalendrinoUITests: XCTestCase {
    private var app: XCUIApplication!
    private var server: FakeServer!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        server = try FakeServer()
        let address = server.start()
        app.launchEnvironment["FAKE_SERVER"] = address
        try address.write(toFile: "/tmp/calendrino-fake-server", atomically: true, encoding: .utf8)
        app.launchEnvironment["FAKE_PHOTO"] = try poster().path()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.resetAuthorizationStatus(for: .calendar)
    }

    override func tearDown() async throws {
        app.terminate()
        server.stop()
        try? FileManager.default.removeItem(atPath: "/tmp/calendrino-fake-server")
    }

    // MARK: Main paths

    func testPhotoToCalendar() {
        launch(key: "one")
        shot("home")
        app.buttons["Take Photo"].tap()
        let title = eventTitle("Team Kickoff")
        XCTAssert(title.waitForExistence(timeout: 60))
        shot("editor")
        // Correct the event before it is saved.
        let corrected = rename(title)
        saveEvent(in: app)
        XCTAssert(app.staticTexts["Event Added"].waitForExistence(timeout: 10))
        shot("added")
        XCTAssert(isInCalendar(corrected))
        shot("calendar")
    }

    func testSeveralEvents() {
        launch(key: "many")
        app.buttons["Take Photo"].tap()
        XCTAssert(app.navigationBars["3 Events"].waitForExistence(timeout: 10))
        // One event through the editor.
        app.staticTexts["Dinner with Mia"].tap()
        saveEvent(in: app)
        XCTAssert(app.images["Added"].waitForExistence(timeout: 10))
        shot("list")
        // The other two at once, which needs permission.
        app.buttons["Add All"].tap()
        allowCalendar()
        XCTAssert(app.staticTexts["3 Events Added"].waitForExistence(timeout: 10))
    }

    func testAddAllWithoutPermission() {
        launch(key: "many")
        app.buttons["Take Photo"].tap()
        XCTAssert(app.buttons["Add All"].waitForExistence(timeout: 10))
        app.buttons["Add All"].tap()
        springboardButton("Don’t Allow").tap()
        XCTAssert(app.alerts["No Calendar Access"].waitForExistence(timeout: 10))
        app.alerts.buttons["Cancel"].tap()
        app.buttons["Close"].tap()
        XCTAssert(app.staticTexts["New Event"].waitForExistence(timeout: 10))
    }

    func testPhotoLibrary() {
        launch(key: "one")
        app.buttons["Photos"].tap()
        let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch
        XCTAssert(photo.waitForExistence(timeout: 90))
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssert(eventTitle("Team Kickoff").waitForExistence(timeout: 60))
    }

    func testFiles() {
        launch(key: "one")
        app.buttons["Files"].tap()
        let file = app.cells.matching(NSPredicate(format: "label CONTAINS 'sample-event'")).firstMatch
        let browse = app.buttons["Browse"].firstMatch
        XCTAssert(browse.waitForExistence(timeout: 60))
        if !file.waitForExistence(timeout: 10) {
            browse.tap()
            app.staticTexts["On My iPhone"].firstMatch.tap()
        }
        XCTAssert(file.waitForExistence(timeout: 10))
        file.tap()
        XCTAssert(eventTitle("Team Kickoff").waitForExistence(timeout: 60))
    }

    func testShareFromPhotos() {
        // The first launch stores the key that the extension uses.
        launch(key: "one")
        app.terminate()
        let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
        photos.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        photos.launch()
        if photos.buttons["Continue"].waitForExistence(timeout: 5) { photos.buttons["Continue"].tap() }
        let share = photos.buttons["Share"].firstMatch
        // Photos can open with the photo of the last run.
        if !share.waitForExistence(timeout: 3) {
            let photo = photos.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch
            XCTAssert(photo.waitForExistence(timeout: 90))
            photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        // On its first launch, Photos can show its news late, on top of the photo.
        if !share.waitForExistence(timeout: 10), photos.buttons["Continue"].exists {
            photos.buttons["Continue"].tap()
            if !share.waitForExistence(timeout: 10) {
                photos.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch
                    .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
        }
        XCTAssert(share.waitForExistence(timeout: 10))
        share.tap()
        let target = photos.cells["Calendrino"].firstMatch
        XCTAssert(target.waitForExistence(timeout: 15))
        shot("share-sheet")
        target.tap()
        let title = photos.textFields.matching(NSPredicate(format: "value == 'Team Kickoff'")).firstMatch
        XCTAssert(title.waitForExistence(timeout: 60))
        shot("share-editor")
        let corrected = rename(title)
        saveEvent(in: photos)
        // The extension closes itself after the confirmation.
        XCTAssert(title.waitForNonExistence(timeout: 10))
        XCTAssert(share.waitForExistence(timeout: 10))
        XCTAssert(isInCalendar(corrected))
    }

    func testShareFromSafari() {
        launch(key: "text")
        app.terminate()
        XCUIDevice.shared.system.open(URL(string: app.launchEnvironment["FAKE_SERVER"]!)!)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssert(safari.staticTexts["Riverside Meadow"].waitForExistence(timeout: 20))
        // After an earlier test, Apple's Calendar asks for the location and then for notifications.
        let refuse = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Don’t Allow"].firstMatch
        while refuse.waitForExistence(timeout: 3) { refuse.tap() }
        if !safari.buttons["ShareButton"].exists { safari.buttons["More"].firstMatch.tap() }
        let share = safari.buttons.matching(
            NSPredicate(format: "identifier == 'ShareButton' OR label == 'Share'")
        ).firstMatch
        XCTAssert(share.waitForExistence(timeout: 10))
        share.tap()
        let target = safari.cells["Calendrino"].firstMatch
        XCTAssert(target.waitForExistence(timeout: 15))
        target.tap()
        XCTAssert(safari.textFields.matching(NSPredicate(format: "value == 'Team Kickoff'")).firstMatch
            .waitForExistence(timeout: 60))
    }

    // MARK: States

    /// Takes the screenshots for a visual check. For dark mode, first run
    /// `xcrun simctl ui booted appearance dark`.
    func testScreens() {
        launch(key: "one")
        shot("screen-home")
        app.buttons["Take Photo"].tap()
        XCTAssert(eventTitle("Team Kickoff").waitForExistence(timeout: 60))
        shot("screen-editor")
        app.terminate()
        launch(key: "many")
        app.buttons["Settings"].tap()
        XCTAssert(app.secureTextFields["API Key"].waitForExistence(timeout: 10))
        shot("screen-settings")
        app.buttons["Done"].tap()
        app.buttons["Take Photo"].tap()
        XCTAssert(app.navigationBars["3 Events"].waitForExistence(timeout: 10))
        shot("screen-list")
    }

    func testFirstLaunchAndKeychain() {
        launch(key: nil)
        XCTAssert(app.staticTexts["Add an AI Key"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Take Photo"].exists)
        shot("no-key")
        app.buttons["Add Key"].tap()
        let field = app.secureTextFields["API Key"]
        XCTAssert(field.waitForExistence(timeout: 10))
        shot("settings")
        field.tap()
        field.typeText("one")
        app.buttons["Done"].tap()
        XCTAssert(app.staticTexts["Choose a Model"].waitForExistence(timeout: 10))
        shot("no-model")
        app.buttons["Choose Model"].tap()
        openModels()
        let small = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Reader Small'")).firstMatch
        XCTAssert(small.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Writer'")).firstMatch.exists)
        shot("models")
        small.tap()
        XCTAssert(app.buttons["Model, example/reader-small"].waitForExistence(timeout: 10))
        shot("settings-with-model")
        app.buttons["Done"].tap()
        XCTAssert(app.buttons["Take Photo"].waitForExistence(timeout: 10))
        // The key and the model are still there after a restart.
        app.terminate()
        app.launchEnvironment["KEEP_SETTINGS"] = "1"
        app.launch()
        XCTAssert(app.buttons["Take Photo"].waitForExistence(timeout: 10))
    }

    func testTypedModelName() {
        launch(key: "one")
        app.buttons["Settings"].tap()
        openModels()
        let search = app.searchFields.firstMatch
        XCTAssert(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("my/model")
        app.buttons["Use “my/model”"].tap()
        XCTAssert(app.buttons["Model, my/model"].waitForExistence(timeout: 10))
    }

    func testWrongKeyThenFixed() {
        launch(key: "wrong")
        app.buttons["Take Photo"].tap()
        XCTAssert(app.staticTexts["Key Not Accepted"].waitForExistence(timeout: 10))
        shot("wrong-key")
        app.buttons["Open Settings"].tap()
        let field = app.secureTextFields["API Key"]
        XCTAssert(field.waitForExistence(timeout: 10))
        field.tap()
        // iOS clears a secure field when the user types into it again.
        field.typeText("none")
        app.buttons["Done"].tap()
        app.buttons["Try Again"].tap()
        XCTAssert(app.staticTexts["No Event Found"].waitForExistence(timeout: 10))
        shot("no-event")
    }

    func testNoConnection() {
        app.launchEnvironment["FAKE_SERVER"] = "http://127.0.0.1:9"
        launch(key: "one")
        app.buttons["Take Photo"].tap()
        XCTAssert(app.staticTexts["No Connection"].waitForExistence(timeout: 15))
        XCTAssert(app.buttons["Try Again"].exists)
        shot("no-connection")
    }

    func testCancelWhileReading() {
        launch(key: "slow")
        app.buttons["Take Photo"].tap()
        XCTAssert(app.buttons["Cancel"].waitForExistence(timeout: 10))
        shot("reading")
        app.buttons["Cancel"].tap()
        XCTAssert(app.buttons["Take Photo"].waitForExistence(timeout: 10))
    }

    func testLimitInGermanWithLargestText() {
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch(key: "limit")
        shot("large-text-home")
        app.buttons["Foto aufnehmen"].tap()
        XCTAssert(app.staticTexts["Limit erreicht"].waitForExistence(timeout: 10))
        shot("large-text-limit")
    }

    // MARK: Helpers

    private func launch(key: String?) {
        app.launchEnvironment["FAKE_KEY"] = key
        app.launchEnvironment["FAKE_MODEL"] = "example/reader-small"
        app.launch()
    }

    private func openModels() {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Model'")).firstMatch
        XCTAssert(row.waitForExistence(timeout: 10))
        row.tap()
    }

    private func eventTitle(_ title: String) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "value == %@", title)).firstMatch
    }

    /// Gives the event a unique title, so the calendar check cannot find an older one.
    private func rename(_ title: XCUIElement) -> String {
        let corrected = "Kickoff \(Int.random(in: 1000...9999))"
        title.tap()
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + corrected)
        return corrected
    }

    private func saveEvent(in app: XCUIApplication) {
        // A new simulator shows a hint over the keyboard once.
        if app.buttons["Continue"].exists { app.buttons["Continue"].tap() }
        // Apple's editor uses one of these two names for the same button.
        let add = app.buttons.matching(NSPredicate(format: "identifier IN {'add-button', 'done-button'}")).firstMatch
        XCTAssert(add.waitForExistence(timeout: 10))
        add.tap()
    }

    /// Opens Apple's Calendar on the day of the fake event and looks for it.
    private func isInCalendar(_ title: String) -> Bool {
        let day = DateComponents(calendar: .current, year: 2027, month: 3, day: 13, hour: 12).date!
        XCUIDevice.shared.system.open(URL(string: "calshow:\(Int(day.timeIntervalSinceReferenceDate))")!)
        let calendar = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        if calendar.buttons["Continue"].waitForExistence(timeout: 5) { calendar.buttons["Continue"].tap() }
        return calendar.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch.waitForExistence(timeout: 15)
    }

    private func allowCalendar() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons.matching(
            NSPredicate(format: "label IN {'Allow', 'OK', 'Add Events Only', 'Allow Add Events Only'}")
        ).firstMatch
        XCTAssert(allow.waitForExistence(timeout: 10))
        allow.tap()
    }

    private func springboardButton(_ label: String) -> XCUIElement {
        let button = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons[label]
        XCTAssert(button.waitForExistence(timeout: 10))
        return button
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A made-up poster, so the repository needs no photo.
    private func poster() throws -> URL {
        let size = CGSize(width: 900, height: 1200)
        let data = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.9) { context in
            UIColor(red: 0.96, green: 0.94, blue: 0.9, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            func draw(_ text: String, _ size: CGFloat, _ weight: UIFont.Weight, _ y: CGFloat) {
                (text as NSString).draw(at: CGPoint(x: 80, y: y), withAttributes: [
                    .font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: UIColor.black,
                ])
            }
            draw("Team\nKickoff", 150, .bold, 90)
            draw("Saturday, 13 March 2027", 52, .medium, 820)
            draw("14:30 – 15:30", 52, .medium, 890)
            draw("Berlin Office, Room 4B", 52, .medium, 1010)
        }
        let url = URL.temporaryDirectory.appending(path: "poster.jpg")
        try data.write(to: url)
        return url
    }
}
