import XCTest

/// Drives the real app. Only the AI provider is fake, and the camera returns a drawn picture.
@MainActor
final class CalendrinoUITests: XCTestCase {
    private var app: XCUIApplication!
    private var server: FakeServer!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        server = try FakeServer()
        app.launchEnvironment["FAKE_SERVER"] = server.start()
        app.launchEnvironment["FAKE_PHOTO"] = try poster().path()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.resetAuthorizationStatus(for: .calendar)
    }

    override func tearDown() async throws {
        app.terminate()
        server.stop()
    }

    // MARK: Main paths

    func testPhotoToCalendar() {
        launch(key: "one")
        shot("home")
        app.buttons["Take Photo"].tap()
        XCTAssert(app.staticTexts["New Event"].firstMatch.waitForExistence(timeout: 10))
        let title = app.textFields.matching(NSPredicate(format: "value == 'Team Kickoff'")).firstMatch
        XCTAssert(title.waitForExistence(timeout: 10))
        shot("editor")
        // Correct the event before it is saved.
        title.tap()
        title.typeText(" 2")
        app.navigationBars.buttons["Add"].firstMatch.tap()
        XCTAssert(app.staticTexts["Event Added"].waitForExistence(timeout: 10))
        shot("added")
    }

    func testSeveralEvents() {
        launch(key: "many")
        app.buttons["Take Photo"].tap()
        XCTAssert(app.navigationBars["3 Events"].waitForExistence(timeout: 10))
        // One event through the editor.
        app.staticTexts["Dinner with Mia"].tap()
        let add = app.navigationBars.buttons["Add"].firstMatch
        XCTAssert(add.waitForExistence(timeout: 10))
        add.tap()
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
        XCTAssert(photo.waitForExistence(timeout: 20))
        photo.tap()
        XCTAssert(app.textFields.matching(NSPredicate(format: "value == 'Team Kickoff'")).firstMatch
            .waitForExistence(timeout: 15))
    }

    func testFiles() {
        launch(key: "one")
        app.buttons["Files"].tap()
        let file = app.cells.matching(NSPredicate(format: "label CONTAINS 'sample-event'")).firstMatch
        if !file.waitForExistence(timeout: 10) {
            app.buttons["Browse"].firstMatch.tap()
            app.staticTexts["On My iPhone"].firstMatch.tap()
        }
        XCTAssert(file.waitForExistence(timeout: 10))
        file.tap()
        XCTAssert(app.textFields.matching(NSPredicate(format: "value == 'Team Kickoff'")).firstMatch
            .waitForExistence(timeout: 15))
    }

    // MARK: States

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
        XCTAssert(app.buttons["Take Photo"].waitForExistence(timeout: 10))
        // The key is still there after a restart.
        app.terminate()
        app.launchEnvironment["KEEP_SETTINGS"] = "1"
        app.launch()
        XCTAssert(app.buttons["Take Photo"].waitForExistence(timeout: 10))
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
        app.launch()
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
