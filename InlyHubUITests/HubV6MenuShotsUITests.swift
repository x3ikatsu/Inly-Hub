import XCTest

/// Screenshot capture for the native menus (Ry, 14 Dec 2026). Debug launch flags only.
final class HubV6MenuShotsUITests: XCTestCase {
    let base = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyNoNotifPrompt", "YES", "-inlyNoFocusAsk", "YES"]

    @MainActor func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = base + extra
        app.launch()
        sleep(8)
        return app
    }

    @MainActor func snap(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    @MainActor func testSendMenuKeyboardUp() {
        let app = launch(["-inlyOpen", "home", "-inlyFeedV6", "typing"])
        let field = app.textFields.firstMatch
        if field.exists { field.tap() }
        sleep(2)
        let send = app.buttons["Send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        send.press(forDuration: 1.0)
        sleep(2)
        snap("05b-send-menu-kb")
    }

    @MainActor func testSendMenuKeyboardDown() {
        let app = launch(["-inlyOpen", "home", "-inlyFeedV6", "full"])
        let caption = app.buttons["Add a caption"].firstMatch
        if caption.exists { caption.tap(); sleep(2) }
        let send = app.buttons["Send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        send.press(forDuration: 1.0)
        sleep(2)
        snap("05c-send-menu")
    }

    @MainActor func testHoldHome() {
        let app = launch(["-inlyOpen", "home"])
        let icon = app.buttons["Inly"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 5), app.debugDescription)
        icon.press(forDuration: 1.0)
        sleep(2)
        snap("09-hold-home")
    }

    @MainActor func testHoldLuv() {
        let app = launch(["-inlyOpen", "luv"])
        let icon = app.buttons["LUV"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 5), app.debugDescription)
        icon.press(forDuration: 1.0)
        sleep(2)
        snap("10-hold-luv")
    }
}
