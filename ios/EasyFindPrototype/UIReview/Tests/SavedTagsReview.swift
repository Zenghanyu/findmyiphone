import XCTest

final class SavedTagsReview: XCTestCase {
  private let app = XCUIApplication(bundleIdentifier: "com.easyfind.companion")
  private var rows: XCUIElementQuery { app.buttons.matching(identifier: "saved-tag-row") }
  private var tagsTab: XCUIElement { app.buttons["标签标签"] }

  override func setUpWithError() throws {
    continueAfterFailure = false
    // Only run against an explicitly provisioned, disposable simulator.
    try XCTSkipUnless(ProcessInfo.processInfo.environment["EASYFIND_TAG_HISTORY_REVIEW"] == "1")
    app.launchArguments = ["-uiMock", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    app.launch()
    XCTAssertTrue(app.buttons["设备标签"].waitForExistence(timeout: 10))
  }

  private func screenshot(_ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  private func goBack() {
    let back = app.navigationBars.buttons["BackButton"]
    XCTAssertTrue(back.waitForExistence(timeout: 5))
    back.tap()
  }

  // Start with empty history in the isolated app container.
  func testEmptyAndNavigation() {
    let tabs = [app.buttons["设备标签"], app.buttons["墨水屏标签"], app.buttons["提醒标签"], tagsTab]
    for (tab, title) in zip(tabs, ["设备", "显示", "提醒", "标签"]) {
      XCTAssertTrue(tab.isHittable, title)
      XCTAssertEqual(tab.label, title)
    }
    for (left, right) in zip(tabs, tabs.dropFirst()) {
      XCTAssertLessThan(left.frame.midX, right.frame.midX)
    }

    tabs[0].tap()
    XCTAssertTrue(app.staticTexts["我的设备"].waitForExistence(timeout: 5))
    tabs[1].tap()
    XCTAssertTrue(app.buttons["上传到墨水屏"].waitForExistence(timeout: 5))
    tabs[2].tap()
    XCTAssertTrue(app.buttons["新增提醒"].waitForExistence(timeout: 5))
    tagsTab.tap()

    let connect = app.buttons["saved-tags-connect"]
    let plus = app.navigationBars.buttons["saved-tags-add"]
    XCTAssertTrue(connect.waitForExistence(timeout: 5))
    XCTAssertTrue(app.navigationBars["我的标签"].exists)
    XCTAssertTrue(app.staticTexts["还没有标签"].exists)
    XCTAssertEqual(rows.count, 0)
    screenshot("标签－空清单")
    for entry in [connect, plus] {
      XCTAssertTrue(entry.isHittable)
      entry.tap()
      XCTAssertTrue(app.navigationBars["查找设备"].waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["重新扫描"].exists)
      XCTAssertFalse(app.staticTexts["saved-tag-target-hint"].exists)
      goBack()
      XCTAssertTrue(connect.waitForExistence(timeout: 5))
      XCTAssertEqual(rows.count, 0)
    }
  }

  // Run on the isolated two-record fixture, with the newer tag on the home card.
  func testDetailAliasAndAppearance() {
    tagsTab.tap()
    rows.element(boundBy: 0).tap()
    let rename = app.buttons["tag-rename"]
    if !rename.isHittable { app.scrollViews.firstMatch.swipeUp() }
    rename.tap()
    let field = app.textFields["tag-name-field"]
    XCTAssertTrue(field.waitForExistence(timeout: 4))
    field.tap()
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
    XCTAssertFalse(app.buttons["tag-name-save"].isEnabled)
    app.buttons["tag-name-cancel"].tap()
    XCTAssertTrue(app.staticTexts["钥匙环"].exists)
    rename.tap()
    field.tap()
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
    field.typeText("My Wallet")
    XCTAssertTrue(app.buttons["tag-name-save"].isEnabled)
    app.buttons["tag-name-save"].tap()
    XCTAssertTrue(app.staticTexts["My Wallet"].waitForExistence(timeout: 5))
    goBack()
    XCTAssertTrue(rows.element(boundBy: 0).label.contains("My Wallet"))
    app.buttons["设备标签"].tap()
    XCTAssertTrue(app.staticTexts["My Wallet"].exists)
    app.terminate(); app.launch()
    XCTAssertTrue(app.staticTexts["My Wallet"].waitForExistence(timeout: 6))
    tagsTab.tap(); rows.element(boundBy: 0).tap()
    XCTAssertTrue(app.buttons["saved-tag-find"].waitForExistence(timeout: 4))
    let remove = app.buttons["saved-tag-forget"]
    if !remove.isHittable { app.scrollViews.firstMatch.swipeUp() }
    remove.tap(); app.alerts.buttons["取消"].tap()
    XCTAssertTrue(app.staticTexts["My Wallet"].exists)
  }

  func testLinkAlertConsent() {
    tagsTab.tap(); rows.element(boundBy: 1).tap()
    let toggle = app.switches["saved-tag-link-alert"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 5))
    XCTAssertEqual(toggle.value as? String, "0")
    toggle.tap()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let deny = springboard.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["不允许", "Don’t Allow", "Don't Allow"])).firstMatch
    XCTAssertTrue(deny.waitForExistence(timeout: 8))
    deny.tap()
    XCTAssertTrue(app.buttons["saved-tag-notification-settings"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["saved-tag-notification-permission"].label.contains("无法发送"))
    XCTAssertEqual(toggle.value as? String, "1", "本机选择与系统能否送达是不同状态")
    goBack(); rows.element(boundBy: 0).tap()
    XCTAssertEqual(toggle.value as? String, "0")
    goBack(); rows.element(boundBy: 1).tap()
    toggle.tap()
    XCTAssertEqual(toggle.value as? String, "0")
  }

  // The harness sets app language, appearance and the fixture outside the app process.
  func testDetailScreenshot() {
    tagsTab.tap()
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
    rows.element(boundBy: 0).tap()
    XCTAssertTrue(app.buttons["tag-detail-sound"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["我的卡包"].exists)
    XCTAssertTrue(app.staticTexts["tag-firmware-support"].exists)
    screenshot("detail-overview")
  }

  // Seed these two records externally before launch; 钥匙环 has the later connection.
  func testSavedAndTargetedFinding() {
    let newest = "钥匙环"
    let target = "行李牌"  // Deliberately open the second row, not the default/most recent tag.
    app.buttons["设备标签"].tap()
    XCTAssertTrue(app.staticTexts[newest].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["标签未连接"].exists)
    let snapshot = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "上次电量：64% · ")).firstMatch
    XCTAssertTrue(snapshot.exists, "首页应显示最近标签自己的带时间快照，而非另一个标签的电量")
    tagsTab.tap()
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
    XCTAssertEqual(rows.count, 2)
    for (index, name) in [newest, target].enumerated() {
      let row = rows.element(boundBy: index)
      XCTAssertTrue(row.label.contains(name), "第 \(index + 1) 行应为\(name)")
      let history = [row.label, row.value as? String ?? ""]
      XCTAssertTrue(history.contains { $0.contains("上次连接") }, "\(name)应显示上次连接时间")
    }
    screenshot("标签－最近连接排序")
    rows.element(boundBy: 1).tap()
    let find = app.buttons["saved-tag-find"]
    let forget = app.buttons["saved-tag-forget"]
    XCTAssertTrue(find.waitForExistence(timeout: 5))
    XCTAssertTrue(app.navigationBars["标签详情"].exists)
    let detail = app.descendants(matching: .any)
    XCTAssertTrue(detail.matching(NSPredicate(format: "label CONTAINS %@", target)).firstMatch.exists)
    XCTAssertTrue(detail.matching(NSPredicate(format: "label CONTAINS %@", "上次连接")).firstMatch.exists)
    XCTAssertTrue(forget.exists)
    screenshot("标签－行李牌详情")
    let play = app.buttons["tag-detail-sound"]
    XCTAssertTrue(play.isEnabled)
    play.tap()
    let feedback = app.staticTexts["tag-sound-status"]
    XCTAssertTrue(feedback.waitForExistence(timeout: 8))
    XCTAssertFalse(feedback.label.contains("已向此标签发送播放指令"))
    XCTAssertTrue(app.navigationBars["标签详情"].exists, "声音应是详情内的操作，不是第二次导航")
    find.tap()
    XCTAssertTrue(app.navigationBars[target].waitForExistence(timeout: 5))
    let hint = app.staticTexts["saved-tag-target-hint"]
    XCTAssertTrue(hint.waitForExistence(timeout: 5))
    XCTAssertEqual(hint.label, "仅查找此标签；如果未发现，请靠近标签后重新扫描。")
    let sound = app.buttons["设备发声"]
    XCTAssertTrue(sound.exists)
    XCTAssertFalse(sound.isEnabled)
    let rescan = app.buttons["重新扫描"]
    XCTAssertTrue(rescan.exists)
    XCTAssertTrue(rescan.isEnabled)
    screenshot("标签－定向查找无响应")
    goBack()
    XCTAssertTrue(forget.waitForExistence(timeout: 5))
    if !forget.isHittable { app.scrollViews.firstMatch.swipeUp() }
    forget.tap()
    let confirm = app.alerts.buttons["移除"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["取消"].exists)
    confirm.tap()
    assertOnlyTag(newest, not: target)

    app.terminate()
    app.launch()
    XCTAssertTrue(tagsTab.waitForExistence(timeout: 10))
    XCTAssertTrue(tagsTab.isSelected, "重启后恢复标签页")
    assertOnlyTag(newest, not: target)
  }

  private func assertOnlyTag(_ kept: String, not removed: String) {
    let keptRow = rows.matching(NSPredicate(format: "label CONTAINS %@", kept))
    XCTAssertTrue(keptRow.firstMatch.waitForExistence(timeout: 5))
    XCTAssertEqual(rows.count, 1)
    XCTAssertFalse(rows.matching(NSPredicate(format: "label CONTAINS %@", removed)).firstMatch.exists)
  }
}
