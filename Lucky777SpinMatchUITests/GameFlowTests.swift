import XCTest

final class GameFlowTests: XCTestCase {
    @MainActor
    func testStartupRecoversBeforeDelayedConfiguration() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["LUCKY777_UI_TEST_STARTUP"] = "recovery"
        let startedAt = Date()
        app.launch()

        let loading = app.staticTexts["Loading game resources…"]
        let failed = app.staticTexts["Connection Failed"]
        let website = app.webViews["web-portal-page"]
        XCTAssertTrue(loading.waitForExistence(timeout: 5))
        XCTAssertTrue(failed.waitForExistence(timeout: 75))
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(startedAt), 59)
        XCTAssertTrue(app.buttons["Retry"].exists)
        XCTAssertTrue(app.buttons["Open Settings"].exists)

        XCTAssertTrue(failed.waitForNonExistence(timeout: 12))
        XCTAssertTrue(loading.exists)
        XCTAssertFalse(website.exists)
        XCTAssertTrue(loading.waitForNonExistence(timeout: 40))
        XCTAssertTrue(website.staticTexts["Ribbon Blush"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testStartupShowsConfigurationErrorWhenConnected() {
        let app = XCUIApplication()
        app.launchEnvironment["LUCKY777_UI_TEST_STARTUP"] = "configurationFailure"
        app.launch()

        XCTAssertTrue(app.staticTexts["Configuration Load Failed"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Connection Failed"].exists)
    }

    @MainActor
    func testStartupOpensConfiguredNativeGameWithoutWebsite() {
        let app = XCUIApplication()
        app.launchEnvironment["LUCKY777_UI_TEST_STARTUP"] = "native"
        app.launch()

        XCTAssertTrue(app.buttons["machine-fruit"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.webViews["web-portal-page"].exists)
        XCTAssertFalse(app.staticTexts["Loading game resources…"].exists)
    }

    @MainActor
    func testStartupUsesLastValidConfigurationAfterServerFailureOrOfflineLaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["LUCKY777_UI_TEST_CACHE"] = UUID().uuidString
        app.launchEnvironment["LUCKY777_UI_TEST_STARTUP"] = "native"
        app.launch()
        XCTAssertTrue(app.buttons["machine-fruit"].waitForExistence(timeout: 5))

        for scenario in ["configurationFailure", "offline"] {
            app.terminate()
            app.launchEnvironment["LUCKY777_UI_TEST_STARTUP"] = scenario
            app.launch()
            XCTAssertTrue(app.buttons["machine-fruit"].waitForExistence(timeout: 5), scenario)
            XCTAssertFalse(app.staticTexts["Configuration Load Failed"].exists)
            XCTAssertFalse(app.staticTexts["Connection Failed"].exists)
        }
    }

    @MainActor
    func testDebugStartupUsesReleaseWhenDebugEntryIsInvalid() {
        let app = XCUIApplication()
        app.launchEnvironment["LUCKY777_UI_TEST_STARTUP"] = "releaseFallback"
        app.launch()
        XCTAssertTrue(app.buttons["machine-fruit"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Configuration Load Failed"].exists)
    }

    @MainActor
    func testConfiguredBridgePassesNativeScan() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-verify-lucky777-bridge")
        app.launch()
        let website = app.webViews["web-portal-page"]
        XCTAssertTrue(website.waitForExistence(timeout: 45))
        declineTrackingIfAsked()
        XCTAssertTrue(website.staticTexts["window.jsbridge"].waitForExistence(timeout: 20))
        XCTAssertTrue(website.staticTexts["已注入"].exists)
        XCTAssertGreaterThanOrEqual(website.staticTexts.matching(identifier: "签名通过").count, 5)
        XCTAssertTrue(website.staticTexts["com.lucky777.shine"].firstMatch.exists)
        XCTAssertFalse(website.staticTexts["必填缺失"].exists)
        XCTAssertTrue(website.staticTexts["结果来自当前 App 的原生回执。参数通过表示有效样例被接受、无效样例被拒绝。"]
            .waitForExistence(timeout: 8))
        XCTAssertTrue(website.staticTexts["接入成功"].firstMatch.exists)
    }

    @MainActor
    func testConfiguredWebsiteOpensAtLaunchAndFromSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let website = app.webViews["web-portal-page"]
        enterConfiguredGame(app)

        let settings = openSettingsFromGame(app)

        let entry = app.buttons["settings-web-portal"]
        reveal(entry, in: app)
        entry.tap()

        let done = app.buttons["web-portal-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        XCTAssertTrue(website.waitForExistence(timeout: 30))

        done.tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSettingsLegalPages() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        enterConfiguredGame(app)

        let settings = openSettingsFromGame(app)

        for (id, title, section) in [
            ("privacy-policy", "Privacy Policy", "Sharing and customization requests"),
            ("terms-of-use", "Terms of Use", "About Lucky 777"),
        ] {
            let entry = app.buttons["settings-\(id)"]
            reveal(entry, in: app)
            entry.tap()

            let page = app.webViews["legal-web-page"]
            XCTAssertTrue(page.staticTexts[title].waitForExistence(timeout: 25))
            XCTAssertTrue(page.staticTexts[section].exists)

            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = title
            screenshot.lifetime = .keepAlways
            add(screenshot)

            app.buttons["Back to Settings"].tap()
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
        }
        app.buttons["Done"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
    }

    @MainActor
    private func enterConfiguredGame(_ app: XCUIApplication) {
        let website = app.webViews["web-portal-page"]
        XCTAssertTrue(website.waitForExistence(timeout: 45))
        declineTrackingIfAsked()
        let start = app.buttons["startup-start-game"]
        if start.exists {
            start.tap()
        } else {
            runInWebConsole("window.jsbridge.exitApp()", in: website)
        }
        XCTAssertTrue(website.waitForNonExistence(timeout: 8))
    }

    @MainActor
    @discardableResult
    private func openSettingsFromGame(_ app: XCUIApplication) -> XCUIElement {
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        let audio = app.staticTexts["Audio & Feedback"]
        settings.tap()
        if !audio.waitForExistence(timeout: 2) {
            settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(audio.waitForExistence(timeout: 5))
        return settings
    }

    @MainActor
    private func declineTrackingIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let decline = springboard.buttons.matching(NSPredicate(format: "label IN %@",
            ["Ask App Not to Track", "要求 App 不跟踪"])).firstMatch
        if decline.waitForExistence(timeout: 3) { decline.tap() }
    }

    @MainActor
    private func runInWebConsole(_ script: String, in website: XCUIElement) {
        let console = website.staticTexts["vConsole"].firstMatch
        XCTAssertTrue(console.waitForExistence(timeout: 12))
        console.tap()
        let command = website.textViews.matching(NSPredicate(format: "placeholderValue == %@", "command...")).firstMatch
        XCTAssertTrue(command.waitForExistence(timeout: 5))
        command.tap()
        if script.hasSuffix(")") {
            let prefix = String(script.dropLast())
            command.typeText(prefix)
            if command.value as? String == prefix { command.typeText(")") }
        } else {
            command.typeText(script)
        }
        XCTAssertEqual(command.value as? String, script)
        website.buttons["OK"].tap()
    }

    @MainActor
    func testFreshStartsAndExplicitSave() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["LUCKY777_UI_TEST_SUITE"] = "com.lucky777.uitest.\(UUID().uuidString)"
        app.launch()
        let fruit = app.buttons["machine-fruit"]
        let reels = app.buttons["machine-reels"]
        let snake = app.buttons["machine-snake"]
        let spin = app.buttons["spin"]
        let progress = app.staticTexts["bead-progress"]
        let back = app.buttons["Back"]
        let home = app.buttons["tab-tab_icon_home"]
        let designs = app.buttons["tab-tab_icon_my_designs"]
        let result = app.descendants(matching: .any)["result-bracelet"].firstMatch

        reveal(fruit, in: app)
        fruit.tap()
        let ready = app.buttons["Ready to Spin"]
        XCTAssertTrue(ready.waitForExistence(timeout: 5))
        ready.tap()
        spin.tap()
        waitFor(3, progress: progress)
        back.tap()
        XCTAssertFalse(app.buttons["Resume Spin"].exists)
        XCTAssertTrue(app.buttons["quick-play"].exists)

        app.buttons["tab-tab_icon_themes"].tap()
        let pink = app.buttons["cord-rosePink"]
        reveal(pink, in: app)
        pink.tap()
        home.tap()

        reveal(reels, in: app)
        reels.tap()
        waitFor(0, progress: progress)
        spin.tap()
        waitFor(3, progress: progress)
        app.terminate()
        app.launch()

        reveal(reels, in: app)
        reels.tap()
        waitFor(0, progress: progress)
        back.tap()
        app.buttons["quick-play"].tap()
        waitFor(0, progress: progress)
        XCTAssertEqual(app.otherElements["Bracelet example"].value as? String, "Rose Pink cord")
        finish(app, spin: spin, progress: progress, result: result)

        let savedDesigns = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "design-SS-"))
        let layout = app.buttons["bracelet-layout"]
        reveal(layout, in: app)
        layout.tap()
        app.buttons["Repeat"].tap()
        let choice = try XCTUnwrap(result.value as? String)
        let save = app.buttons["save-design"]
        reveal(save, in: app)
        save.tap()
        XCTAssertTrue(app.staticTexts["Saved to My Designs"].exists)
        XCTAssertTrue(save.label.contains("Rename"))
        back.tap()

        reveal(reels, in: app)
        reels.tap()
        finish(app, spin: spin, progress: progress, result: result, bonus: true)
        back.tap()

        reveal(snake, in: app)
        snake.tap()
        finish(app, spin: spin, progress: progress, result: result)
        let replay = app.buttons["Make Another Bracelet"]
        reveal(replay, in: app)
        replay.tap()
        waitFor(0, progress: progress)
        back.tap()

        app.terminate()
        app.launch()
        designs.tap()
        XCTAssertEqual(savedDesigns.count, 1)
        savedDesigns.firstMatch.tap()
        XCTAssertEqual(result.value as? String, choice)
        XCTAssertTrue(save.label.contains("Rename"))
        let savePhotos = app.buttons["save-views-to-photos"]
        reveal(savePhotos, in: app)
        savePhotos.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowPhotos = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "OK", "允许", "好"])).firstMatch
        if allowPhotos.waitForExistence(timeout: 5) { allowPhotos.tap() }
        let photoSuccess = app.descendants(matching: .any)["photos-save-success"].firstMatch
        XCTAssertTrue(photoSuccess.waitForExistence(timeout: 10))
    }

    @MainActor
    func testMakeItRealValidatesAndPersistsAnUnsavedBracelet() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["LUCKY777_UI_TEST_SUITE"] = "com.lucky777.uitest.\(UUID().uuidString)"
        app.launch()

        let fruit = app.buttons["machine-fruit"]
        reveal(fruit, in: app)
        fruit.tap()
        let ready = app.buttons["Ready to Spin"]
        XCTAssertTrue(ready.waitForExistence(timeout: 8))
        ready.tap()
        finish(app, spin: app.buttons["spin"], progress: app.staticTexts["bead-progress"],
               result: app.descendants(matching: .any)["result-bracelet"].firstMatch)

        let makeItReal = app.buttons["Make It Real"]
        reveal(makeItReal, in: app)
        makeItReal.tap()

        let submit = app.buttons["customization-submit"]
        let email = app.textFields["customization-email"]
        let error = app.descendants(matching: .any)["customization-email-error"].firstMatch
        let receipt = app.staticTexts["customization-reference"]

        reveal(submit, in: app)
        submit.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(error.label.contains("Enter your email address"))
        XCTAssertFalse(receipt.exists)

        email.typeText("alex@example..com\n")
        reveal(submit, in: app)
        submit.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(error.label.contains("Enter a valid email address"))
        XCTAssertFalse(receipt.exists)

        email.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "alex@example..com".count))
        email.typeText("alex+bracelet@example.com\n")
        let name = app.textFields["customization-name"]
        for _ in 0..<4 where !name.isHittable { app.swipeDown() }
        XCTAssertTrue(name.isHittable)
        name.tap()
        name.typeText("Alex\n")
        reveal(submit, in: app)
        submit.tap()
        let addressError = app.descendants(matching: .any)["customization-shipping-address-error"].firstMatch
        XCTAssertTrue(addressError.waitForExistence(timeout: 5))
        XCTAssertTrue(addressError.label.contains("Enter a shipping address"))
        XCTAssertFalse(receipt.exists)

        let address = app.descendants(matching: .any)["customization-shipping-address"].firstMatch
        reveal(address, in: app)
        address.tap()
        address.typeText("123 Market St, Apt 4B\nSan Francisco, CA 94105\nUnited States")

        reveal(submit, in: app)
        submit.tap()
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        let reference = receipt.label
        XCTAssertTrue(reference.hasPrefix("MR-"))
        XCTAssertFalse(submit.exists)

        app.terminate()
        app.launch()
        app.buttons["tab-tab_icon_my_designs"].tap()
        XCTAssertTrue(app.staticTexts["Your jewelry box is empty"].exists)
        app.buttons["Customization Requests"].tap()
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "customization-reference").count, 1)
        XCTAssertEqual(receipt.label, reference)
        XCTAssertTrue(app.staticTexts["customization-design"].label.contains("21 beads"))
        XCTAssertTrue(app.images["customization-image"].exists)
        for (id, value) in [
            ("customization-saved-name", "Alex"),
            ("customization-saved-email", "alex+bracelet@example.com"),
            ("customization-saved-shipping-address", "123 Market St, Apt 4B\nSan Francisco, CA 94105\nUnited States"),
        ] {
            let field = app.descendants(matching: .any)[id].firstMatch
            reveal(field, in: app)
            XCTAssertTrue(field.label.contains(value) || field.value as? String == value, "\(field)")
        }
    }

    @MainActor
    func testCordRowAndMixOnAvailableScreen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["LUCKY777_UI_TEST_SUITE"] = "com.lucky777.uitest.\(UUID().uuidString)"
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        }
        app.launch()
        let themes = app.buttons["tab-tab_icon_themes"]
        XCTAssertTrue(themes.waitForExistence(timeout: 8))
        themes.tap()
        let crystalTheme = app.buttons["theme-crystal"]
        if !crystalTheme.waitForExistence(timeout: 2) { themes.tap() }
        XCTAssertTrue(crystalTheme.waitForExistence(timeout: 5))
        XCTAssertTrue(crystalTheme.isSelected)
        let sweet = app.buttons["theme-sweet"]
        reveal(sweet, in: app)
        sweet.tap()
        let fruitTheme = app.buttons["theme-fruit"]
        reveal(fruitTheme, in: app)
        XCTAssertTrue(fruitTheme.isSelected)
        fruitTheme.tap()
        let gold = app.buttons["cord-gold"]
        reveal(gold, in: app)
        let row = app.scrollViews["bracelet-cord-options"]
        XCTAssertTrue(row.exists)
        let black = app.buttons["cord-black"]
        let rowHeight = row.frame.height
        for _ in 0..<4 where !black.isHittable { row.swipeLeft() }
        XCTAssertTrue(black.isHittable)
        XCTAssertEqual(row.frame.height, rowHeight, accuracy: 1)
        black.tap()
        XCTAssertTrue(black.isSelected)

        app.buttons["tab-tab_icon_mix_and_match"].tap()
        let crystal = app.sliders["Crystal Dream weight"]
        let pink = app.sliders["Sweet Pink weight"]
        XCTAssertEqual(crystal.value as? String, "50 percent draw chance")
        XCTAssertEqual(pink.value as? String, "50 percent draw chance")
        crystal.adjust(toNormalizedSliderPosition: 0)
        XCTAssertEqual(pink.value as? String, "100 percent draw chance")
        pink.adjust(toNormalizedSliderPosition: 0)
        XCTAssertEqual(crystal.value as? String, "50 percent draw chance")
        XCTAssertEqual(pink.value as? String, "50 percent draw chance")
        let save = app.buttons["Save Mix & Layout"]
        reveal(save, in: app)
        save.tap()

        let fruit = app.buttons["machine-fruit"]
        reveal(fruit, in: app)
        fruit.tap()
        let ready = app.buttons["Ready to Spin"]
        XCTAssertTrue(ready.waitForExistence(timeout: 8))
        ready.tap()
        XCTAssertEqual(app.otherElements["Bracelet example"].value as? String, "Black cord")
        let spin = app.buttons["spin"]
        XCTAssertTrue(spin.isHittable)
        spin.tap()
        waitFor(3, progress: app.staticTexts["bead-progress"])
    }

    @MainActor
    private func finish(_ app: XCUIApplication, spin: XCUIElement, progress: XCUIElement, result: XCUIElement, bonus: Bool = false) {
        for round in 1...6 {
            spin.tap()
            waitFor(round * 3, progress: progress)
            if bonus && round == 3 {
                let option = app.buttons["bonus-bead-0"]
                XCTAssertTrue(option.waitForExistence(timeout: 8))
                option.tap()
                XCTAssertTrue(progress.label.contains("9 / 21"))
            }
        }
        spin.tap()
        let close = app.buttons["close-secret-edition"]
        let done = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            close.exists || result.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 12), .completed)
        if close.exists { close.tap() }
        XCTAssertTrue(result.label.contains("21 beads"))
    }

    @MainActor
    private func waitFor(_ expected: Int, progress: XCUIElement) {
        let picked = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "\(expected) / 21"), object: progress)
        XCTAssertEqual(XCTWaiter.wait(for: [picked], timeout: 8), .completed)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }
}
