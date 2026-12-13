import XCTest

/// Walks the login and expenses flows against a running wanaka_bff and saves a
/// screenshot per step (to $SCREENSHOT_DIR when set, and as test attachments).
///
///     TEST_RUNNER_PF_SERVER_URL=http://localhost:4000/api TEST_RUNNER_PF_USER=… TEST_RUNNER_PF_PASSWORD=… \
///     TEST_RUNNER_SCREENSHOT_DIR=/tmp/shots xcodebuild test -scheme PersonalFinancial -destination 'platform=iOS Simulator,name=iPhone 17'
///
/// It creates expenses and deletes one; use a test account.
@MainActor
final class ScreensUITests: XCTestCase {
    private var app: XCUIApplication!
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var step = 0

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-PFResetState", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if let server = env["PF_SERVER_URL"] { app.launchArguments += ["-serverURL", server] }
        if ProcessInfo.processInfo.environment["PF_KEEP_APPEARANCE"] == nil { XCUIDevice.shared.appearance = .light }
        addUIInterruptionMonitor(withDescription: "Save Password") { [weak self] alert in
            for label in ["Not Now", "Never for This Website", "Not now"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                self?.passwordPromptHandled = true
                return true
            }
            return false
        }
        app.launch()
    }

    func testLoginAndExpensesFlows() throws {
        // --- Login
        let username = app.textFields["login.username"]
        XCTAssertTrue(username.waitForExistence(timeout: 15))
        shot("login")

        app.buttons["login.signIn"].tap()
        XCTAssertTrue(element(containing: "Enter your email or username").waitForExistence(timeout: 3))
        shot("login-validation")

        username.tap()
        username.typeText(env["PF_USER"] ?? "ana")
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText("wrong")
        app.buttons["login.signIn"].tap()
        XCTAssertTrue(element(containing: "Incorrect username or password").waitForExistence(timeout: 10))
        shot("login-error")

        password.tap()
        password.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + (env["PF_PASSWORD"] ?? "s"))
        app.buttons["login.signIn"].tap()

        // --- Overview & switch to Expenses
        XCTAssertTrue(app.buttons["account.menu"].waitForExistence(timeout: 15))
        dismissSavePasswordPrompt()
        shot("overview")
        openExpensesTab()

        // --- Expenses month
        let add = app.buttons["expenses.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        XCTAssertTrue(element(containing: "Spent so far").waitForExistence(timeout: 10))
        shot("expenses-month")

        // --- Add (quick entry)
        add.tap()
        let amount = app.textFields["editor.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        sleep(1)
        shot("add-expense-empty")
        amount.typeText("12.5")
        app.buttons["category.transportation"].tap()
        typeDescription("Uber to work")
        shot("add-expense-filled")
        app.buttons["editor.save"].tap()
        XCTAssertTrue(inList("Uber to work"))

        // validation in the sheet
        add.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.typeText("1.555")
        app.buttons["editor.save"].tap()
        XCTAssertTrue(element(containing: "Use at most 2 decimal places").waitForExistence(timeout: 3))
        shot("add-expense-validation")
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "30")
        app.buttons["editor.currency"].tap()
        app.buttons["EUR"].firstMatch.tap()
        app.buttons["category.entertainment"].tap()
        typeDescription("Cinema")
        app.buttons["editor.save"].tap()
        XCTAssertTrue(inList("Cinema"))
        sleep(1)
        shot("expenses-list")
        scrollToTop()
        sleep(1)
        shot("expenses-after-adding")

        // --- Edit
        XCTAssertTrue(inList("Uber to work"))
        element(containing: "Uber to work").firstMatch.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        sleep(1)
        shot("edit-expense")
        amount.tap()
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "15")
        app.buttons["editor.save"].tap()
        XCTAssertTrue(inList("$15.00"))

        // --- Swipe to delete
        XCTAssertTrue(inList("Cinema"))
        let cinema = element(containing: "Cinema").firstMatch
        cinema.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        sleep(1)
        shot("delete-confirm")
        app.buttons.matching(identifier: "Delete").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(element(containing: "Cinema").waitForNonExistence(timeout: 10))

        // --- Previous month, dark mode
        scrollToTop()
        app.buttons["Previous month"].tap()
        sleep(2)
        shot("previous-month")
        app.buttons["This month"].tap()
        sleep(1)
        XCUIDevice.shared.appearance = .dark
        sleep(1)
        shot("expenses-dark")
        XCUIDevice.shared.appearance = .light

        // --- Account menu, sign out
        app.buttons["account.menu"].tap()
        sleep(1)
        shot("account-menu")
        app.buttons["Sign out"].tap()
        XCTAssertTrue(app.textFields["login.username"].waitForExistence(timeout: 10))
    }

    /// Signed in, then the server becomes unreachable: the app opens offline with the
    /// last user, keeps a new expense on the device, and syncs it once the server is back.
    func testOfflineEntryThenSync() throws {
        signIn()
        app.terminate()

        // "offline": nothing listens on this port
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-serverURL", "http://localhost:4099/api"]
        app.launch()
        XCTAssertTrue(app.buttons["account.menu"].waitForExistence(timeout: 20))
        openExpensesTab()
        XCTAssertTrue(element(containing: "You’re offline").waitForExistence(timeout: 10))
        shot("offline-month")

        app.buttons["expenses.add"].tap()
        let amount = app.textFields["editor.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.typeText("6.4")
        app.buttons["category.dining"].tap()
        typeDescription("Subway coffee")
        app.buttons["editor.save"].tap()
        XCTAssertTrue(element(containing: "Saved on this iPhone").waitForExistence(timeout: 10))
        XCTAssertTrue(inList("Waiting to sync"))
        shot("offline-saved")
        app.terminate()

        // back online: the cookie session is restored and the outbox is sent
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-serverURL", env["PF_SERVER_URL"] ?? "http://localhost:4000/api"]
        app.launch()
        XCTAssertTrue(app.buttons["account.menu"].waitForExistence(timeout: 20))
        openExpensesTab()
        XCTAssertTrue(app.buttons["expenses.add"].waitForExistence(timeout: 20))
        XCTAssertTrue(inList("Subway coffee", timeout: 20))
        XCTAssertTrue(element(containing: "Waiting to sync").waitForNonExistence(timeout: 15))
        sleep(1)
        shot("online-synced")
    }

    /// Long-press the Home Screen icon → "Add expense" opens the add sheet.
    func testHomeScreenQuickAction() throws {
        signIn()
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons["Expenses"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        icon.press(forDuration: 1.5)
        let action = springboard.buttons["Add expense"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        shot("quick-action-menu")
        action.tap()
        XCTAssertTrue(app.textFields["editor.amount"].waitForExistence(timeout: 10))
        sleep(1)
        shot("quick-action-opened")
    }

    /// The description sits under the keyboard and the Add button: scroll the sheet
    /// first, as a user would.
    private func typeDescription(_ text: String) {
        let field = app.textFields["editor.description"]
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        if !field.isHittable { app.scrollViews.firstMatch.swipeUp() }
        field.tap()
        field.typeText(text)
    }

    /// Rows of a List exist only near the screen: scroll down until the text shows up.
    private func inList(_ text: String, timeout: TimeInterval = 10) -> Bool {
        let target = element(containing: text)
        if target.waitForExistence(timeout: timeout / 2) && target.isHittable { return true }
        for _ in 0..<10 {
            app.swipeUp(velocity: .slow)
            if target.exists && target.isHittable { return true }
        }
        return target.waitForExistence(timeout: timeout / 2)
    }

    private func scrollToTop() {
        for _ in 0..<8 where !app.buttons["Previous month"].isHittable { app.swipeDown(velocity: .fast) }
    }

    private func signIn() {
        let username = app.textFields["login.username"]
        XCTAssertTrue(username.waitForExistence(timeout: 15))
        username.tap()
        username.typeText(env["PF_USER"] ?? "ana")
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText(env["PF_PASSWORD"] ?? "s")
        app.buttons["login.signIn"].tap()
        XCTAssertTrue(app.buttons["account.menu"].waitForExistence(timeout: 15))
        dismissSavePasswordPrompt()
        openExpensesTab()
        XCTAssertTrue(app.buttons["expenses.add"].waitForExistence(timeout: 15))
    }

    private func openExpensesTab() {
        let tab = app.tabBars.buttons["Expenses"]
        if tab.waitForExistence(timeout: 5) {
            tab.tap()
        } else if app.buttons["Expenses"].waitForExistence(timeout: 5) {
            app.buttons["Expenses"].tap()
        }
    }

    /// iOS offers to save the password after a sign-in (the fields are tagged
    /// username/password for AutoFill). The sheet belongs to a system process, so
    /// it's handled by an interruption monitor, which fires on the next interaction.
    private func dismissSavePasswordPrompt() {
        let candidates = [
            XCUIApplication(bundleIdentifier: "com.apple.springboard"),
            XCUIApplication(bundleIdentifier: "com.apple.Passwords"),
            XCUIApplication(bundleIdentifier: "com.apple.AuthenticationServicesCore.AuthenticationServicesAgent"),
        ]
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            for process in [app!] + candidates where process.buttons["Not Now"].exists {
                process.buttons["Not Now"].tap()
                return
            }
            app.swipeDown(velocity: .slow)     // an interaction lets the interruption monitor run
            usleep(500_000)
            if !element(containing: "Save Password").exists && passwordPromptHandled { return }
        }
    }

    private var passwordPromptHandled = false

    // MARK: - Helpers

    private func element(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func shot(_ name: String) {
        step += 1
        let file = String(format: "%02d-%@", step, name)
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = file
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = env["SCREENSHOT_DIR"] {
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file + ".png"))
        }
    }
}
