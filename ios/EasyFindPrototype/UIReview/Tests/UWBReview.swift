import XCTest

final class UWBReview: XCTestCase {
  func testFindDeviceWithoutTag() {
    continueAfterFailure = false
    let app = XCUIApplication(bundleIdentifier: "com.easyfind.companion")
    app.launch()
    let devices = app.buttons["设备标签"]
    XCTAssertTrue(devices.waitForExistence(timeout: 10))
    devices.tap()
    let find = app.buttons["查找设备"]
    XCTAssertTrue(find.waitForExistence(timeout: 5))
    find.tap()
    let bar = app.navigationBars["查找设备"]
    XCTAssertTrue(bar.waitForExistence(timeout: 5))
    let readouts = app.scrollViews.firstMatch.descendants(matching: .any)
    for hint in ["跟随箭头方向前进", "请缓慢移动手机以获取方向"] {
      XCTAssertFalse(readouts.matching(NSPredicate(format: "label CONTAINS %@", hint)).firstMatch.exists)
    }
    let distance = NSPredicate(format: "label MATCHES %@", ".*[0-9]\\s*米.*")
    XCTAssertFalse(readouts.matching(distance).firstMatch.exists)
    let sound = app.buttons["设备发声"]
    XCTAssertTrue(sound.exists)
    XCTAssertFalse(sound.isEnabled)
    let controls = app.scrollViews.firstMatch.buttons
    XCTAssertTrue(controls["重新扫描"].exists)
    XCTAssertEqual(controls.count, 2, "无标签时只有发声与重新扫描两个按钮")
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "UWB-no-tag"
    shot.lifetime = .keepAlways
    add(shot)
    bar.buttons.firstMatch.tap()
    XCTAssertTrue(find.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["我的设备"].exists)
  }
}
