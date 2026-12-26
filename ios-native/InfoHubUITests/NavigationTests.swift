import XCTest
import UIKit

final class NavigationTests: XCTestCase {
    func testSignedOutSyncShowsSystemAlertBeforeEmailLogin() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN"] = "success"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sina", "-native.syncEnabled", "NO"]
        app.launch()
        app.buttons["nav-2"].tap()
        app.buttons["settings-sync"].tap()
        let prompt = app.alerts["同步订阅"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertTrue(prompt.staticTexts["同步订阅"].exists)
        XCTAssertTrue(prompt.staticTexts["登录后可同步订阅与总览"].exists)
        let cancel = prompt.buttons["取消"]
        let login = prompt.buttons["前往登录"]
        waitUntilHittable(cancel)
        waitUntilHittable(login)
        XCTAssertTrue(prompt.frame.contains(CGPoint(x: app.frame.midX, y: app.frame.midY)))
        XCTAssertGreaterThanOrEqual(login.frame.height, 44)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 44)
        XCTAssertEqual(cancel.frame.midY, login.frame.midY, accuracy: 1)
        XCTAssertFalse(app.textFields["login-email"].exists)
        capture(app, "Sync-login-prompt")
        cancel.tap()
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.textFields["login-email"].exists)
        waitUntilHittable(app.buttons["settings-sync"])
        app.buttons["settings-sync"].tap()
        waitUntilHittable(login)
        login.tap()
        waitUntilHittable(app.textFields["login-email"])
        XCTAssertFalse(prompt.exists)
        capture(app, "Sync-email-login")
        app.buttons["login-close"].tap()
        waitUntilHittable(app.buttons["settings-sync"])
        XCTAssertFalse(prompt.exists)
    }

    func testEditProfileNameAndRestore() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS_RUN"] = UUID().uuidString
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN_STATE"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sina", "-native.syncEnabled", "NO"]
        app.launch()
        app.buttons["nav-2"].tap()
        if app.buttons["account-details-entry"].waitForExistence(timeout: 2) {
            app.buttons["account-details-entry"].tap()
            app.buttons["account-sign-out"].tap()
        }
        app.buttons["使用邮箱登录"].tap()
        let email = app.textFields["login-email"]
        waitUntilHittable(email)
        email.tap(); email.typeText("preview@example.invalid")
        app.buttons["login-consent"].tap(); app.buttons["login-send-code"].tap()
        let code = app.textFields["login-code-0"]
        waitUntilHittable(code)
        code.tap(); app.typeText("123456"); app.buttons["login-submit"].tap()
        let account = app.buttons["account-details-entry"]
        waitUntilHittable(account); account.tap()
        let name = app.textFields["profile-name"]
        waitUntilHittable(name)
        XCTAssertFalse(app.navigationBars["用户详情"].exists)
        XCTAssertEqual(app.buttons["profile-cancel"].label, "取消")
        XCTAssertEqual(app.buttons["profile-save"].label, "保存")
        XCTAssertTrue(app.buttons["profile-avatar-picker"].exists)
        capture(app, "Profile-editor-light")
        app.buttons["profile-avatar-picker"].tap()
        let photos = app.navigationBars["Photos"]
        XCTAssertTrue(photos.waitForExistence(timeout: 10))
        photos.buttons["Cancel"].tap()
        waitUntilHittable(name)
        XCTAssertFalse(app.buttons["profile-save"].isEnabled)
        name.tap()
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
        app.typeText("A")
        app.buttons["profile-save"].tap()
        XCTAssertTrue(app.staticTexts["profile-error"].waitForExistence(timeout: 5))
        name.tap(); app.typeText(XCUIKeyboardKey.delete.rawValue); app.typeText("Profile Tester")
        app.buttons["profile-save"].tap()
        XCTAssertTrue(app.staticTexts["Profile Tester"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["profile-name"].exists)
        app.terminate()
        app.launch()
        app.buttons["nav-2"].tap()
        XCTAssertTrue(app.staticTexts["Profile Tester"].waitForExistence(timeout: 5))
        app.buttons["account-details-entry"].tap()
        app.buttons["account-sign-out"].tap()
        XCTAssertTrue(app.buttons["使用邮箱登录"].waitForExistence(timeout: 5))
        app.terminate()
    }

    func testProfileCanSignOutWhenLoadingFails() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN_STATE"] = "1"
        app.launchEnvironment["INFOHUB_UI_TEST_PROFILE_LOAD_ERROR"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sina", "-native.syncEnabled", "NO"]
        app.launch()
        app.buttons["nav-2"].tap()
        let error = app.alerts["无法完成操作"]
        if error.waitForExistence(timeout: 3) { error.buttons["好"].tap() }
        if app.buttons["account-details-entry"].waitForExistence(timeout: 2) {
            app.buttons["account-details-entry"].tap()
            app.buttons["account-sign-out"].tap()
        }
        app.buttons["使用邮箱登录"].tap()
        let email = app.textFields["login-email"]
        waitUntilHittable(email)
        email.tap(); email.typeText("preview@example.invalid")
        app.buttons["login-consent"].tap(); app.buttons["login-send-code"].tap()
        let code = app.textFields["login-code-0"]
        waitUntilHittable(code)
        code.tap(); app.typeText("123456"); app.buttons["login-submit"].tap()
        if error.waitForExistence(timeout: 3) { error.buttons["好"].tap() }
        let account = app.buttons["account-details-entry"]
        waitUntilHittable(account); account.tap()
        XCTAssertTrue(app.staticTexts["用户资料暂不可用"].waitForExistence(timeout: 5))
        let retry = app.buttons["重新加载用户资料"]
        XCTAssertTrue(retry.exists)
        retry.tap()
        XCTAssertTrue(retry.isHittable)
        if error.exists { error.buttons["好"].tap() }
        app.buttons["account-sign-out"].tap()
        XCTAssertTrue(app.buttons["使用邮箱登录"].waitForExistence(timeout: 5))
    }

    func testExistingRSSFloatingSwitchKeepsReadingPosition() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-native.syncEnabled", "NO"]
        app.launch()
        let toggle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "rss-view-toggle-")).firstMatch
        guard toggle.waitForExistence(timeout: 10) else { throw XCTSkip("Requires a selected RSS channel") }
        let originalLabel = toggle.label
        let channel = String(toggle.identifier.dropFirst("rss-view-toggle-".count))
        let feed = app.scrollViews["feed-\(channel)"]
        let back = app.buttons["back-to-top-\(channel)"]
        let rowPrefix = originalLabel == "切换列表视图" ? "rss-card-\(channel)-" : "news-\(channel)-"
        let first = app.buttons["\(rowPrefix)0"].firstMatch
        waitUntilHittable(first)
        let initialTop = first.frame.minY
        defer {
            if toggle.exists && toggle.label != originalLabel { toggle.tap() }
        }
        XCTAssertGreaterThanOrEqual(toggle.frame.height, 44)
        XCTAssertGreaterThan(toggle.frame.minY, feed.frame.midY)
        for _ in 0..<4 where !back.exists { feed.swipeUp() }
        waitUntilHittable(back)
        XCTAssertLessThanOrEqual(back.frame.maxY + 4, toggle.frame.minY)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", rowPrefix)).allElementsBoundByIndex
        let visibleTop = app.buttons["channel-menu"].frame.maxY + 8
        let visible = rows.filter { $0.frame.maxY > visibleTop && $0.frame.minY < toggle.frame.minY }
            .sorted { $0.frame.minY < $1.frame.minY }
        let index = try XCTUnwrap(visible.first?.identifier.split(separator: "-").last)
        toggle.tap()
        let newPrefix = originalLabel == "切换列表视图" ? "news-\(channel)-" : "rss-card-\(channel)-"
        let retained = app.buttons["\(newPrefix)\(index)"].firstMatch
        XCTAssertTrue(retained.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(retained.frame.maxY, visibleTop)
        XCTAssertLessThan(retained.frame.minY, toggle.frame.minY)
        waitUntilHittable(back)
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        let topInNewView = app.buttons["\(newPrefix)0"].firstMatch
        let reachedTop = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            topInNewView.exists && abs(topInNewView.frame.minY - initialTop) <= 10
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [reachedTop], timeout: 10), .completed)
        toggle.tap()
        waitUntilHittable(first)
        XCTAssertEqual(first.frame.minY, initialTop, accuracy: 4, "Switching after returning to the top must not restore a stale item")
    }

    func testOverviewRSSHeadlinesAndImageCards() {
        let app = XCUIApplication()
        let run = UUID().uuidString
        let textFeed = "fixture-\(run)-feed-a"
        let imageFeed = "fixture-\(run)-feed-b"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "feed"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS_RUN"] = run
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for (appearance, size) in [("light", "small"), ("light", "system"), ("dark", "system")] {
            app.launchArguments = ["-native.selectedChannel", "featured", "-native.appearance", appearance,
                                   "-native.readingSize", size,
                                   "-native.overview.owner", run, "-native.syncEnabled", "NO"]
            app.launch()
            let header = app.buttons["featured-open-\(textFeed)"]
            let headline = app.buttons["featured-rss-\(textFeed)-0"]
            let nextHeadline = app.buttons["featured-rss-\(textFeed)-1"]
            let cover = app.buttons["featured-cover-\(imageFeed)-0"]
            let source = app.buttons["featured-source-\(imageFeed)-0"]
            waitUntilHittable(header)
            waitUntilHittable(headline)
            waitUntilHittable(nextHeadline)
            waitUntilHittable(cover)
            waitUntilHittable(source)
            XCTAssertFalse(app.buttons["featured-open-\(imageFeed)"].exists)
            XCTAssertFalse(app.buttons["featured-source-\(textFeed)-0"].exists)
            XCTAssertGreaterThanOrEqual(header.frame.height, 44)
            XCTAssertGreaterThanOrEqual(source.frame.height, 44)
            let rowHeight: CGFloat = size == "small" ? 36 : 40
            XCTAssertEqual(headline.frame.height, rowHeight, accuracy: 1)
            XCTAssertEqual(headline.frame.minY, header.frame.maxY, accuracy: 1)
            XCTAssertEqual(nextHeadline.frame.minY, headline.frame.maxY, accuracy: 1)
            XCTAssertEqual(nextHeadline.frame.height, rowHeight, accuracy: 1)
            let coverWidth: CGFloat = size == "small" ? 112 : 140
            XCTAssertEqual(cover.frame.width, coverWidth, accuracy: 1)
            XCTAssertEqual(cover.frame.height, coverWidth / 1.5, accuracy: 1)
            XCTAssertLessThan(cover.frame.maxX, source.frame.minX)
            capture(app, "Overview-RSS-\(appearance)-\(size)")

            if appearance == "light" && size == "system" {
                app.buttons["overview-edit"].tap()
                app.buttons["overview-toggle-preview"].tap()
                let preview = app.scrollViews["overview-preview"]
                XCTAssertTrue(preview.buttons["featured-rss-\(textFeed)-0"].waitForExistence(timeout: 5))
                XCTAssertTrue(preview.buttons["featured-cover-\(imageFeed)-0"].exists)
                capture(app, "Overview-RSS-preview")
                app.buttons["overview-cancel"].tap()
            }
            let article = appearance == "light" ? headline : cover
            waitUntilHittable(article)
            article.tap()
            XCTAssertTrue(app.buttons["reader-share"].waitForExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()
            let shortcut = appearance == "light" ? header : source
            waitUntilHittable(shortcut)
            shortcut.tap()
            let channel = appearance == "light" ? textFeed : imageFeed
            waitUntilHittable(app.buttons["rss-view-toggle-\(channel)"])
            XCTAssertTrue(app.buttons["tab-\(channel)"].isSelected)
            app.terminate()
        }
    }

    func testSmallReadingSizeUpdatesRSSAndPersistsAcrossLaunches() {
        let app = XCUIApplication()
        let run = UUID().uuidString
        let channel = "fixture-\(run)-feed-a"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "feed"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS_RUN"] = run
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.selectedChannel", channel, "-native.syncEnabled", "NO"]
        app.launch()
        let toggle = app.buttons["rss-view-toggle-\(channel)"]
        waitUntilHittable(toggle)
        app.buttons["nav-2"].tap()
        let sizes = app.buttons["reading-size-picker"]
        let themes = app.buttons["appearance-picker"]
        waitUntilHittable(sizes)
        let initialSize = sizes.value as? String
        let initialTheme = themes.value as? String
        defer {
            app.buttons["nav-2"].tap()
            if let initialSize { selectPreference(app, sizes, initialSize) }
            if let initialTheme { selectPreference(app, themes, initialTheme) }
            app.terminate()
        }
        selectPreference(app, sizes, "标准")
        selectPreference(app, themes, "浅色")
        app.buttons["nav-0"].tap()
        toggle.tap()
        let first = app.buttons["rss-card-\(channel)-0"]
        let second = app.buttons["rss-card-\(channel)-1"]
        waitUntilHittable(second)
        let standardStep = second.frame.minY - first.frame.minY
        app.buttons["nav-2"].tap()
        selectPreference(app, sizes, "小")
        selectPreference(app, themes, "深色")
        app.buttons["nav-0"].tap()
        waitUntilHittable(second)
        let smallStep = second.frame.minY - first.frame.minY
        XCTAssertLessThan(smallStep, standardStep)
        XCTAssertTrue(app.staticTexts["这是一段用于卡片视图的测试摘要。"].exists)
        capture(app, "RSS-small-card")
        app.terminate()
        app.launch()
        waitUntilHittable(second)
        XCTAssertEqual(second.frame.minY - first.frame.minY, smallStep, accuracy: 1)
        toggle.tap()
        let headline = app.buttons["news-\(channel)-0"]
        waitUntilHittable(headline)
        XCTAssertEqual(headline.frame.height, 44, accuracy: 1)
        app.buttons["nav-2"].tap()
        XCTAssertEqual(sizes.value as? String, "小")
        XCTAssertEqual(themes.value as? String, "深色")
        app.buttons["nav-0"].tap()
    }

    func testRSSListAndCardViewsPersistPerFeed() {
        let app = XCUIApplication()
        let run = UUID().uuidString
        let firstID = "fixture-\(run)-feed-a"
        let secondID = "fixture-\(run)-feed-b"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "feed"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS_RUN"] = run
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", firstID, "-native.syncEnabled", "NO"]
        app.launch()
        let toggle = app.buttons["rss-view-toggle-\(firstID)"]
        waitUntilHittable(toggle)
        let feed = app.scrollViews["feed-\(firstID)"]
        XCTAssertGreaterThan(toggle.frame.minY, feed.frame.midY, "The view switch should float near the bottom")
        XCTAssertGreaterThanOrEqual(toggle.frame.width, 44)
        XCTAssertGreaterThanOrEqual(toggle.frame.height, 44)
        assertAboveFooter(toggle, in: app, name: "RSS-view-toggle-light")
        let first = app.buttons["news-\(firstID)-0"]
        waitUntilHittable(first)
        XCTAssertLessThan(first.frame.height, 76, "RSS list rows should not have the old 76pt minimum spacing")
        XCTAssertEqual(toggle.label, "切换卡片视图")
        capture(app, "RSS-list-light")
        toggle.tap()
        XCTAssertEqual(toggle.label, "切换列表视图")
        XCTAssertTrue(app.buttons["rss-card-\(firstID)-0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["这是一段用于卡片视图的测试摘要。"].exists)
        capture(app, "RSS-card-light")
        let otherTab = app.buttons["tab-\(secondID)"]
        XCTAssertTrue(otherTab.waitForExistence(timeout: 5))
        otherTab.tap()
        let otherToggle = app.buttons["rss-view-toggle-\(secondID)"]
        waitUntilHittable(otherToggle)
        XCTAssertEqual(otherToggle.label, "切换卡片视图", "View preference belongs to each feed")
        app.buttons["tab-\(firstID)"].tap()
        waitUntilHittable(toggle)
        XCTAssertEqual(toggle.label, "切换列表视图")
        app.terminate()
        app.launch()
        waitUntilHittable(toggle)
        XCTAssertEqual(toggle.label, "切换列表视图", "The chosen view survives relaunch")
        app.terminate()
        app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", firstID, "-native.syncEnabled", "NO"]
        app.launch()
        waitUntilHittable(toggle)
        XCTAssertTrue(app.buttons["rss-card-\(firstID)-0"].waitForExistence(timeout: 5))
        capture(app, "RSS-card-dark")
        app.terminate()
    }

    func testLoginSuccessUpdatesAndRestoresAccountUI() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN_STATE"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sina", "-native.syncEnabled", "NO"]
        app.launch()
        app.buttons["nav-2"].tap()
        if app.buttons["account-details-entry"].waitForExistence(timeout: 2) {
            app.buttons["account-details-entry"].tap()
            app.buttons["account-sign-out"].tap()
        }
        XCTAssertFalse(app.staticTexts["阅读"].exists)
        XCTAssertFalse(app.staticTexts["更多"].exists)
        capture(app, "My-generated-illustrations-light")
        app.buttons["使用邮箱登录"].tap()
        let email = app.textFields["login-email"]
        waitUntilHittable(email)
        email.tap(); email.typeText("preview@example.invalid")
        app.buttons["login-consent"].tap()
        app.buttons["login-send-code"].tap()
        let code = app.textFields["login-code-0"]
        waitUntilHittable(code)
        code.tap(); app.typeText("123456")
        app.buttons["login-submit"].tap()
        XCTAssertTrue(app.staticTexts["preview@example.invalid"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["预览用户"].waitForExistence(timeout: 5))
        let accountEntry = app.buttons["account-details-entry"]
        waitUntilHittable(accountEntry)
        XCTAssertFalse(app.buttons["account-sign-out"].exists)
        accountEntry.tap()
        XCTAssertTrue(app.textFields["profile-name"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["用户详情"].exists)
        XCTAssertTrue(app.buttons["account-sign-out"].exists)
        capture(app, "Account-editor-light")
        app.buttons["profile-cancel"].tap()
        waitUntilHittable(accountEntry)
        XCTAssertFalse(app.buttons["account-sign-out"].exists)
        app.buttons["settings-sync"].tap()
        let closeSync = app.buttons["sync-close"]
        waitUntilHittable(closeSync)
        XCTAssertGreaterThan(closeSync.frame.midX, app.frame.midX)
        XCTAssertFalse(app.staticTexts["上次同步"].exists)
        waitUntilHittable(app.buttons["sync-restore"])
        XCTAssertTrue(app.buttons["sync-upload"].isHittable)
        XCTAssertTrue(app.switches["sync-auto-upload"].firstMatch.isHittable)
        capture(app, "My-sync-sheet-light")
        let uploadPrompt = app.alerts["用本机订阅替换云端订阅？"]
        let uploaded = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "已上传 · ")).firstMatch
        app.buttons["sync-upload"].tap()
        XCTAssertTrue(uploadPrompt.buttons["上传"].waitForExistence(timeout: 5))
        capture(app, "Upload-confirmation")
        uploadPrompt.buttons["取消"].tap()
        XCTAssertTrue(uploadPrompt.waitForNonExistence(timeout: 5))
        XCTAssertFalse(uploaded.exists)
        waitUntilHittable(app.buttons["sync-restore"])
        app.buttons["sync-restore"].tap()
        let confirmation = app.alerts["用云端订阅替换本机订阅？"]
        XCTAssertTrue(confirmation.buttons["恢复"].waitForExistence(timeout: 5))
        capture(app, "Restore-confirmation")
        confirmation.buttons["取消"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["尚未同步"].exists)
        waitUntilHittable(closeSync)
        closeSync.tap()
        XCTAssertTrue(closeSync.waitForNonExistence(timeout: 5))
        waitUntilHittable(accountEntry)
        app.terminate()
        app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "sina", "-native.syncEnabled", "NO"]
        app.launch()
        app.buttons["nav-2"].tap()
        XCTAssertTrue(app.staticTexts["preview@example.invalid"].waitForExistence(timeout: 5))
        capture(app, "My-generated-illustrations-dark")
        waitUntilHittable(accountEntry)
        XCTAssertFalse(app.buttons["account-sign-out"].exists)
        app.buttons["settings-sync"].tap()
        waitUntilHittable(closeSync)
        capture(app, "My-sync-sheet-dark")
        app.buttons["sync-upload"].tap()
        waitUntilHittable(uploadPrompt.buttons["上传"])
        XCTAssertFalse(uploaded.exists)
        uploadPrompt.buttons["上传"].tap()
        XCTAssertTrue(uploaded.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        waitUntilHittable(app.buttons["sync-restore"])
        app.buttons["sync-restore"].tap()
        confirmation.buttons["恢复"].tap()
        XCTAssertTrue(app.staticTexts["云端还没有订阅配置，请先上传"].waitForExistence(timeout: 5))
        XCTAssertFalse(uploaded.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        waitUntilHittable(closeSync)
        closeSync.tap()
        waitUntilHittable(accountEntry)
        accountEntry.tap()
        XCTAssertTrue(app.textFields["profile-name"].waitForExistence(timeout: 5))
        capture(app, "Account-editor-dark")
        app.buttons["account-sign-out"].tap()
        XCTAssertTrue(app.buttons["使用邮箱登录"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["profile-name"].waitForNonExistence(timeout: 5))
        waitUntilHittable(app.buttons["使用邮箱登录"])
        app.terminate()
    }
    func testMarketHeaderAlignmentAndBeijingUpdateTimes() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_MARKET_OVERVIEW"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.selectedChannel", "preciousMetals", "-native.syncEnabled", "NO",
                               "-native.readingSize", "system"]
        app.launch()
        let metals = app.descendants(matching: .any)["metals-header"].firstMatch
        waitUntilHittable(app.buttons["metals-ratios"])
        XCTAssertTrue(metals.label.contains("12/14 15:31 更新"))
        let frame = metals.frame
        app.buttons["tab-polymarket"].tap()
        let predictions = app.buttons["polymarket-home"].firstMatch
        waitUntilHittable(predictions)
        XCTAssertTrue(predictions.label.contains("12/14 15:30 更新"))
        XCTAssertEqual(frame.minY, predictions.frame.minY, accuracy: 1)
        XCTAssertEqual(frame.minX, predictions.frame.minX, accuracy: 1)
    }

    func testMetalsRangesInspectionAndPaging() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_METALS"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for (appearance, size) in [("light", "system"), ("dark", "large")] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "preciousMetals",
                                   "-native.readingSize", size, "-native.syncEnabled", "NO"]
            app.launch()
            let tab = app.buttons["tab-preciousMetals"]
            let feed = app.scrollViews["feed-preciousMetals"]
            let chart = feed.descendants(matching: .any)["metals-chart-london"].firstMatch
            waitUntilHittable(chart)
            XCTAssertTrue(tab.isSelected)
            XCTAssertTrue(feed.buttons["metals-1M"].isSelected)
            XCTAssertTrue(feed.buttons["metals-ratios"].label.contains("80.00"))
            let shanghai = feed.descendants(matching: .any)["metals-chart-shanghai"].firstMatch
            XCTAssertGreaterThanOrEqual(chart.frame.height, 130)
            XCTAssertEqual(chart.frame.height, shanghai.frame.height, accuracy: 1)
            let footer = app.buttons["mini-player"].exists ? app.buttons["mini-player"] : app.buttons["nav-0"]
            let gap = footer.frame.minY - shanghai.frame.maxY
            XCTAssertLessThanOrEqual(gap, 20, "The charts should use the space above the footer")
            capture(app, "Metals-\(appearance)")
            if gap < 8 {
                XCTAssertEqual(chart.frame.height, 132, accuracy: 1)
                chart.swipeUp(velocity: .fast)
                XCTAssertGreaterThanOrEqual(footer.frame.minY - shanghai.frame.maxY, 8)
                chart.swipeDown(velocity: .fast)
            }
            let left = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
            let right = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.5))
            left.tap()
            XCTAssertTrue(feed.buttons["metals-ratios"].label.contains("100.00"))
            XCTAssertEqual(feed.staticTexts.matching(identifier: "2026-12-01").count, 2)
            left.press(forDuration: 0.45, thenDragTo: right)
            XCTAssertTrue(tab.isSelected)
            XCTAssertTrue(feed.buttons["metals-ratios"].label.contains("80.00"))
            for period in ["6M", "1Y", "ALL", "1D"] {
                let button = feed.buttons["metals-\(period)"]
                button.tap()
                XCTAssertTrue(button.isSelected)
            }
            XCTAssertTrue(feed.staticTexts["12/12 00:01"].waitForExistence(timeout: 5))
            XCTAssertTrue(feed.staticTexts["暂无报价"].exists)
            feed.buttons["metals-1M"].tap()
            left.press(forDuration: 0.05, thenDragTo: right)
            let switched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == false"), object: tab)
            XCTAssertEqual(XCTWaiter.wait(for: [switched], timeout: 5), .completed)
            app.terminate()
        }
    }

    func testApplePodcastsTabShowsChartAndPlaybackChoices() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_APPLE_PODCASTS"] = "1"
        app.launchArguments = ["-native.selectedChannel", "applePodcasts", "-native.syncEnabled", "NO"]
        app.launch()

        let rail = app.scrollViews["channel-rail-scroll"]
        waitUntilHittable(rail)
        let podcastTab = app.buttons["tab-applePodcasts"]
        let viewport = rail.frame.insetBy(dx: -1, dy: -1)
        for _ in 0..<14 {
            if podcastTab.isHittable && viewport.contains(podcastTab.frame) { break }
            rail.swipeLeft()
        }
        XCTAssertTrue(podcastTab.isHittable)
        podcastTab.tap()

        let feed = app.scrollViews["feed-applePodcasts"]
        waitUntilHittable(feed.staticTexts["测试播客单集"])
        XCTAssertTrue(podcastTab.isSelected)
        XCTAssertTrue(feed.staticTexts["中国区热门单集"].exists)
        XCTAssertTrue(feed.buttons["播放"].exists)
        XCTAssertTrue(feed.staticTexts["测试外部单集"].exists)
        XCTAssertTrue(feed.descendants(matching: .any).matching(identifier: "在 Apple Podcasts 播放").firstMatch.exists)
        capture(app, "Apple-Podcasts-chart")
    }

    func testSystemTextSizeKeepsPodcastAndNavigationLayoutStable() {
        let app = XCUIApplication()
        var standardSizes: [CGSize] = []
        for category in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryXS", "UICTContentSizeCategoryAccessibilityXXXL"] {
            app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "xiaoyuzhou",
                                   "-native.readingSize", "system", "-native.syncEnabled", "NO",
                                   "-UIPreferredContentSizeCategoryName", category]
            app.launch()
            let podcast = app.buttons.matching(identifier: "news-xiaoyuzhou-0").firstMatch
            waitUntilHittable(podcast)
            ensureMiniPlayer(app)
            if app.buttons["mini-player-toggle"].label == "暂停" { app.buttons["mini-player-toggle"].tap() }
            let controls = [app.buttons["tab-xiaoyuzhou"], podcast, app.buttons["mini-player"],
                            app.staticTexts["mini-player-metadata"], app.buttons["nav-0"],
                            app.buttons["nav-1"], app.buttons["nav-2"]]
            if standardSizes.isEmpty { standardSizes = controls.map { $0.frame.size } }
            for (control, size) in zip(controls, standardSizes) {
                XCTAssertTrue(control.isHittable)
                XCTAssertEqual(control.frame.width, size.width, accuracy: 1, "\(control.identifier) must ignore system text size: \(category)")
                XCTAssertEqual(control.frame.height, size.height, accuracy: 1, "\(control.identifier) must ignore system text size: \(category)")
            }
            XCTAssertEqual(app.buttons["nav-0"].label, "发现")
            XCTAssertEqual(app.buttons["nav-1"].label, "订阅")
            XCTAssertEqual(app.buttons["nav-2"].label, "我的")
            capture(app, "Fixed-typography-podcast-\(category)")
            app.buttons["mini-player"].tap()
            let player = app.scrollViews["player-scroll"]
            waitUntilHittable(player)
            waitUntilHittable(app.buttons["player-toggle"])
            XCTAssertLessThanOrEqual(app.buttons["player-toggle"].frame.maxY, player.frame.maxY)
            capture(app, "Fixed-typography-player-\(category)")
            app.buttons["收起"].tap()
            app.buttons["nav-2"].tap()
            assertReadingControls(app, appearance: "dark")
            capture(app, "Fixed-typography-settings-\(category)")
            app.terminate()
        }
    }
    func testManualReadingSizeStillWorksWithLargestSystemText() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_PLAYER"] = "1"
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "xiaoyuzhou",
                               "-native.readingSize", "system", "-native.syncEnabled", "NO",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let tab = app.buttons["tab-xiaoyuzhou"]
        waitUntilHittable(tab)
        let standardWidth = tab.frame.width
        let navigationHeight = app.buttons["nav-0"].frame.height
        let first = app.buttons["news-xiaoyuzhou-0"].firstMatch
        let second = app.buttons["news-xiaoyuzhou-1"].firstMatch
        waitUntilHittable(second)
        let standardStep = second.frame.minY - first.frame.minY
        for (size, label) in [("small", "小"), ("large", "大"), ("system", "标准")] {
            app.buttons["nav-2"].tap()
            selectPreference(app, app.buttons["reading-size-picker"], label)
            app.buttons["nav-0"].tap()
            waitUntilHittable(tab)
            waitUntilHittable(second)
            let step = second.frame.minY - first.frame.minY
            if size == "system" {
                XCTAssertEqual(tab.frame.width, standardWidth, accuracy: 1)
                XCTAssertEqual(step, standardStep, accuracy: 1)
            } else if size == "large" {
                XCTAssertGreaterThan(tab.frame.width, standardWidth)
                XCTAssertGreaterThanOrEqual(step, standardStep - 1)
            } else {
                XCTAssertLessThan(tab.frame.width, standardWidth)
                XCTAssertLessThan(step, standardStep)
                XCTAssertGreaterThanOrEqual(step, 44)
            }
            XCTAssertEqual(app.buttons["nav-0"].frame.height, navigationHeight, accuracy: 1)
            capture(app, "Fixed-system-manual-reading-\(size)")
        }
    }
    func testStockFitsAvailableViewportAfterRotation() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "stock", "-native.readingSize", "system"]
        app.launch()
        let sectors = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stock-sector-'"))
        waitUntilHittable(sectors.firstMatch)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let window = app.windows.firstMatch
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = window.frame
            return frame.width > frame.height
        }, object: window)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
        capture(app, "Stock-after-rotation")
        XCTAssertTrue(app.buttons["tab-stock"].isSelected)
        XCTAssertGreaterThan(sectors.count, 12)
        let lastSector = sectors.allElementsBoundByIndex.max { $0.frame.maxY < $1.frame.maxY } ?? sectors.firstMatch
        let footerTop = app.buttons["mini-player"].exists ? app.buttons["mini-player"].frame.minY : app.buttons["nav-0"].frame.minY
        XCTAssertGreaterThanOrEqual(footerTop - lastSector.frame.maxY, 12)
        XCTAssertLessThanOrEqual(footerTop - lastSector.frame.maxY, 20)
        XCTAssertFalse(app.staticTexts["面积代表市值 · 点击板块查看详情"].exists)
    }
    func testStockExpandsWhenMiniPlayerIsDismissedWithoutLeavingChannel() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system", "-native.syncEnabled", "NO"]
            app.launch()
            waitUntilHittable(app.buttons["channel-menu"])
            ensureMiniPlayer(app)
            if app.buttons["mini-player-toggle"].label == "暂停" { app.buttons["mini-player-toggle"].tap() }
            app.buttons["channel-menu"].tap()
            channelMenuItem(app, channel: "stock").tap()
            let sectors = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stock-sector-'"))
            waitUntilHittable(sectors.firstMatch)
            let topBeforeSwipe = sectors.firstMatch.frame.minY
            app.scrollViews["feed-stock"].swipeUp(velocity: .fast)
            XCTAssertEqual(sectors.firstMatch.frame.minY, topBeforeSwipe, accuracy: 1,
                           "A viewport-filling map must not scroll into duplicate bottom clearance")
            let before = sectors.allElementsBoundByIndex.reduce(CGRect.null) { $0.union($1.frame) }
            let playerTop = app.buttons["mini-player"].frame.minY
            XCTAssertGreaterThanOrEqual(playerTop - before.maxY, 12)
            XCTAssertLessThanOrEqual(playerTop - before.maxY, 20)
            capture(app, "Stock-live-player-present-\(appearance)")
            XCTAssertFalse(app.buttons["mini-player-stop"].exists)
            app.buttons["mini-player"].tap()
            let stop = app.buttons["player-stop"]
            XCTAssertTrue(stop.waitForExistence(timeout: 5))
            waitUntilHittable(stop)
            stop.tap()
            XCTAssertTrue(app.buttons["mini-player"].waitForNonExistence(timeout: 5))
            waitUntilHittable(sectors.firstMatch)
            XCTAssertTrue(app.buttons["tab-stock"].isSelected)
            let expanded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard let lastSector = sectors.allElementsBoundByIndex.last else { return false }
                let gap = app.buttons["nav-0"].frame.minY - lastSector.frame.maxY
                return (12...20).contains(gap)
            }, object: app)
            XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 5), .completed,
                           "The mounted heatmap must reclaim the mini-player height without switching channels")
            app.scrollViews["feed-stock"].swipeUp(velocity: .fast)
            let after = sectors.allElementsBoundByIndex.reduce(CGRect.null) { $0.union($1.frame) }
            XCTAssertGreaterThan(after.height - before.height, 40, "The chart must grow by the released player space")
            XCTAssertEqual(after.minY, before.minY, accuracy: 1)
            let gap = app.buttons["nav-0"].frame.minY - after.maxY
            XCTAssertGreaterThanOrEqual(gap, 12)
            XCTAssertLessThanOrEqual(gap, 20)
            capture(app, "Stock-live-player-dismissed-\(appearance)")
            app.terminate()
        }
    }
    func testStockFitsAvailableViewportInBothAppearances() {
        let app = XCUIApplication()
        for (appearance, largeText) in [("light", false), ("dark", false), ("dark", true)] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system"]
            if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
            app.launch()
            waitUntilHittable(app.buttons["channel-menu"])
            ensureMiniPlayer(app)
            app.buttons["mini-player"].tap()
            let stop = app.buttons["结束播放"]
            XCTAssertTrue(stop.waitForExistence(timeout: 5))
            for _ in 0..<6 where !stop.isHittable { app.scrollViews["player-scroll"].swipeUp() }
            waitUntilHittable(stop)
            stop.tap()
            XCTAssertTrue(app.buttons["mini-player"].waitForNonExistence(timeout: 5))
            for withPlayer in [false, true] {
                if withPlayer { ensureMiniPlayer(app) }
                app.buttons["channel-menu"].tap()
                channelMenuItem(app, channel: "stock").tap()
                let sectors = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stock-sector-'"))
                waitUntilHittable(sectors.firstMatch)
                let bounds = sectors.allElementsBoundByIndex.reduce(CGRect.null) { $0.union($1.frame) }
                let footerTop = withPlayer ? app.buttons["mini-player"].frame.minY : app.buttons["nav-0"].frame.minY
                XCTAssertGreaterThan(sectors.count, 12, "The full channel must keep all sectors, not the 12-item summary preview")
                XCTAssertGreaterThan(bounds.height, 300)
                XCTAssertGreaterThanOrEqual(bounds.minY, app.staticTexts["stock-updated"].frame.maxY - 1)
                XCTAssertGreaterThanOrEqual(footerTop - bounds.maxY, 12)
                XCTAssertLessThanOrEqual(footerTop - bounds.maxY, 20, "Extend the heatmap to the clearance immediately above the footer")
                XCTAssertFalse(app.staticTexts["面积代表市值 · 点击板块查看详情"].exists)
                capture(app, "Stock-viewport-\(appearance)-AX-\(largeText)-player-\(withPlayer)")
                app.buttons["channel-menu"].tap()
                channelMenuItem(app, channel: "xiaoyuzhou").tap()
            }
        }
    }
    func testLoginLegalLinksAtAccessibilityTextSize() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "sina", "-native.readingSize", "system",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        waitUntilHittable(app.buttons["nav-2"])
        app.buttons["nav-2"].tap()
        app.buttons["使用邮箱登录"].tap()
        waitUntilHittable(app.textFields["login-email"])
        let form = app.scrollViews["login-scroll"]
        for identifier in ["login-terms", "login-privacy"] {
            let link = app.buttons[identifier]
            for _ in 0..<6 where !link.isHittable { form.swipeUp() }
            waitUntilHittable(link)
            XCTAssertGreaterThanOrEqual(link.frame.height, 44)
            XCTAssertLessThanOrEqual(link.frame.maxX, app.frame.maxX - 16)
            capture(app, "Login-legal-orange-accessibility-\(identifier)")
            link.tap()
            XCTAssertTrue(app.scrollViews["legal-scroll"].waitForExistence(timeout: 5))
            capture(app, "Login-legal-document-accessibility-\(identifier)")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertEqual(app.buttons["login-consent"].value as? String, "未同意")
        }
        app.buttons["login-close"].tap()
    }
    func testBackToTopInExistingRSS() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sina", "-native.readingSize", "system"]
        app.launch()
        waitUntilHittable(app.buttons["channel-menu"])
        app.buttons["channel-menu"].tap()
        let rss = app.buttons.matching(NSPredicate(format: "identifier == '' AND label == 'V2EX'")).firstMatch
        guard rss.exists else { throw XCTSkip("Requires an existing V2EX subscription; this test never creates one") }
        rss.tap()
        let feed = app.scrollViews.matching(NSPredicate(format: "identifier BEGINSWITH %@", "feed-")).firstMatch
        waitUntilHittable(feed)
        let channel = String(feed.identifier.dropFirst("feed-".count))
        let button = app.buttons["back-to-top-\(channel)"]
        XCTAssertFalse(button.exists)
        for _ in 0..<4 where !button.exists { feed.swipeUp() }
        waitUntilHittable(button)
        assertAboveFooter(button, in: app, name: "Back-to-top-RSS")
        button.tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 5))
        capture(app, "Returned-to-top-RSS")
    }
    func testBackToTopAcrossNewsTabs() {
        let app = XCUIApplication()
        for channel in ["featured", "sina", "36kr", "github", "artificialAnalysis"] {
            app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", channel, "-native.readingSize", "system"]
            app.launch()
            let feed = app.scrollViews["feed-\(channel)"]
            waitUntilHittable(feed)
            let button = app.buttons["back-to-top-\(channel)"]
            XCTAssertFalse(button.exists, "No floating action is needed at the top")
            let start = feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            for _ in 0..<4 where !button.exists {
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -350)))
            }
            waitUntilHittable(button)
            XCTAssertEqual(button.label, "回到顶部")
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            assertAboveFooter(button, in: app, name: "Back-to-top-\(channel)")
            button.tap()
            XCTAssertTrue(button.waitForNonExistence(timeout: 5), "Return to the real top, including channel headers")
            XCTAssertTrue(app.buttons["tab-\(channel)"].isSelected, "Returning to top must not change the channel")
            capture(app, "Returned-to-top-\(channel)")
            app.terminate()
        }
    }
    func testBackToTopAfterFastFlicks() {
        let app = XCUIApplication()
        for (channel, appearance) in [("sina", "light"), ("36kr", "dark"), ("featured", "dark")] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", channel, "-native.readingSize", "system"]
            app.launch()
            let feed = app.scrollViews["feed-\(channel)"]
            waitUntilHittable(feed)
            let button = app.buttons["back-to-top-\(channel)"]
            let first = app.buttons[channel == "featured" ? "featured-open-sina" : "news-\(channel)-0"].firstMatch
            waitUntilHittable(first)
            let topY = first.frame.minY
            for _ in 0..<3 {
                feed.swipeUp(velocity: .fast)
                XCTAssertTrue(button.exists)
                button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                XCTAssertTrue(button.waitForNonExistence(timeout: 5), "A single tap must return to top after a fast flick")
                waitUntilHittable(first)
                XCTAssertEqual(first.frame.minY, topY, accuracy: 2, "Restore the actual first item, not merely hide the button")
                XCTAssertTrue(app.buttons["tab-\(channel)"].isSelected)
            }
            capture(app, "Back-to-top-fast-flick-\(channel)-\(appearance)")
            app.terminate()
        }
    }
    func testBackToTopWithPlayerAndAccessibility() {
        let app = XCUIApplication()
        for contentSize in ["", "UICTContentSizeCategoryAccessibilityXXXL"] {
            app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system"]
            if !contentSize.isEmpty { app.launchArguments += ["-UIPreferredContentSizeCategoryName", contentSize] }
            app.launch()
            ensureMiniPlayer(app)
            app.buttons["channel-menu"].tap()
            channelMenuItem(app, channel: "sina").tap()
            let feed = app.scrollViews["feed-sina"]
            waitUntilHittable(feed)
            let button = app.buttons["back-to-top-sina"]
            for _ in 0..<4 where !button.exists { feed.swipeUp() }
            waitUntilHittable(button)
            assertAboveFooter(button, in: app, name: "Back-to-top-player-\(contentSize.isEmpty ? "normal" : "accessibility")")
            button.tap()
            XCTAssertTrue(button.waitForNonExistence(timeout: 5))
            waitUntilHittable(app.buttons["news-sina-0"].firstMatch)
            app.terminate()
        }
    }
    func testExistingRSSSubscriptionBrandingAndCancelPosition() throws {
        let app = XCUIApplication()
        for appearance in ["light", "dark", "accessibility"] {
            app.launchArguments = ["-native.appearance", appearance == "dark" ? "dark" : "light", "-native.selectedChannel", "sina", "-native.readingSize", "system", "-native.syncEnabled", "NO"]
            if appearance == "accessibility" {
                app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            }
            app.launch()
            waitUntilHittable(app.buttons["nav-1"])
            app.buttons["nav-1"].tap()
            let list = app.descendants(matching: .any)["subscriptions-scroll"].firstMatch
            let v2ex = app.switches["订阅 V2EX"]
            scrollToEnd(list) { v2ex }
            guard v2ex.exists else { throw XCTSkip("Requires an existing V2EX subscription; this test never creates one") }
            assertAboveFooter(v2ex, in: app, name: "RSS-V2EX-branding-\(appearance)")
            let originalY = v2ex.frame.minY
            app.buttons["添加 RSS 频道"].tap()
            XCTAssertTrue(app.textFields["rss-editor-name"].waitForExistence(timeout: 5))
            app.buttons["取消"].tap()
            waitUntilHittable(v2ex)
            XCTAssertEqual(v2ex.frame.minY, originalY, accuracy: 2, "Cancelling must not scroll the subscription list")
            app.terminate()
        }
    }
    func testRSSRecommendationDirectSubscriptionAndLayout() {
        for appearance in ["light", "dark", "accessibility"] {
            let app = launchRSSFixture(appearance: appearance)
            let toolbar = app.navigationBars["资讯订阅"]
            let add = toolbar.buttons["添加 RSS 频道"]
            add.tap()
            XCTAssertTrue(app.textFields["rss-editor-name"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["精选订阅"].exists)
            XCTAssertFalse(app.buttons["rss-subscribe-fixture-one"].exists)
            app.buttons["取消"].tap()
            let entry = toolbar.buttons["rss-recommendations-entry"]
            waitUntilHittable(entry)
            XCTAssertEqual(entry.label, "精选 RSS")
            XCTAssertEqual(entry.frame.midY, add.frame.midY, accuracy: 1)
            XCTAssertLessThan(entry.frame.midX, add.frame.midX)
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "我的频道 ·")).firstMatch.exists)
            capture(app, "RSS-recommendations-entry-\(appearance)")
            entry.tap()
            let recommendations = app.collectionViews["rss-recommendations-list"]
            let first = recommendations.buttons["rss-subscribe-fixture-one"]
            waitUntilHittable(first)
            let close = app.buttons["rss-recommendations-close"]
            XCTAssertTrue(close.isHittable)
            XCTAssertGreaterThan(close.frame.minY, app.frame.minY + app.frame.height * 0.2,
                                 "Recommendations open partway up the screen")
            XCTAssertFalse(app.textFields["rss-editor-name"].exists)
            XCTAssertFalse(app.buttons["保存"].exists)
            XCTAssertGreaterThanOrEqual(first.frame.height, 44)
            XCTAssertGreaterThanOrEqual(first.frame.width, 44)
            let second = recommendations.buttons["rss-subscribe-fixture-two"]
            XCTAssertGreaterThanOrEqual(second.frame.minY - first.frame.minY, 64)
            let title = recommendations.staticTexts["测试来源一"]
            let description = recommendations.staticTexts["独立推荐列表，点击即可订阅"]
            if title.frame.height <= 30 {
                XCTAssertLessThanOrEqual(second.frame.minY - first.frame.minY, 76, "Standard-size recommendation rows should remain compact")
            }
            XCTAssertLessThanOrEqual(title.frame.maxX, first.frame.minX - 8)
            XCTAssertLessThanOrEqual(description.frame.maxY, recommendations.staticTexts["测试来源二"].frame.minY - 8,
                                     "Larger descriptions must not overlap the next recommendation")
            let originalSize = first.frame.size
            capture(app, "RSS-independent-recommendations-\(appearance)")
            first.doubleTap()
            waitForRSSSubscription(first, title: "测试来源一")
            XCTAssertFalse(first.isEnabled)
            XCTAssertEqual(first.frame.size, originalSize, "Subscribed state must not resize the action")
            second.tap()
            waitForRSSSubscription(second, title: "测试来源二")
            XCTAssertTrue(app.navigationBars["精选推荐"].exists, "Stay in recommendations to add more sources")
            capture(app, "RSS-recommendations-subscribed-\(appearance)")
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 5))
            let added = app.switches.matching(identifier: "订阅 测试来源二").firstMatch
            waitUntilHittable(added)
            XCTAssertEqual(added.value as? String, "1")
            capture(app, "RSS-new-subscription-revealed-\(appearance)")
            app.terminate()
            app.launch()
            waitUntilHittable(app.buttons["nav-1"])
            app.buttons["nav-1"].tap()
            app.buttons["rss-recommendations-entry"].tap()
            waitForRSSSubscription(first, title: "测试来源一")
            XCTAssertFalse(first.isEnabled, "Keep subscribed state after relaunch, without duplicate channels")
            app.terminate()
        }
    }
    func testSubscriptionSpacingAtEachReadingSize() {
        for size in ["small", "system", "large"] {
            let app = launchRSSFixture(scenario: "feed", run: "row-spacing", readingSize: size)
            let first = app.switches["订阅 测试资讯 a"].firstMatch
            let second = app.switches["订阅 测试资讯 b"].firstMatch
            waitUntilHittable(first)
            waitUntilHittable(second)
            XCTAssertEqual(second.frame.midY - first.frame.midY, size == "large" ? 68 : 60, accuracy: 1)
            app.terminate()
        }
    }
    func testRSSSwipeActionsInBothAppearances() throws {
        for appearance in ["dark", "light"] {
            let app = launchRSSFixture(scenario: "feed", appearance: appearance, run: "swipe-actions")
            let feed = app.switches["订阅 测试资讯 a"].firstMatch
            waitUntilHittable(feed)
            feed.swipeLeft()
            let delete = app.buttons["删除"].firstMatch
            let edit = app.buttons["编辑"].firstMatch
            waitUntilHittable(delete)
            waitUntilHittable(edit)
            XCTAssertEqual(edit.frame.height, delete.frame.height, accuracy: 1)
            XCTAssertGreaterThanOrEqual(delete.frame.height, 44)
            XCTAssertLessThanOrEqual(delete.frame.height, 64)
            capture(app, "RSS-swipe-\(appearance)")

            // The label can remain hittable even when it is white on white.
            let image = try XCTUnwrap(delete.screenshot().image.cgImage)
            let pixel = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            pixel.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let rgb = try XCTUnwrap(pixel.data?.assumingMemoryBound(to: UInt8.self))
            XCTAssertGreaterThan(Int(rgb[0]) - Int(max(rgb[1], rgb[2])), 60, "Delete should stay red in \(appearance) mode")

            edit.tap()
            waitUntilHittable(app.textFields["rss-editor-name"])
            app.buttons["rss-editor-cancel"].tap()
            app.terminate()
        }
    }
    func testRemovingRSSSubscriptionKeepsOtherChannels() {
        let app = launchRSSFixture()
        app.buttons["rss-recommendations-entry"].tap()
        for (id, title) in [("fixture-one", "测试来源一"), ("fixture-two", "测试来源二")] {
            let subscribe = app.buttons["rss-subscribe-\(id)"]
            waitUntilHittable(subscribe)
            subscribe.tap()
            waitForRSSSubscription(subscribe, title: title)
        }
        app.buttons["rss-recommendations-close"].tap()

        let remaining = app.switches.matching(identifier: "订阅 测试来源一").firstMatch
        let removed = app.switches.matching(identifier: "订阅 测试来源二")
        waitUntilHittable(removed.firstMatch)
        let originalCount = removed.count
        removed.firstMatch.swipeLeft()
        let delete = app.buttons["删除"].firstMatch
        waitUntilHittable(delete)
        delete.tap()

        waitUntilHittable(remaining)
        XCTAssertEqual(removed.count, originalCount - 1)
        XCTAssertEqual(remaining.value as? String, "1")
        remaining.tap()
        XCTAssertEqual(remaining.value as? String, "0")

        app.terminate()
        app.launch()
        waitUntilHittable(app.buttons["nav-1"])
        app.buttons["nav-1"].tap()
        waitUntilHittable(remaining)
        XCTAssertEqual(removed.count, originalCount - 1)
        XCTAssertEqual(remaining.value as? String, "0")
    }
    func testRSSRecommendationFailureCanRetryWithoutOpeningEditor() {
        let app = launchRSSFixture(scenario: "subscribe-error")
        app.buttons["rss-recommendations-entry"].tap()
        let subscribe = app.buttons["rss-subscribe-fixture-one"]
        waitUntilHittable(subscribe)
        subscribe.tap()
        let error = app.staticTexts["rss-subscribe-error-fixture-one"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(subscribe.isEnabled)
        XCTAssertEqual(subscribe.label, "订阅 测试来源一")
        XCTAssertFalse(app.textFields["rss-editor-name"].exists)
        capture(app, "RSS-inline-subscription-error")
        subscribe.tap()
        waitForRSSSubscription(subscribe, title: "测试来源一")
        XCTAssertFalse(error.exists)
        XCTAssertFalse(subscribe.isEnabled)
        capture(app, "RSS-subscription-retry-success")
    }
    func testRSSRecommendationLoadingErrorAndEmptyStateDoNotBlockCustomRSS() {
        let app = launchRSSFixture(scenario: "load-error")
        app.buttons["rss-recommendations-entry"].tap()
        let retry = app.buttons["rss-recommendations-retry"]
        waitUntilHittable(retry)
        capture(app, "RSS-recommendations-loading-error")
        retry.tap()
        waitUntilHittable(app.buttons["rss-subscribe-fixture-one"])
        app.terminate()
        let empty = launchRSSFixture(scenario: "empty")
        empty.buttons["rss-recommendations-entry"].tap()
        XCTAssertTrue(empty.staticTexts["暂无精选推荐"].waitForExistence(timeout: 5))
        capture(empty, "RSS-recommendations-empty")
        empty.buttons["rss-recommendations-close"].tap()
        empty.buttons["添加 RSS 频道"].tap()
        let name = empty.textFields["rss-editor-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertFalse(empty.buttons["保存"].isEnabled)
        let address = empty.textFields["rss-editor-address"]
        address.tap()
        address.typeText("https://example.org/\(UUID().uuidString)/manual.xml")
        empty.buttons["rss-editor-parse"].tap()
        let fetched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "自定义测试来源"), object: name)
        XCTAssertEqual(XCTWaiter.wait(for: [fetched], timeout: 5), .completed)
        XCTAssertTrue(empty.buttons["保存"].isEnabled)
        empty.buttons["保存"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        let added = empty.switches.matching(identifier: "订阅 自定义测试来源").firstMatch
        waitUntilHittable(added)
        capture(empty, "RSS-independent-custom-feed-saved")
        added.swipeLeft()
        let edit = empty.buttons["编辑"].firstMatch
        waitUntilHittable(edit)
        edit.tap()
        waitUntilHittable(name)
        XCTAssertTrue(empty.navigationBars["编辑 RSS 订阅"].exists)
        XCTAssertEqual(name.value as? String, "自定义测试来源")
        XCTAssertTrue((address.value as? String)?.hasSuffix("/manual.xml") == true)
        XCTAssertLessThan(address.frame.minY, name.frame.minY)
        capture(empty, "RSS-editor-edit-light")
        empty.buttons["保存"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        waitUntilHittable(added)
    }
    func testRSSEditorUsesCompactExpandableSheet() {
        for appearance in ["light", "dark", "accessibility"] {
            let app = launchRSSFixture(appearance: appearance)
            app.buttons["添加 RSS 频道"].tap()
            let name = app.textFields["rss-editor-name"]
            let address = app.textFields["rss-editor-address"]
            waitUntilHittable(name)
            let navigationBar = app.navigationBars["添加 RSS 订阅"]
            XCTAssertGreaterThan(navigationBar.frame.minY, app.frame.midY, "Creation should open as a compact bottom sheet")
            XCTAssertTrue(address.isHittable)
            let lookup = app.buttons["rss-editor-parse"]
            XCTAssertTrue(lookup.exists)
            XCTAssertLessThan(address.frame.minY, name.frame.minY, "The RSS link precedes the feed name")
            XCTAssertGreaterThanOrEqual(lookup.frame.height, 44)
            XCTAssertLessThanOrEqual(lookup.frame.maxY, app.frame.maxY - 28)
            XCTAssertFalse(app.buttons["保存"].isEnabled)
            capture(app, "RSS-editor-compact-\(appearance)")
            name.tap()
            name.typeText("未保存的来源")
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
            XCTAssertLessThanOrEqual(name.frame.maxY, app.keyboards.firstMatch.frame.minY - 8)
            address.tap()
            address.typeText("invalid")
            XCTAssertLessThanOrEqual(address.frame.maxY, app.keyboards.firstMatch.frame.minY - 8)
            XCTAssertLessThan(navigationBar.frame.minY, app.frame.midY, "Focusing a field should expand the sheet for the keyboard")
            XCTAssertLessThanOrEqual(lookup.frame.maxY, app.keyboards.firstMatch.frame.minY - 8)
            XCTAssertFalse(app.buttons["保存"].isEnabled)
            XCTAssertTrue(app.buttons["取消"].isHittable)
            capture(app, "RSS-editor-keyboard-\(appearance)")
            app.buttons["取消"].tap()
            XCTAssertTrue(name.waitForNonExistence(timeout: 5))
            app.buttons["添加 RSS 频道"].tap()
            waitUntilHittable(name)
            XCTAssertEqual(name.value as? String, "资讯名称", "Cancelling must discard the unsaved form")
            XCTAssertEqual(address.value as? String, "https://example.com/feed.xml")
            XCTAssertGreaterThan(navigationBar.frame.minY, app.frame.midY)
            let handle = navigationBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            handle.press(forDuration: 0.05, thenDragTo: handle.withOffset(CGVector(dx: 0, dy: -420)))
            let expanded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                navigationBar.frame.minY < app.frame.midY
            }, object: navigationBar)
            XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 5), .completed)
            XCTAssertTrue(name.isHittable)
            XCTAssertTrue(address.isHittable)
            capture(app, "RSS-editor-expanded-\(appearance)")
            app.buttons["取消"].tap()
            app.terminate()
        }
    }
    private func launchRSSFixture(scenario: String = "success", appearance: String = "light",
                                  run: String = UUID().uuidString, readingSize: String = "system") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = scenario
        app.launchEnvironment["INFOHUB_UI_TEST_RSS_RUN"] = run
        app.launchArguments = ["-native.appearance", appearance == "dark" ? "dark" : "light", "-native.selectedChannel", "sina",
                               "-native.readingSize", readingSize, "-native.syncEnabled", "NO"]
        if appearance == "accessibility" {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        waitUntilHittable(app.buttons["nav-1"])
        app.buttons["nav-1"].tap()
        return app
    }
    private func waitForRSSSubscription(_ button: XCUIElement, title: String) {
        let subscribed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "已订阅 \(title)"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [subscribed], timeout: 5), .completed)
    }
    func testAnalysisHeaderChannelLogo() {
        let app = XCUIApplication()
        for appearance in ["light", "dark", "accessibility"] {
            app.launchArguments = ["-native.appearance", appearance == "dark" ? "dark" : "light", "-native.selectedChannel", "artificialAnalysis", "-native.readingSize", "system"]
            if appearance == "accessibility" {
                app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            }
            app.launch()
            let heading = app.descendants(matching: .any)["analysis-heading"].firstMatch
            waitUntilHittable(heading)
            XCTAssertTrue(heading.label.contains("AI Model Benchmark"))
            XCTAssertTrue(heading.label.contains("来自 Artificial Analysis · 智能、速度与成本"))
            XCTAssertGreaterThanOrEqual(heading.frame.height, 44)
            XCTAssertGreaterThanOrEqual(heading.frame.minX, app.frame.minX + 16)
            XCTAssertLessThanOrEqual(heading.frame.maxX, app.frame.maxX - 16)
            let chartHeading = app.descendants(matching: .any)["analysis-intelligence-heading"].firstMatch
            XCTAssertTrue(chartHeading.waitForExistence(timeout: 15))
            XCTAssertGreaterThanOrEqual(chartHeading.frame.minY, heading.frame.maxY)
            capture(app, "AI-Analysis-header-logo-\(appearance)")
            app.terminate()
        }
    }
    private func selectPreference(_ app: XCUIApplication, _ row: XCUIElement, _ label: String,
                                  captureAs name: String? = nil) {
        row.tap()
        let option = app.buttons[label]
        waitUntilHittable(option)
        if let name { capture(app, name) }
        option.tap()
        XCTAssertTrue(option.waitForNonExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, label)
    }

    private func assertReadingControls(_ app: XCUIApplication, appearance: String) {
        let theme = app.buttons["appearance-picker"]
        let size = app.buttons["reading-size-picker"]
        let sync = app.buttons["settings-sync"]
        waitUntilHittable(theme)
        XCTAssertEqual(theme.value as? String, appearance == "light" ? "浅色" : "深色")
        XCTAssertEqual(size.value as? String, "标准")
        let bounds = app.frame.insetBy(dx: 16, dy: 0)
        for row in [theme, size] {
            XCTAssertTrue(row.isHittable)
            XCTAssertTrue(bounds.contains(row.frame))
            XCTAssertGreaterThanOrEqual(row.frame.height, 44)
            XCTAssertEqual(row.frame.height, sync.frame.height, accuracy: 1)
            XCTAssertEqual(row.frame.minX, sync.frame.minX, accuracy: 1)
            XCTAssertEqual(row.frame.maxX, sync.frame.maxX, accuracy: 1)
        }
        XCTAssertLessThan(theme.frame.maxY, size.frame.minY)
        XCTAssertLessThan(size.frame.maxY, sync.frame.minY)
    }

    func testMyReadingSizeChangesTextAndKeepsControlsUsable() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.appearance", "dark", "-native.readingSize", "system", "-native.selectedChannel", "sina"]
        app.launch()
        app.buttons["nav-2"].tap()
        let settings = app.scrollViews["settings-scroll"]
        let picker = app.buttons["reading-size-picker"]
        waitUntilHittable(picker)
        let sync = app.buttons["settings-sync"]
        let rows = [app.buttons["appearance-picker"], picker, sync]
        let labels = [settings.staticTexts["我的"], settings.staticTexts["使用邮箱登录"],
                      sync.staticTexts["订阅同步"], sync.staticTexts["未登录"]]
        let standardHeights = labels.map { $0.frame.height }
        for (size, label, scale) in [("small", "小", 0.9), ("large", "大", 1.2), ("standard", "标准", 1.0)] {
            selectPreference(app, picker, label)
            capture(app, "My-reading-\(size)")
            let frames = rows.map { $0.frame }
            for frame in frames {
                XCTAssertEqual(frame.height, 56, accuracy: 1, "Settings row height at \(size)")
            }
            for (previous, next) in zip(frames, frames.dropFirst()) {
                XCTAssertEqual(next.minY - previous.maxY, 4, accuracy: 1, "Settings gap at \(size)")
            }
            for (text, height) in zip(labels, standardHeights) {
                XCTAssertEqual(text.frame.height, height * CGFloat(scale), accuracy: 1, "\(text.label) at \(size)")
            }
        }
    }

    func testConciseSettingsAndSecondaryPages() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", "system", "-native.feedDensity", "standard"]
            app.launch()
            waitUntilHittable(app.buttons["nav-2"])
            app.buttons["nav-2"].tap()
            for identifier in ["使用邮箱登录", "settings-sync"] {
                XCTAssertTrue(app.buttons[identifier].isHittable, "Keep common settings visible without scrolling: \(identifier)")
            }
            XCTAssertFalse(app.staticTexts["为好奇心，留一个位置。"].exists)
            XCTAssertFalse(app.staticTexts["让资讯，以你喜欢的节奏展开。"].exists)
            XCTAssertFalse(app.buttons["sync-upload"].exists, "Sync operations belong in the sync sheet")
            XCTAssertFalse(app.buttons["settings-about"].exists, "About items are directly on My, not behind another page")
            XCTAssertFalse(app.buttons["density-picker"].exists)
            assertReadingControls(app, appearance: appearance)
            let sync = app.buttons["settings-sync"]
            let regularHeight = sync.frame.height
            assertAboveFooter(sync, in: app, name: "My-concise-\(appearance)")
            let theme = app.buttons["appearance-picker"]
            let size = app.buttons["reading-size-picker"]
            selectPreference(app, theme, appearance == "light" ? "深色" : "浅色", captureAs: "My-themes-\(appearance)")
            selectPreference(app, theme, "跟随系统")
            selectPreference(app, theme, appearance == "light" ? "浅色" : "深色")
            selectPreference(app, size, "小", captureAs: "My-sizes-\(appearance)")
            waitUntilHittable(sync)
            XCTAssertEqual(sync.frame.height, regularHeight, accuracy: 1)
            XCTAssertGreaterThanOrEqual(sync.frame.height, 44)
            capture(app, "My-small-\(appearance)")
            selectPreference(app, size, "标准")
            waitUntilHittable(sync)
            XCTAssertEqual(sync.frame.height, regularHeight, accuracy: 1)
            sync.tap()
            let prompt = app.alerts["同步订阅"]
            XCTAssertTrue(prompt.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["sync-close"].exists, "Logged-out users must not enter disabled sync settings")
            XCTAssertFalse(app.textFields["login-email"].exists, "Ask before opening login")
            capture(app, "My-sync-login-confirm-\(appearance)")
            prompt.buttons["取消"].tap()
            XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.scrollViews["settings-scroll"].exists)
            XCTAssertFalse(app.textFields["login-email"].exists)
            app.buttons["settings-sync"].tap()
            let login = prompt.buttons["前往登录"]
            waitUntilHittable(login)
            login.tap()
            let email = app.textFields["login-email"]
            waitUntilHittable(email)
            XCTAssertFalse(app.buttons["sync-close"].exists)
            capture(app, "My-sync-login-sheet-\(appearance)")
            app.buttons["login-close"].tap()
            XCTAssertTrue(email.waitForNonExistence(timeout: 5))
            let form = app.scrollViews["settings-scroll"]
            XCTAssertTrue(form.exists, "Closing login returns to My without opening sync settings")
            let version = app.descendants(matching: .any).matching(identifier: "settings-version").firstMatch
            scrollToEnd(form) { version }
            XCTAssertFalse(app.scrollViews["about-scroll"].exists)
            XCTAssertFalse(app.buttons["settings-check-update"].exists, "Keep update checking in the version row")
            for label in ["settings-version", "settings-terms", "settings-privacy"] {
                XCTAssertTrue(app.buttons[label].isHittable, "Retain About action: \(label)")
            }
            // Native external Links aren't classified as buttons by XCTest.
            for identifier in ["settings-website", "settings-feedback"] {
                XCTAssertTrue(app.descendants(matching: .any).matching(identifier: identifier).firstMatch.isHittable)
            }
            XCTAssertTrue(version.isHittable)
            XCTAssertTrue(version.label.contains("版本"))
            XCTAssertFalse(version.label.contains("—"), "Show the real bundle version")
            let orderedItems = ["settings-sync", "settings-feedback", "settings-website", "settings-terms", "settings-privacy", "settings-version"]
                .map { app.descendants(matching: .any).matching(identifier: $0).firstMatch }
            for (previous, next) in zip(orderedItems, orderedItems.dropFirst()) {
                XCTAssertLessThan(previous.frame.minY, next.frame.minY, "Keep the requested menu order")
            }
            assertAboveFooter(version, in: app, name: "My-inline-about-\(appearance)")
            for identifier in ["settings-terms", "settings-privacy"] {
                app.buttons[identifier].tap()
                XCTAssertTrue(app.scrollViews["legal-scroll"].waitForExistence(timeout: 5))
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertTrue(form.exists, "One back action returns directly to My")
            }
            for _ in 0..<6 where !size.isHittable { form.swipeDown() }
            XCTAssertTrue(size.isHittable, "Back navigation returns to the concise page")
            app.terminate()
        }
    }
    func testVersionBadgeReopensUpdateAfterDismissal() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_UPDATE"] = "available"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", "system"]
            app.launch()
            let later = app.buttons["稍后"]
            XCTAssertTrue(later.waitForExistence(timeout: 15))
            later.tap()
            XCTAssertTrue(later.waitForNonExistence(timeout: 5))
            app.buttons["nav-2"].tap()
            let version = app.buttons["settings-version"]
            scrollToEnd(app.scrollViews["settings-scroll"]) { version }
            XCTAssertTrue(version.label.contains("新版本"))
            XCTAssertFalse(app.buttons["settings-check-update"].exists)
            assertAboveFooter(version, in: app, name: "My-version-badge-\(appearance)")
            version.tap()
            XCTAssertTrue(later.waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["🎉 InfoHub v9999.0 已发布"].exists)
            XCTAssertTrue(app.staticTexts["版本更新测试"].exists)
            XCTAssertTrue(app.descendants(matching: .any)["前往 App Store"].firstMatch.isHittable)
            capture(app, "Update-dialog-\(appearance)")
            later.tap()
            XCTAssertTrue(later.waitForNonExistence(timeout: 5))
            XCTAssertTrue(version.label.contains("新版本"))
            app.terminate()
        }
    }
    func testRequiredUpdateOnlyOffersAppStore() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_UPDATE"] = "required"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launch()
        XCTAssertTrue(app.staticTexts["请更新至 InfoHub v9999.0"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["稍后"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["前往 App Store"].firstMatch.isHittable)
        XCTAssertFalse(app.buttons["nav-2"].isHittable)
        capture(app, "Update-dialog-required")
    }
    func testLegalReadingLayoutAndCompleteDocument() {
        let app = XCUIApplication()
        for (appearance, largeText) in [("light", false), ("dark", false), ("dark", true)] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", "system"]
            if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
            app.launch()
            waitUntilHittable(app.buttons["nav-2"])
            app.buttons["nav-2"].tap()
            let settings = app.scrollViews["settings-scroll"]
            for (kind, title) in [("terms", "用户服务协议"), ("privacy", "隐私政策")] {
                let entry = app.buttons["settings-\(kind)"]
                scrollToEnd(settings) { app.buttons["settings-version"] }
                entry.tap()
                let scroll = app.scrollViews["legal-scroll"]
                XCTAssertTrue(scroll.waitForExistence(timeout: 5))
                let heading = app.staticTexts["legal-title"]
                XCTAssertEqual(heading.label, title)
                XCTAssertTrue(heading.isHittable)
                // Native selectable text outsets its accessibility hit frame beyond the glyphs.
                // Keep that frame on screen; screenshots verify the 24pt reading inset.
                XCTAssertGreaterThanOrEqual(heading.frame.minX, app.frame.minX)
                XCTAssertLessThanOrEqual(heading.frame.maxX, app.frame.maxX)
                let name = "Legal-\(kind)-\(appearance)\(largeText ? "-accessibility" : "")"
                capture(app, name + "-top")
                let end = app.staticTexts["legal-end"]
                scrollToEnd(scroll) { end }
                XCTAssertTrue(end.isHittable)
                XCTAssertGreaterThanOrEqual(end.frame.minX, app.frame.minX)
                XCTAssertLessThanOrEqual(end.frame.maxX, app.frame.maxX)
                assertAboveFooter(end, in: app, name: name + "-bottom")
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertTrue(settings.exists, "Back returns to the original settings page")
            }
            app.terminate()
        }
    }
    func testSettingsPreferencesAtAccessibilityTextSize() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", "system", "-native.feedDensity", "standard",
                                   "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launch()
            waitUntilHittable(app.buttons["nav-2"])
            app.buttons["nav-2"].tap()
            capture(app, "My-refined-accessibility-\(appearance)-account")
            let form = app.scrollViews["settings-scroll"]
            XCTAssertFalse(app.buttons["density-picker"].exists)
            assertReadingControls(app, appearance: appearance)
            capture(app, "My-refined-accessibility-\(appearance)-preferences")
            let version = app.descendants(matching: .any).matching(identifier: "settings-version").firstMatch
            scrollToEnd(form) { version }
            assertAboveFooter(version, in: app, name: "My-refined-accessibility-\(appearance)-bottom")
            app.terminate()
        }
    }
    func testLoginAtAccessibilityTextSize() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN"] = "success"
        app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "sina", "-native.readingSize", "system",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        waitUntilHittable(app.buttons["nav-2"])
        app.buttons["nav-2"].tap()
        let login = app.buttons["使用邮箱登录"]
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        for _ in 0..<4 where !login.isHittable { app.scrollViews["settings-scroll"].swipeUp() }
        XCTAssertTrue(login.isHittable)
        login.tap()
        let form = app.scrollViews["login-scroll"]
        let email = app.textFields["login-email"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        for _ in 0..<5 where !email.isHittable { form.swipeUp() }
        XCTAssertTrue(email.isHittable)
        XCTAssertGreaterThanOrEqual(email.frame.minX, app.frame.minX + 16)
        XCTAssertLessThanOrEqual(email.frame.maxX, app.frame.maxX - 16)
        capture(app, "Login-accessibility-fields")
        email.tap()
        email.typeText("preview@example.com")
        XCTAssertLessThanOrEqual(email.frame.maxY, app.keyboards.firstMatch.frame.minY)
        dismissLoginKeyboard(in: app)
        let send = app.buttons["login-send-code"]
        // A partly clipped button can already be hittable. Require its whole frame.
        for _ in 0..<6 {
            if send.isHittable && send.frame.maxY <= app.frame.maxY - 16 { break }
            form.swipeUp()
        }
        XCTAssertTrue(send.isHittable)
        XCTAssertFalse(send.isEnabled)
        XCTAssertLessThanOrEqual(send.frame.maxY, app.frame.maxY - 16)
        capture(app, "Login-accessibility-action")
        let consent = app.buttons["login-consent"]
        for _ in 0..<6 where !consent.isHittable { form.swipeDown() }
        consent.tap()
        for _ in 0..<6 where !send.isHittable { form.swipeUp() }
        send.tap()
        let code = app.textFields["login-code-0"]
        waitUntilHittable(code)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertLessThanOrEqual(code.frame.maxY, app.keyboards.firstMatch.frame.minY)
        app.typeText("123456")
        let lastDigit = app.textFields["login-code-5"]
        XCTAssertLessThanOrEqual(lastDigit.frame.maxY, app.keyboards.firstMatch.frame.minY)
        dismissLoginKeyboard(in: app)
        let submit = app.buttons["login-submit"]
        for _ in 0..<6 {
            if submit.isHittable && submit.frame.maxY <= app.frame.maxY - 16 { break }
            form.swipeUp()
        }
        XCTAssertTrue(submit.isEnabled)
        XCTAssertLessThanOrEqual(submit.frame.maxY, app.frame.maxY - 16)
        capture(app, "Login-accessibility-code")
        app.buttons["login-close"].tap()
    }
    func testLoginLayoutKeyboardConsentAndLegalNavigation() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", "system"]
            app.launch()
            waitUntilHittable(app.buttons["nav-2"])
            app.buttons["nav-2"].tap()
            app.buttons["使用邮箱登录"].tap()
            let email = app.textFields["login-email"]
            let consent = app.buttons["login-consent"]
            let send = app.buttons["login-send-code"]
            waitUntilHittable(email)
            XCTAssertTrue(app.staticTexts["登录 InfoHub"].exists)
            XCTAssertFalse(app.staticTexts["你的阅读，\n随你同行。"].exists, "Keep login free of the old marketing block")
            XCTAssertFalse(app.textFields["login-code-0"].exists, "Only request email in the first step")
            XCTAssertFalse(app.buttons["login-submit"].exists)
            XCTAssertFalse(app.staticTexts["无需密码，使用邮箱验证码。"].exists)
            let explanation = app.staticTexts["login-consent-explanation"]
            let registrationNote = app.staticTexts["login-registration-note"]
            XCTAssertEqual(explanation.label, "我已阅读并同意")
            XCTAssertFalse(registrationNote.exists)
            XCTAssertFalse(app.staticTexts["新邮箱验证后将自动注册。"].exists)
            let terms = app.buttons["login-terms"]
            let privacy = app.buttons["login-privacy"]
            XCTAssertEqual(terms.label, "《服务协议》")
            XCTAssertEqual(privacy.label, "《隐私政策》")
            XCTAssertGreaterThanOrEqual(terms.frame.height, 44)
            XCTAssertGreaterThanOrEqual(privacy.frame.height, 44)
            XCTAssertEqual(explanation.frame.midY, terms.frame.midY, accuracy: 2, "Keep the consent explanation and terms on one line")
            XCTAssertEqual(terms.frame.midY, privacy.frame.midY, accuracy: 2, "Keep both legal links on that same line")
            XCTAssertLessThanOrEqual(privacy.frame.maxX, app.frame.maxX - 16)
            let form = app.scrollViews["login-scroll"]
            if form.frame.height > 600 {
                XCTAssertGreaterThanOrEqual(app.staticTexts["登录 InfoHub"].frame.minY - form.frame.minY, 60,
                                            "Give the login form breathing room on a tall sheet")
            }
            XCTAssertTrue(send.isHittable, "Primary action should be visible without scrolling before editing")
            XCTAssertEqual(send.label, "发送验证码")
            XCTAssertGreaterThanOrEqual(send.frame.width, email.frame.width)
            XCTAssertEqual(send.frame.midX, email.frame.midX, accuracy: 1)
            XCTAssertGreaterThanOrEqual(send.frame.height, 44)
            XCTAssertFalse(send.isEnabled)
            XCTAssertEqual(consent.value as? String, "未同意")
            capture(app, "Login-\(appearance)-initial")
            email.tap()
            email.typeText("design-preview@example.com")
            XCTAssertTrue(app.keyboards.firstMatch.exists)
            XCTAssertLessThanOrEqual(email.frame.maxY, app.keyboards.firstMatch.frame.minY, "Keep the active field above the keyboard")
            capture(app, "Login-\(appearance)-keyboard")
            dismissLoginKeyboard(in: app)
            XCTAssertFalse(send.isEnabled, "An email alone must not bypass consent")
            consent.tap()
            XCTAssertEqual(consent.value as? String, "已同意")
            XCTAssertTrue(send.isEnabled)
            capture(app, "Login-\(appearance)-ready")
            // Only inspect enabled states. Never send email or submit credentials to production.
            for link in ["login-terms", "login-privacy"] {
                app.buttons[link].tap()
                XCTAssertTrue(app.scrollViews["legal-scroll"].waitForExistence(timeout: 5))
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertEqual(email.value as? String, "design-preview@example.com", "Legal navigation must preserve form input")
                XCTAssertEqual(consent.value as? String, "已同意")
            }
            consent.tap()
            XCTAssertFalse(send.isEnabled)
            app.buttons["login-close"].tap()
            XCTAssertTrue(app.buttons["nav-2"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }
    func testLoginTwoStepCodeAndBackNavigation() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for appearance in ["light", "dark"] {
            app.launchEnvironment["INFOHUB_UI_TEST_SLOW_DELIVERY"] = appearance == "light" ? "1" : "0"
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", "system"]
            app.launch()
            waitUntilHittable(app.buttons["nav-2"])
            app.buttons["nav-2"].tap()
            app.buttons["使用邮箱登录"].tap()
            let email = app.textFields["login-email"]
            waitUntilHittable(email)
            email.tap(); email.typeText("preview@example.com")
            dismissLoginKeyboard(in: app)
            app.buttons["login-consent"].tap()
            let send = app.buttons["login-send-code"]
            let readyFrame = send.frame
            send.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
            if appearance == "light" {
                XCTAssertEqual(send.label, "正在发送")
                XCTAssertFalse(send.isEnabled)
                XCTAssertEqual(send.frame.height, readyFrame.height, accuracy: 1)
                capture(app, "Login-sending")
            }
            let code = app.textFields["login-code-0"]
            waitUntilHittable(code)
            XCTAssertFalse(email.exists)
            XCTAssertFalse(app.staticTexts["login-registration-note"].exists, "Keep the code step focused on verification")
            XCTAssertTrue(app.staticTexts["输入验证码"].exists)
            XCTAssertTrue(app.staticTexts["已发送至 preview@example.com"].exists)
            XCTAssertTrue(app.keyboards.firstMatch.exists, "Focus the native numeric field after sending")
            XCTAssertLessThanOrEqual(code.frame.maxY, app.keyboards.firstMatch.frame.minY)
            app.typeText("123")
            XCTAssertFalse(app.buttons["login-submit"].isEnabled, "Require all six digits")
            app.typeText("456")
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: app.buttons["login-submit"])
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
            for index in 0..<6 {
                XCTAssertEqual(app.textFields["login-code-\(index)"].value as? String, String(index + 1))
            }
            XCTAssertFalse(app.buttons["login-resend-code"].isEnabled, "Preserve the resend cooldown")
            XCTAssertEqual(app.buttons["login-submit"].frame.width, readyFrame.width, accuracy: 1)
            capture(app, "Login-code-\(appearance)-keyboard")
            dismissLoginKeyboard(in: app)
            capture(app, "Login-code-\(appearance)-ready")
            app.buttons["login-back-email"].tap()
            XCTAssertEqual(email.value as? String, "preview@example.com")
            XCTAssertEqual(app.buttons["login-consent"].value as? String, "已同意")
            XCTAssertEqual(app.buttons["login-send-code"].label, "输入验证码", "Resume the sent code without another email")
            app.buttons["login-send-code"].tap()
            waitUntilHittable(code)
            XCTAssertFalse(app.buttons["login-submit"].isEnabled, "Discard code when changing email")
            app.typeText("123456")
            dismissLoginKeyboard(in: app)
            app.buttons["login-submit"].tap()
            XCTAssertTrue(app.buttons["nav-2"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }
    func testLoginDeliveryAndAuthenticationErrors() {
        let app = XCUIApplication()
        for fixture in ["send-error", "sign-in-error"] {
            app.launchEnvironment["INFOHUB_UI_TEST_LOGIN"] = fixture
            app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sina", "-native.readingSize", "system"]
            app.launch()
            waitUntilHittable(app.buttons["nav-2"])
            app.buttons["nav-2"].tap()
            app.buttons["使用邮箱登录"].tap()
            let email = app.textFields["login-email"]
            waitUntilHittable(email)
            email.tap(); email.typeText("preview@example.com")
            dismissLoginKeyboard(in: app)
            app.buttons["login-consent"].tap()
            app.buttons["login-send-code"].tap()
            if fixture == "send-error" {
                XCTAssertTrue(app.staticTexts["login-error"].waitForExistence(timeout: 5))
                XCTAssertTrue(email.exists)
                XCTAssertFalse(app.textFields["login-code-0"].exists)
                XCTAssertTrue(app.buttons["login-send-code"].isEnabled)
            } else {
                let code = app.textFields["login-code-0"]
                waitUntilHittable(code)
                app.typeText("123456")
                dismissLoginKeyboard(in: app)
                app.buttons["login-submit"].tap()
                XCTAssertTrue(app.staticTexts["login-error"].waitForExistence(timeout: 5))
                XCTAssertTrue(code.exists)
                for index in 0..<6 {
                    XCTAssertEqual(app.textFields["login-code-\(index)"].value as? String, String(index + 1))
                }
                XCTAssertTrue(app.buttons["login-submit"].isEnabled)
            }
            capture(app, "Login-\(fixture)")
            app.terminate()
        }
    }
    func testVerificationDigitEditingAndBackspace() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_LOGIN"] = "success"
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sina", "-native.readingSize", "system"]
        app.launch()
        waitUntilHittable(app.buttons["nav-2"])
        app.buttons["nav-2"].tap()
        app.buttons["使用邮箱登录"].tap()
        let email = app.textFields["login-email"]
        waitUntilHittable(email)
        email.tap(); email.typeText("preview@example.com")
        dismissLoginKeyboard(in: app)
        app.buttons["login-consent"].tap()
        app.buttons["login-send-code"].tap()
        waitUntilHittable(app.textFields["login-code-0"])
        XCTAssertEqual(app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'login-code-' ")).count, 6)
        app.typeText("123456")
        app.textFields["login-code-2"].tap()
        app.typeText("9")
        XCTAssertEqual(app.textFields["login-code-2"].value as? String, "9")
        XCTAssertEqual(app.textFields["login-code-3"].value as? String, "4", "Changing one digit preserves the next one")
        app.textFields["login-code-3"].tap()
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(app.textFields["login-code-3"].value as? String ?? "", "")
        XCTAssertFalse(app.buttons["login-submit"].isEnabled)
        app.textFields["login-code-3"].tap()
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(app.textFields["login-code-2"].value as? String ?? "", "", "Backspace from an empty digit clears the previous one")
        XCTAssertEqual(app.textFields["login-code-4"].value as? String, "5")
        app.typeText("34")
        XCTAssertTrue(app.buttons["login-submit"].isEnabled)
        for index in 0..<6 { XCTAssertEqual(app.textFields["login-code-\(index)"].value as? String, String(index + 1)) }
        dismissLoginKeyboard(in: app)
        capture(app, "Login-six-digits-edited")
        app.buttons["login-close"].tap()
    }
    func testChannelErrorAndRetry() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "channel-error"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.selectedChannel", "featured", "-native.syncEnabled", "NO",
                               "-native.lastPodcast", "{}", "-native.appearance", "light",
                               "-native.overview.owner", "fixture-\(UUID().uuidString)"]
        app.launch()
        let tabs = ["featured", "fixture-rss", "zhihu", "sspai", "36kr", "nnGroup", "history", "arena",
                    "tiobe", "github", "artificialAnalysis", "codexRadar", "stock", "polymarket", "preciousMetals",
                    "applePodcasts", "xiaoyuzhou", "bilibili", "doubanMovie", "sina"]
        var centerY: CGFloat?
        for code in tabs {
            if code != tabs.first { swipeChannel(app, left: true) }
            let feed = app.scrollViews["feed-\(code)"].firstMatch
            let retry = feed.buttons["channel-retry"].firstMatch
            waitUntilHittable(retry)
            XCTAssertTrue(retry.label.contains("Oops, 加载失败"), code)
            if let centerY {
                XCTAssertEqual(retry.frame.midY, centerY, accuracy: 2, code)
            } else {
                centerY = retry.frame.midY
            }
            if ["featured", "fixture-rss", "github", "polymarket", "preciousMetals", "sina"].contains(code) {
                capture(app, "Centered-error-\(code)")
            }
            XCTAssertFalse(app.alerts.firstMatch.exists, code)
        }
        let retry = app.scrollViews["feed-sina"].buttons["channel-retry"].firstMatch
        retry.tap()
        waitUntilHittable(app.staticTexts["sina-title-0"].firstMatch)
        XCTAssertFalse(retry.exists)
    }

    func testWeiboLongHeadlineStaysOnOneLine() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_WEIBO"] = "1"
        app.launchArguments = ["-native.selectedChannel", "sina", "-native.readingSize", "large", "-native.syncEnabled", "NO"]
        app.launch()

        let longTitle = app.staticTexts["sina-title-0"].firstMatch
        let shortTitle = app.staticTexts["sina-title-1"].firstMatch
        let heat = app.staticTexts["sina-heat-0"].firstMatch
        waitUntilHittable(longTitle)
        XCTAssertTrue(shortTitle.exists)
        XCTAssertTrue(heat.exists)
        XCTAssertTrue(longTitle.label.hasSuffix("热度数字完整保留在右侧"), "Keep the full headline available to VoiceOver")
        XCTAssertEqual(longTitle.frame.height, shortTitle.frame.height, accuracy: 1)
        XCTAssertLessThan(longTitle.frame.maxX, heat.frame.minX)
        XCTAssertEqual(longTitle.frame.midY, heat.frame.midY, accuracy: 1)
        capture(app, "Weibo-one-line-headline")
    }

    func testWeiboEditorialHierarchyAndBottomClearance() {
        let app = XCUIApplication()
        for (appearance, size, contentSize, density) in [("light", "system", "", "standard"), ("dark", "system", "", "standard"), ("light", "large", "", "standard"), ("dark", "system", "UICTContentSizeCategoryAccessibilityXXXL", "standard"), ("light", "system", "", "compact"), ("light", "system", "", "spacious")] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", size, "-native.feedDensity", density]
            if !contentSize.isEmpty { app.launchArguments += ["-UIPreferredContentSizeCategoryName", contentSize] }
            app.launch()
            let first = app.buttons["news-sina-0"].firstMatch
            waitUntilHittable(first)
            let title = app.staticTexts["sina-title-0"].firstMatch
            let heat = app.staticTexts["sina-heat-0"].firstMatch
            let rank = app.staticTexts["sina-rank-0"].firstMatch
            XCTAssertTrue(title.exists)
            XCTAssertTrue(heat.exists)
            XCTAssertTrue(rank.exists)
            XCTAssertEqual(rank.label, "第 1 名", "Unboxed numbers keep the spoken rank clear")
            XCTAssertGreaterThanOrEqual(app.buttons["tab-sina"].frame.height, 44, "Smaller selection plates retain the channel touch target")
            for index in 0..<3 {
                XCTAssertGreaterThanOrEqual(app.buttons["nav-\(index)"].frame.height, 44, "Smaller selection plates retain navigation touch targets")
                XCTAssertGreaterThanOrEqual(app.buttons["nav-\(index)"].frame.width, 44, "The selection plate must not shrink the tappable navigation cell")
            }
            XCTAssertTrue(heat.label.hasPrefix("热度，"), "The visually simplified metric still explains itself to VoiceOver")
            XCTAssertGreaterThanOrEqual(title.frame.minX, app.frame.minX + 20)
            XCTAssertLessThanOrEqual(title.frame.maxX, app.frame.maxX - 20)
            XCTAssertGreaterThanOrEqual(first.frame.height, 44)
            if contentSize.isEmpty {
                let secondTitle = app.staticTexts["sina-title-1"].firstMatch
                XCTAssertTrue(secondTitle.exists)
                XCTAssertLessThanOrEqual(secondTitle.frame.minY - title.frame.maxY, density == "spacious" ? 52 : 36,
                                         "Keep headline-to-headline whitespace compact without reducing the tap target")
                XCTAssertEqual(heat.frame.midY, title.frame.midY, accuracy: 1, "One-line counts align with the headline")
                let fourthTitle = app.staticTexts["sina-title-3"].firstMatch
                let fourthHeat = app.staticTexts["sina-heat-3"].firstMatch
                let fourthRank = app.staticTexts["sina-rank-3"].firstMatch
                XCTAssertTrue(fourthTitle.exists)
                XCTAssertGreaterThan(title.frame.minX, rank.frame.maxX, "Ranks form a separate leading column")
                XCTAssertEqual(fourthTitle.frame.minX, title.frame.minX, accuracy: 1, "Every story shares the same headline column")
                XCTAssertEqual(fourthRank.frame.minX, rank.frame.minX, accuracy: 1)
                XCTAssertEqual(fourthRank.frame.width, rank.frame.width, accuracy: 1, "All rank numbers share the same column width")
                XCTAssertEqual(fourthRank.frame.height, rank.frame.height, accuracy: 1)
                XCTAssertGreaterThan(heat.frame.minX, title.frame.maxX, "Heat uses the trailing column, without overlapping the headline")
                XCTAssertEqual(heat.frame.maxX, first.frame.maxX, accuracy: 1, "Use the right edge instead of leaving it empty")
                XCTAssertGreaterThan(fourthHeat.frame.minX, fourthTitle.frame.maxX)
                XCTAssertEqual(fourthHeat.frame.maxX, heat.frame.maxX, accuracy: 1, "All heat values share the same trailing edge")
                XCTAssertLessThan(first.frame.height, 112, "Top stories should not become oversized hero cards")
            } else {
                XCTAssertLessThan(rank.frame.maxY, title.frame.minY, "Accessibility sizes reclaim the full headline width")
                XCTAssertGreaterThan(heat.frame.minY, title.frame.maxY, "Large accessibility text keeps the metric below the full-width headline")
                XCTAssertEqual(heat.frame.minX, title.frame.minX, accuracy: 1)
            }
            capture(app, "Weibo-editorial-\(appearance)-\(size)-\(density)-\(contentSize.isEmpty ? "normal" : "accessibility")")
            let feed = app.scrollViews["feed-sina"]
            let lastItem = { self.lastNewsItem(app, channel: "sina", fallback: feed) }
            scrollToEnd(feed, lastItem: lastItem)
            assertAboveFooter(lastItem(), in: app, name: "Weibo-editorial-bottom-\(appearance)-\(size)-\(density)-\(contentSize.isEmpty ? "normal" : "accessibility")")
            app.terminate()
        }
    }
    func testFloatingNavigationOverScrollingContent() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_ANALYSIS"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "artificialAnalysis",
                                   "-native.readingSize", "system", "-native.syncEnabled", "NO"]
            app.launch()
            let menu = app.buttons["channel-menu"]
            let tab = app.buttons["tab-artificialAnalysis"]
            let discover = app.buttons["nav-0"]
            waitUntilHittable(app.buttons["analysis-marker-2"].firstMatch)
            let menuFrame = menu.frame
            let footerFrame = discover.frame
            XCTAssertTrue(tab.isSelected)
            XCTAssertTrue(discover.isSelected)
            capture(app, "Floating-navigation-\(appearance)")

            app.scrollViews["feed-artificialAnalysis"].swipeUp()
            let back = app.buttons["back-to-top-artificialAnalysis"]
            waitUntilHittable(back)
            for control in [menu, tab, back, discover] {
                XCTAssertTrue(control.isHittable, control.identifier)
                XCTAssertGreaterThanOrEqual(control.frame.height, 44)
            }
            XCTAssertEqual(menu.frame, menuFrame)
            XCTAssertEqual(discover.frame, footerFrame)
            XCTAssertLessThan(back.frame.maxY, footerFrame.minY)
            capture(app, "Floating-navigation-scrolled-\(appearance)")
            back.tap()
            XCTAssertTrue(back.waitForNonExistence(timeout: 5))
            let overview = channelMenuItem(app, channel: "featured")
            menu.tap()
            XCTAssertTrue(overview.waitForExistence(timeout: 5))
            capture(app, "Channel-menu-after-scrolling-\(appearance)")
            overview.tap()
            XCTAssertTrue(app.buttons["overview-edit"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["tab-featured"].isSelected)
            app.terminate()
        }
    }

    func testReadingSurfacesReachBottomEdge() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.feedDensity", "standard"]
            app.launch()
            XCTAssertTrue(app.buttons["nav-0"].waitForExistence(timeout: 15))
            for (tab, identifier) in [(0, "feed-sina"), (1, "subscriptions-scroll"), (2, "settings-scroll")] {
                app.buttons["nav-\(tab)"].tap()
                let surface = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
                XCTAssertTrue(surface.waitForExistence(timeout: 5))
                XCTAssertEqual(surface.frame.minX, app.frame.minX, accuracy: 1)
                XCTAssertEqual(surface.frame.maxX, app.frame.maxX, accuracy: 1)
                XCTAssertEqual(surface.frame.maxY, app.frame.maxY, accuracy: 1, "Content must continue behind the glass and home indicator")
                capture(app, "Edge-to-edge-\(appearance)-\(identifier)")
            }
            app.terminate()
        }
    }
    func testPinchDoesNotOpenChannelOverview() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.selectedChannel", "sina", "-native.syncEnabled", "NO"]
        app.launch()
        let first = app.buttons["news-sina-0"].firstMatch
        waitUntilHittable(first)
        first.pinch(withScale: 0.55, velocity: -1)
        XCTAssertFalse(app.scrollViews["channel-overview"].exists)
        XCTAssertTrue(app.buttons["tab-sina"].isSelected)
        XCTAssertTrue(app.buttons["channel-menu"].exists)
    }
    func testStandardListSpacingIgnoresSavedDensity() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sspai", "-native.feedDensity", "standard", "-native.readingSize", "system"]
        app.launch()
        let first = app.buttons["news-sspai-0"].firstMatch
        waitUntilHittable(first)
        let standardHeight = first.frame.height
        app.buttons["nav-2"].tap()
        XCTAssertFalse(app.buttons["density-picker"].exists)
        XCTAssertFalse(app.staticTexts["列表间距"].exists)
        app.buttons["nav-0"].tap()
        waitUntilHittable(first)
        XCTAssertEqual(first.frame.height, standardHeight, accuracy: 1)
        app.terminate()
        for legacy in ["compact", "spacious"] {
            app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sspai", "-native.readingSize", "system", "-native.feedDensity", legacy]
            app.launch()
            waitUntilHittable(first)
            waitForDensity("标准", app: app)
            XCTAssertEqual(first.frame.height, standardHeight, accuracy: 1)
            app.terminate()
        }
    }
    func testSspaiOriginalLayoutAndAccessibleReading() {
        let app = XCUIApplication()
        for (appearance, readingSize, accessibility) in [("light", "system", false), ("dark", "system", false), ("light", "large", false), ("light", "system", true)] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sspai", "-native.feedDensity", "standard", "-native.readingSize", readingSize]
            if accessibility { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
            app.launch()
            let first = app.buttons["news-sspai-0"].firstMatch
            waitUntilHittable(first)
            let title = app.staticTexts["sspai-title-0"]
            XCTAssertTrue(title.exists)
            XCTAssertEqual(title.frame.minX - first.frame.minX, accessibility ? 0 : 146, accuracy: 1)
            XCTAssertLessThanOrEqual(title.frame.maxX, app.frame.maxX - 20)
            let metadata = app.descendants(matching: .any).matching(identifier: "sspai-metadata-0").firstMatch
            XCTAssertTrue(metadata.exists)
            XCTAssertTrue(metadata.label.contains("点赞"))
            XCTAssertTrue(metadata.label.contains("评论"))
            XCTAssertLessThanOrEqual(metadata.frame.maxX, first.frame.maxX + 1)
            capture(app, "Sspai-original-\(appearance)-\(readingSize)-\(accessibility ? "accessibility" : "regular")")
            if appearance == "light", readingSize == "system", !accessibility {
                let feed = app.scrollViews["feed-sspai"]
                scrollToEnd(feed) { self.lastNewsItem(app, channel: "sspai", fallback: first) }
                assertAboveFooter(lastNewsItem(app, channel: "sspai", fallback: first), in: app, name: "Sspai-original-footer")
            }
            app.terminate()
        }
    }
    func testGithubInlineGrowthAndCompactMetadata() {
        let app = XCUIApplication()
        for (appearance, readingSize, accessibility) in [("light", "system", false), ("dark", "system", false), ("light", "large", false), ("dark", "system", true)] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "github", "-native.readingSize", readingSize]
            if accessibility { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
            app.launch()
            waitUntilHittable(app.buttons["github-daily-0"].firstMatch)
            let heading = app.descendants(matching: .any)["github-heading"].firstMatch
            let picker = app.segmentedControls["github-period"]
            if accessibility { XCTAssertGreaterThan(picker.frame.minY, heading.frame.maxY) }
            else { XCTAssertEqual(heading.frame.midY + 6, picker.frame.midY, accuracy: 3, "Only the heading and subtitle move upward") }
            for (period, title, caption) in [("daily", "日榜", "今日新增"), ("weekly", "周榜", "本周新增"), ("monthly", "月榜", "本月新增")] {
                if period != "daily" {
                    if accessibility { break }
                    app.segmentedControls["github-period"].buttons[title].tap()
                }
                let growth = app.descendants(matching: .any)["github-growth-\(period)-0"].firstMatch
                if accessibility {
                    let feed = app.scrollViews["feed-github"]
                    let footerTop = app.buttons["mini-player"].exists ? app.buttons["mini-player"].frame.minY : app.buttons["nav-0"].frame.minY
                    for _ in 0..<8 where !growth.isHittable || growth.frame.maxY > footerTop - 18 { feed.swipeUp() }
                    XCTAssertGreaterThanOrEqual(growth.frame.minY, app.buttons["channel-menu"].frame.maxY + 4)
                    XCTAssertLessThanOrEqual(growth.frame.maxY, footerTop - 18)
                }
                waitUntilHittable(growth)
                XCTAssertTrue(growth.label.contains(caption))
                XCTAssertTrue(growth.label.contains("星"), "Preserve the metric's VoiceOver meaning")
                XCTAssertLessThanOrEqual(growth.frame.maxX, app.frame.maxX - 16)
                if !accessibility {
                    XCTAssertLessThan(growth.frame.height, readingSize == "large" ? 24 : 20, "Growth count and period must occupy one line")
                }
                capture(app, "GitHub-inline-\(appearance)-\(readingSize)-\(accessibility ? "accessibility" : period)")
            }
            app.terminate()
        }
    }
    func testMarketTabsShareFirstLoadAndKeepCategoryControls() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_MARKET_OVERVIEW"] = "1"
        app.launchEnvironment["INFOHUB_UI_TEST_MARKET_RESPONSE"] = "slow"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.selectedChannel", "preciousMetals", "-native.syncEnabled", "NO",
                               "-native.polymarket.category", "all"]
        app.launch()
        let metals = app.scrollViews["feed-preciousMetals"]
        let loading = metals.descendants(matching: .any)["channel-loading"].firstMatch
        XCTAssertTrue(loading.waitForExistence(timeout: 5))
        let center = loading.frame.midY
        XCTAssertFalse(metals.buttons["metals-1M"].exists)
        waitUntilHittable(metals.buttons["metals-ratios"])
        XCTAssertFalse(loading.exists)
        app.buttons["tab-polymarket"].tap()
        let predictions = app.scrollViews["feed-polymarket"]
        let pending = predictions.descendants(matching: .any)["channel-loading"].firstMatch
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        XCTAssertEqual(pending.frame.midY, center, accuracy: 1)
        XCTAssertFalse(predictions.buttons["polymarket-home"].exists)
        waitUntilHittable(predictions.buttons["polymarket-tech"])
        predictions.buttons["polymarket-tech"].tap()
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        XCTAssertTrue(predictions.buttons["polymarket-all"].isHittable)
        XCTAssertTrue(pending.waitForNonExistence(timeout: 6))
    }

    func testOverviewMarketRetryKeepsOtherBoard() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_MARKET_OVERVIEW"] = "1"
        app.launchEnvironment["INFOHUB_UI_TEST_MARKET_RESPONSE"] = "retry"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.selectedChannel", "featured", "-native.syncEnabled", "NO",
                               "-native.overview.owner", "fixture-\(UUID().uuidString)"]
        app.launch()
        let feed = app.scrollViews["feed-featured"]
        let gold = feed.buttons["featured-metal-shanghai-gold"]
        waitUntilHittable(gold)
        let retry = feed.buttons["featured-retry-polymarket"]
        waitUntilHittable(retry)
        XCTAssertTrue(feed.buttons["featured-open-polymarket"].exists)
        XCTAssertFalse(feed.buttons["featured-polymarket-first"].exists)
        capture(app, "Overview-predictions-retry")
        let quote = gold.label
        retry.tap()
        waitUntilHittable(feed.buttons["featured-polymarket-first"])
        XCTAssertEqual(gold.label, quote)
        XCTAssertFalse(retry.exists)
        capture(app, "Overview-predictions-recovered")
    }

    func testOverviewMarketBoardsAndSettings() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_MARKET_OVERVIEW"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.selectedChannel", "featured", "-native.syncEnabled", "NO",
                               "-native.overview.owner", "fixture-\(UUID().uuidString)"]
        app.launch()
        let gold = app.buttons["featured-metal-shanghai-gold"]
        let silver = app.buttons["featured-metal-shanghai-silver"]
        let event = app.buttons["featured-polymarket-first"]
        waitUntilHittable(event)
        XCTAssertTrue(gold.exists && silver.exists)
        XCTAssertEqual(gold.frame.minY, silver.frame.minY, accuracy: 1)
        XCTAssertGreaterThanOrEqual(silver.frame.minX, gold.frame.maxX)
        XCTAssertTrue(event.label.contains("否") && event.label.contains("99.95%"))
        XCTAssertTrue(event.label.contains("24h $0"))
        XCTAssertTrue(app.buttons["featured-polymarket-third"].exists)
        XCTAssertFalse(app.buttons["featured-polymarket-fourth"].exists)
        app.buttons["overview-edit"].tap()
        app.buttons["overview-expand-热点与市场"].tap()
        let toggle = app.buttons["overview-channel-preciousMetals"]
        waitUntilHittable(toggle)
        XCTAssertTrue(app.buttons["overview-channel-polymarket"].isSelected)
        toggle.tap()
        app.buttons["overview-toggle-preview"].tap()
        let preview = app.scrollViews["overview-preview"]
        XCTAssertTrue(preview.buttons["featured-polymarket-first"].waitForExistence(timeout: 5))
        XCTAssertFalse(preview.buttons["featured-open-preciousMetals"].exists)
        app.buttons["overview-save"].tap()
        waitUntilHittable(event)
        XCTAssertFalse(gold.exists)
        app.buttons["featured-open-polymarket"].tap()
        XCTAssertTrue(app.buttons["tab-polymarket"].isSelected)
        XCTAssertTrue(app.buttons["tab-preciousMetals"].exists)
        app.terminate()
    }

    func testPersonalizeOverviewAndRestoreFromSubscriptions() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_WEIBO"] = "1"
        app.launchEnvironment["INFOHUB_UI_TEST_ANALYSIS"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        app.launchArguments = ["-native.selectedChannel", "featured", "-native.syncEnabled", "NO",
                               "-native.overview.owner", "fixture-\(UUID().uuidString)"]
        app.launch()

        let weibo = app.buttons["featured-open-sina"]
        let edit = app.buttons["overview-edit"]
        let save = app.buttons["overview-save"]
        let headlines = app.buttons["overview-expand-热点与市场"]
        waitUntilHittable(weibo)
        edit.tap()
        waitUntilHittable(headlines)
        XCTAssertFalse(save.isEnabled)
        app.buttons["overview-visible-热点与市场"].tap()
        app.buttons["overview-cancel"].tap()
        waitUntilHittable(weibo)

        edit.tap()
        waitUntilHittable(headlines)
        let titles = app.switches["overview-titles"].firstMatch
        titles.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let technologyRow = app.buttons["overview-expand-开源与技术"]
        let handle = technologyRow.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: 24, dy: 0))
        let first = headlines.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.25))
        handle.press(forDuration: 0.5, thenDragTo: first)
        XCTAssertLessThan(technologyRow.frame.minY, headlines.frame.minY)
        app.buttons["overview-visible-阅读与见闻"].tap()
        headlines.tap()
        let source = app.buttons["overview-channel-sina"]
        waitUntilHittable(source)
        source.tap()
        XCTAssertFalse(source.isSelected)
        capture(app, "Overview-editor")
        app.buttons["overview-toggle-preview"].tap()
        let technology = app.staticTexts["开源与技术"].firstMatch
        let preview = app.scrollViews["overview-preview"]
        XCTAssertTrue(preview.staticTexts["开源与技术"].waitForExistence(timeout: 5))
        XCTAssertFalse(preview.buttons["featured-open-sina"].exists)
        capture(app, "Overview-preview")
        save.tap()
        waitUntilHittable(edit)
        XCTAssertTrue(technology.exists)
        XCTAssertFalse(weibo.exists)
        XCTAssertTrue(app.buttons["tab-sina"].exists, "Overview edits must preserve channel subscriptions")

        app.terminate()
        app.launch()
        waitUntilHittable(app.buttons["featured-open-artificialAnalysis"])
        XCTAssertFalse(weibo.exists)
        XCTAssertTrue(technology.exists)
        capture(app, "Overview-saved")
        app.buttons["nav-1"].tap()
        waitUntilHittable(edit)
        edit.tap()
        waitUntilHittable(headlines)
        XCTAssertLessThan(technologyRow.frame.minY, headlines.frame.minY)
        app.buttons["overview-reset"].tap()
        XCTAssertGreaterThan(technologyRow.frame.minY, headlines.frame.minY)
        save.tap()
        app.buttons["nav-0"].tap()
        waitUntilHittable(weibo)
        XCTAssertFalse(technology.exists)
    }

    // Overview creates a channel's rows when the user reaches that part of the feed.
    private func loadOverviewRow(_ row: XCUIElement, in app: XCUIApplication, goingBack: Bool = false) {
        let feed = app.scrollViews["feed-featured"]
        for _ in 0..<20 {
            if row.exists { return }
            let start = feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: goingBack ? 0.3 : 0.7))
            let end = feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: goingBack ? 0.7 : 0.3))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.15)
        }
        XCTAssertTrue(row.exists)
    }

    func testFeaturedStartsWithChannelsWithoutRepeatedHeadings() {
        let app = XCUIApplication()
        for (appearance, accessibility) in [("light", false), ("dark", false), ("dark", true)] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "featured", "-native.readingSize", "system", "-native.feedDensity", "standard"]
            if accessibility {
                app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            }
            app.launch()
            let first = app.buttons["featured-open-sina"]
            waitUntilHittable(first)
            waitUntilHittable(app.staticTexts["sina-title-0"].firstMatch)
            if appearance == "light" {
                for prefix in ["sina-title-", "zhihu-title-", "sspai-title-", "github-title-daily-"] {
                    let rows = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
                    loadOverviewRow(rows.firstMatch, in: app)
                    XCTAssertEqual(rows.count, prefix == "sina-title-" ? 5 : 4, "Keep the configured live preview count: \(prefix)")
                }
                let back = app.buttons["back-to-top-featured"]
                if back.exists { back.tap() }
                waitUntilHittable(first)
            }
            for title in ["InfoHub", "/ 总览", "热点与市场", "阅读与见闻", "开源与技术", "影音生活", "我的订阅"] {
                XCTAssertFalse(app.staticTexts[title].exists, "Remove repeated page and group headings")
            }
            let rail = app.buttons["channel-menu"]
            XCTAssertGreaterThanOrEqual(first.frame.minY, rail.frame.maxY)
            XCTAssertLessThanOrEqual(first.frame.minY - rail.frame.maxY, 20, "Start directly with the first channel without a blank header")
            XCTAssertGreaterThanOrEqual(first.frame.height, 44)
            XCTAssertEqual(first.label, "查看微博频道")
            XCTAssertTrue(app.buttons["tab-featured"].isSelected)
            for index in 0..<4 {
                let referenceRank = app.staticTexts["sina-rank-\(index)"].firstMatch
                let rank = app.staticTexts["zhihu-rank-\(index)"].firstMatch
                XCTAssertEqual(rank.label, "第 \(index + 1) 名", "Overview ranks use unpadded numbers with clear spoken meaning")
                XCTAssertEqual(rank.frame.minX, referenceRank.frame.minX, accuracy: 1)
                XCTAssertEqual(rank.frame.width, referenceRank.frame.width, accuracy: 1)
                XCTAssertEqual(rank.frame.height, referenceRank.frame.height, accuracy: 1)
                if !accessibility {
                    XCTAssertEqual(app.staticTexts["zhihu-title-\(index)"].firstMatch.frame.minX,
                                   app.staticTexts["sina-title-0"].firstMatch.frame.minX, accuracy: 1,
                                   "Matching rank columns align both channels' headlines")
                }
            }
            if !accessibility {
                var previous: XCUIElement?
                for index in 0..<5 {
                    let title = app.staticTexts["sina-title-\(index)"].firstMatch
                    let heat = app.staticTexts["sina-heat-\(index)"].firstMatch
                    let row = app.buttons.containing(.staticText, identifier: "sina-title-\(index)").firstMatch
                    XCTAssertGreaterThanOrEqual(row.frame.height, 44)
                    XCTAssertEqual(row.frame.height, max(44, max(title.frame.height, heat.frame.height)), accuracy: 1,
                                   "Overview rows keep only the required touch target and wrapped content")
                    if let previous { XCTAssertEqual(row.frame.minY, previous.frame.maxY, accuracy: 1) }
                    previous = row
                }
            }
            capture(app, "Featured-no-headings-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            first.tap()
            waitUntilHittable(app.buttons["news-sina-0"].firstMatch)
            if !accessibility {
                XCTAssertEqual(app.buttons["news-sina-1"].firstMatch.frame.minY - app.buttons["news-sina-0"].firstMatch.frame.maxY,
                               4, accuracy: 1,
                               "Adjacent Weibo rows have 2pt of padding on each side")
            }
            XCTAssertTrue(app.buttons["tab-sina"].isSelected, "Keep each channel's direct entry")
            XCTAssertTrue(app.staticTexts["sina-title-5"].exists, "Do not limit the complete channel feed to five items")
            if !app.buttons["tab-featured"].isSelected { app.buttons["tab-featured"].tap() }
            let zhihu = app.buttons["featured-open-zhihu"]
            let feed = app.scrollViews["feed-featured"]
            let footerTop = app.buttons["mini-player"].exists ? app.buttons["mini-player"].frame.minY : app.buttons["nav-0"].frame.minY
            for _ in 0..<12 where !zhihu.isHittable || zhihu.frame.maxY > footerTop - 44 { feed.swipeUp() }
            waitUntilHittable(zhihu)
            capture(app, "Featured-aligned-ranks-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            zhihu.tap()
            let completeRank = app.staticTexts["zhihu-rank-0"].firstMatch
            XCTAssertTrue(completeRank.waitForExistence(timeout: 10))
            XCTAssertEqual(completeRank.label, "01", "The complete Zhihu channel retains its original rank style")
            capture(app, "Zhihu-preserved-ranks-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            app.terminate()
        }
    }
    func testFeaturedCoversWithLargeReadingSize() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "featured", "-native.readingSize", "large"]
        app.launch()
        waitUntilHittable(app.buttons["featured-open-sina"])
        for channel in ["sspai", "36kr", "nnGroup"] {
            loadOverviewRow(app.buttons["featured-source-\(channel)-0"], in: app)
            for index in 0..<4 {
                let cover = app.buttons["featured-cover-\(channel)-\(index)"]
                // NN/g can publish text-only items; don't manufacture an image for those rows.
                if channel == "nnGroup", !cover.exists { continue }
                XCTAssertTrue(cover.exists)
                let source = app.buttons["featured-source-\(channel)-\(index)"]
                let copy = app.buttons.containing(.staticText, identifier: "\(channel)-title-\(index)").firstMatch
                let visibleTop = source.frame.midY - 8 // The large-reading label is 16pt tall, inside a 44pt target.
                XCTAssertEqual(cover.frame.width, 140, accuracy: 1)
                XCTAssertEqual(cover.frame.height, 140 / 1.5, accuracy: 1, "All summary covers retain 3:2 regardless of text height")
                XCTAssertEqual(cover.frame.midY, (visibleTop + copy.frame.maxY) / 2, accuracy: 1)
                let headline = app.staticTexts["\(channel)-title-\(index)"].firstMatch
                XCTAssertLessThanOrEqual(headline.frame.height, channel == "sspai" ? 58 : 51, "At most two lines at Large")
                XCTAssertLessThanOrEqual(copy.frame.maxX, app.frame.maxX - 19)
                XCTAssertGreaterThanOrEqual(source.frame.height, 44, "Preserve the channel shortcut's touch target")
                if channel == "36kr" {
                    let title = app.staticTexts["36kr-title-\(index)"].firstMatch
                    let metadata = app.descendants(matching: .any).matching(identifier: "36kr-metadata-\(index)").firstMatch
                    XCTAssertGreaterThanOrEqual(metadata.frame.minY, title.frame.maxY)
                    XCTAssertLessThanOrEqual(metadata.frame.minY - title.frame.maxY, 10, "Do not retain height-balancing blank space")
                }
            }
        }
        let source = app.buttons["featured-source-36kr-2"]
        let feed = app.scrollViews["feed-featured"]
        let railBottom = app.buttons["channel-menu"].frame.maxY
        for _ in 0..<20 {
            if source.isHittable && source.frame.minY >= railBottom && source.frame.maxY < app.frame.midY { break }
            if source.frame.minY < railBottom { feed.swipeDown(velocity: .slow) }
            else { feed.swipeUp(velocity: .slow) }
        }
        // Accessibility expands label bounds to the button; verify the actual colored logo pixels instead.
        let screenshot = app.screenshot().image
        let screen = try XCTUnwrap(screenshot.cgImage)
        let scale = CGFloat(screen.width) / app.frame.width
        let crop = try XCTUnwrap(screen.cropping(to: CGRect(x: source.frame.minX * scale, y: source.frame.minY * scale,
                                                           width: 15 * scale, height: source.frame.height * scale)))
        var pixels = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: crop.width, height: crop.height,
                bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        }
        let blueRows = (0..<crop.height).filter { y in
            (0..<crop.width).contains { x in
                let offset = (y * crop.width + x) * 4
                return pixels[offset] < 80 && pixels[offset + 1] > 75 && pixels[offset + 1] < 220 && pixels[offset + 2] > 170
            }
        }
        XCTAssertFalse(blueRows.isEmpty, "The visible 36kr logo must be in the screenshot crop")
        if let top = blueRows.first {
            let visibleTop = source.frame.minY + CGFloat(top) / scale
            let copy = app.buttons.containing(.staticText, identifier: "36kr-title-2").firstMatch
            XCTAssertEqual(app.buttons["featured-cover-36kr-2"].frame.midY,
                           (visibleTop + copy.frame.maxY) / 2, accuracy: 2, "Center on the visible logo through metadata")
        }
        capture(app, "Featured-landscape-covers-large-reading")
    }
    func testFeaturedArticleSourcesAndContinuousLayout() {
        let app = XCUIApplication()
        for (appearance, accessibility) in [("light", false), ("dark", false), ("dark", true)] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "featured", "-native.readingSize", "system", "-native.feedDensity", "standard"]
            if accessibility { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
            app.launch()
            let source = app.buttons["featured-source-sspai-0"]
            waitUntilHittable(app.buttons["featured-open-sina"])
            for channel in ["sspai", "36kr", "nnGroup"] {
                loadOverviewRow(app.buttons["featured-source-\(channel)-0"], in: app)
                XCTAssertFalse(app.buttons["featured-open-\(channel)"].exists, "Article sources belong inside rows, not separate channel headers")
                XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "featured-source-\(channel)-")).count, 4)
                XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "\(channel)-summary-")).count, 0,
                               "Overview article rows omit summaries without removing source, title or metadata")
            }
            let last = app.buttons.containing(.staticText, identifier: "sspai-title-3").firstMatch
            let next = app.buttons["featured-source-36kr-0"]
            loadOverviewRow(last, in: app, goingBack: true)
            XCTAssertTrue(last.exists && next.exists)
            let nextCover = app.buttons["featured-cover-36kr-0"]
            let lastCover = app.buttons["featured-cover-sspai-3"]
            let lastBottom = max(last.frame.maxY, lastCover.exists ? lastCover.frame.maxY : last.frame.maxY)
            let coverHeight = accessibility && nextCover.exists ? nextCover.frame.height + 12 : 0
            let nextTop = accessibility || !nextCover.exists ? next.frame.minY : min(next.frame.minY, nextCover.frame.minY - 14.5)
            XCTAssertGreaterThanOrEqual(nextTop - lastBottom, 0)
            XCTAssertLessThanOrEqual(nextTop - lastBottom, coverHeight + 18,
                                    "Do not add a channel-sized gap beyond the accessibility layout's stacked cover")
            let feed = app.scrollViews["feed-featured"]
            let railBottom = app.buttons["channel-menu"].frame.maxY
            let footerTop = app.buttons["mini-player"].exists ? app.buttons["mini-player"].frame.minY : app.buttons["nav-0"].frame.minY
            let market = app.buttons["featured-open-stock"]
            loadOverviewRow(market, in: app, goingBack: true)
            for _ in 0..<40 {
                if market.isHittable && market.frame.minY >= railBottom + 4 && market.frame.maxY + 240 <= footerTop - 4 { break }
                if market.frame.minY < railBottom + 4 { feed.swipeDown(velocity: .slow) }
                else { feed.swipeUp(velocity: .slow) }
            }
            waitUntilHittable(market)
            XCTAssertEqual(app.buttons.matching(identifier: "featured-stock-map").count, 12,
                           "Show twelve real market sectors: \(app.debugDescription)")
            capture(app, "Featured-market-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            for _ in 0..<40 {
                if source.isHittable && source.frame.minY >= railBottom + 4 && source.frame.maxY <= footerTop - 160 { break }
                if source.frame.minY < railBottom + 4 { feed.swipeDown(velocity: .slow) }
                else { feed.swipeUp(velocity: .slow) }
            }
            waitUntilHittable(source)
            XCTAssertGreaterThanOrEqual(source.frame.width, 44)
            XCTAssertGreaterThanOrEqual(source.frame.height, 44)
            XCTAssertEqual(source.label, "查看少数派频道")
            for channel in ["sspai", "36kr", "nnGroup"] {
                let badge = app.buttons["featured-source-\(channel)-0"]
                loadOverviewRow(badge, in: app)
                let title = app.staticTexts["\(channel)-title-0"].firstMatch
                XCTAssertEqual(badge.frame.minX, title.frame.minX, accuracy: 1, "The source belongs in the headline column")
                XCTAssertLessThanOrEqual(badge.frame.maxY, title.frame.minY + 1, "Place the source above its headline, as in the extension")
            }
            loadOverviewRow(next, in: app, goingBack: true)
            for index in 0..<4 {
                let metadata = app.descendants(matching: .any).matching(identifier: "36kr-metadata-\(index)").firstMatch
                XCTAssertTrue(metadata.exists)
                XCTAssertFalse(metadata.label.contains("#"), "Do not display the board label in news metadata")
                XCTAssertNotNil(metadata.label.range(of: #"\d{2}:\d{2}"#, options: .regularExpression), "Keep the publication time")
            }
            if !accessibility {
                for channel in ["sspai", "36kr"] {
                    loadOverviewRow(app.buttons["featured-source-\(channel)-0"], in: app, goingBack: channel == "sspai")
                    for index in 0..<4 {
                        let badge = app.buttons["featured-source-\(channel)-\(index)"]
                        let cover = app.buttons["featured-cover-\(channel)-\(index)"]
                        XCTAssertTrue(cover.exists)
                        let visibleTop = badge.frame.midY - 7.5 // Standard 15pt visible source label.
                        XCTAssertEqual(cover.frame.width, 140, accuracy: 1, "Overview covers share the extension's landscape dimensions")
                        let copy = app.buttons.containing(.staticText, identifier: "\(channel)-title-\(index)").firstMatch
                        XCTAssertEqual(cover.frame.midY, (visibleTop + copy.frame.maxY) / 2, accuracy: 1)
                        XCTAssertEqual(cover.frame.height, 140 / 1.5, accuracy: 1,
                                       "The cover must not expand with its text column")
                    }
                }
            }
            if !source.isHittable {
                app.buttons["back-to-top-featured"].tap()
                waitUntilHittable(app.buttons["featured-open-sina"])
                loadOverviewRow(source, in: app)
                for _ in 0..<10 {
                    if source.isHittable && source.frame.maxY <= footerTop - 160 { break }
                    feed.swipeUp(velocity: .slow)
                }
            }
            capture(app, "Featured-integrated-articles-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            if appearance == "light", !accessibility {
                for entry in [app.staticTexts["sspai-title-0"].firstMatch, app.buttons["featured-cover-sspai-0"]] {
                    waitUntilHittable(entry)
                    entry.tap()
                    XCTAssertTrue(app.buttons["reader-share"].waitForExistence(timeout: 5))
                    app.navigationBars.buttons.firstMatch.tap()
                    waitUntilHittable(source)
                    XCTAssertTrue(app.buttons["tab-featured"].isSelected, "Reading must not activate the source shortcut")
                }
            }
            source.tap()
            XCTAssertTrue(app.buttons["tab-sspai"].isSelected)
            waitUntilHittable(app.staticTexts["sspai-title-0"].firstMatch)
            app.buttons["tab-featured"].tap()
            waitUntilHittable(source)
            XCTAssertTrue(app.buttons["tab-featured"].isSelected)
            for _ in 0..<40 {
                if next.isHittable && next.frame.minY >= railBottom + 4 && next.frame.maxY <= footerTop - 4 { break }
                feed.swipeUp(velocity: .slow)
            }
            waitUntilHittable(next)
            next.tap()
            let summary = app.descendants(matching: .any).matching(identifier: "36kr-summary-0").firstMatch
            XCTAssertTrue(summary.waitForExistence(timeout: 10), "Keep summaries in the complete channel, including accessibility text")
            XCTAssertFalse(summary.label.isEmpty)
            capture(app, "36kr-preserved-summary-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            app.terminate()
        }
    }
    func testFeaturedTiobeHeaderAndTopFive() {
        let app = XCUIApplication()
        for (appearance, accessibility) in [("light", false), ("dark", false), ("dark", true)] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "featured", "-native.readingSize", "system"]
            if accessibility { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
            app.launch()
            let feed = app.scrollViews["feed-featured"]
            let source = app.buttons["featured-open-tiobe"]
            waitUntilHittable(app.buttons["featured-open-sina"])
            loadOverviewRow(source, in: app)
            let header = app.descendants(matching: .any).matching(identifier: "featured-tiobe-header").firstMatch
            let first = app.buttons["featured-tiobe-0"].firstMatch
            let fifth = app.buttons["featured-tiobe-4"].firstMatch
            XCTAssertTrue(header.exists)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier MATCHES %@", "featured-tiobe-[0-9]+")).count, 5)
            XCTAssertFalse(app.buttons["featured-tiobe-5"].exists)
            XCTAssertLessThanOrEqual(header.frame.maxY, first.frame.minY)
            let railBottom = app.buttons["channel-menu"].frame.maxY
            let footerTop = app.buttons["mini-player"].exists ? app.buttons["mini-player"].frame.minY : app.buttons["nav-0"].frame.minY
            for _ in 0..<60 {
                if header.isHittable && header.frame.minY >= railBottom + 4 && header.frame.maxY < footerTop - 44 { break }
                if header.frame.minY < railBottom + 4 { feed.swipeDown(velocity: .slow) }
                else { feed.swipeUp(velocity: .slow) }
            }
            waitUntilHittable(header)
            if accessibility {
                XCTAssertTrue(header.staticTexts["编程语言排行"].exists)
            } else {
                for label in ["语言", "占比", "变化"] { XCTAssertTrue(header.staticTexts[label].exists) }
                XCTAssertEqual(header.staticTexts.count, 5, "Expose all five table column headings")
            }
            capture(app, "Featured-Tiobe-header-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            for _ in 0..<12 where !fifth.isHittable || fifth.frame.maxY > footerTop - 4 { feed.swipeUp(velocity: .slow) }
            waitUntilHittable(fifth)
            capture(app, "Featured-Tiobe-fifth-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            fifth.tap()
            XCTAssertTrue(app.buttons["reader-share"].waitForExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["tab-featured"].isSelected)
            for _ in 0..<12 {
                if source.isHittable && source.frame.minY >= railBottom + 4 && source.frame.maxY < footerTop - 4 { break }
                if source.frame.minY < railBottom + 4 { feed.swipeDown(velocity: .slow) }
                else { feed.swipeUp(velocity: .slow) }
            }
            waitUntilHittable(source)
            source.tap()
            waitUntilHittable(app.buttons["news-tiobe-0"].firstMatch)
            XCTAssertTrue(app.buttons["news-tiobe-5"].exists, "The complete channel retains more than five rows")
            app.terminate()
        }
    }
    func testNewChannelsLiveData() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "github", "-native.readingSize", "system", "-native.feedDensity", "standard"]
            app.launch()
            waitUntilHittable(app.buttons["github-daily-0"].firstMatch)
            let heading = app.descendants(matching: .any)["github-heading"].firstMatch
            let periodControl = app.segmentedControls["github-period"]
            XCTAssertFalse(app.staticTexts["github.com"].exists)
            XCTAssertLessThan(heading.frame.maxX, periodControl.frame.minX)
            XCTAssertEqual(heading.frame.midY + 6, periodControl.frame.midY, accuracy: 3)
            for rank in 0..<3 {
                XCTAssertEqual(app.staticTexts["github-rank-daily-\(rank)"].firstMatch.label, String(rank + 1))
            }
            XCTAssertTrue(app.staticTexts["github-language-daily-0"].firstMatch.exists)
            XCTAssertTrue(app.descendants(matching: .any)["github-growth-daily-0"].firstMatch.exists)
            capture(app, "GitHub-\(appearance)-daily")
            app.buttons["github-daily-0"].firstMatch.tap()
            XCTAssertTrue(app.buttons["reader-share"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["nav-0"].exists)
            app.navigationBars.buttons.firstMatch.tap()
            waitUntilHittable(app.buttons["github-daily-0"].firstMatch)
            for (period, title) in [("weekly", "周榜"), ("monthly", "月榜")] {
                app.segmentedControls["github-period"].buttons[title].tap()
                waitUntilHittable(app.buttons["github-\(period)-0"].firstMatch)
                capture(app, "GitHub-\(appearance)-\(period)")
            }
            app.buttons["channel-menu"].tap()
            XCTAssertTrue(channelMenuItem(app, channel: "codexRadar").exists)
            XCTAssertFalse(app.buttons["AI News"].exists)
            channelMenuItem(app, channel: "artificialAnalysis").tap()
            XCTAssertTrue(app.descendants(matching: .any)["analysis-intelligence-heading"].waitForExistence(timeout: 15))
            let plot = app.descendants(matching: .any)["analysis-cost-map"].firstMatch
            XCTAssertTrue(plot.waitForExistence(timeout: 15))
            let marker = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'analysis-marker-'")).firstMatch
            waitUntilHittable(marker)
            marker.tap()
            XCTAssertEqual(app.buttons["analysis-selected"].label, marker.label)
            capture(app, "AI-Analysis-\(appearance)")
            openCostMapSource(app, snapshot: "AI-Analysis-details-\(appearance)")
            let feed = app.scrollViews["feed-artificialAnalysis"]
            let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'analysis-row-'"))
            scrollToEnd(feed) { rows.allElementsBoundByIndex.last ?? rows.firstMatch }
            let last = rows.allElementsBoundByIndex.last ?? rows.firstMatch
            assertAboveFooter(last, in: app, name: "AI-Analysis-\(appearance)-bottom")
            last.tap()
            waitUntilHittable(app.buttons["analysis-selected"])
            XCTAssertEqual(app.buttons["analysis-selected"].label, last.label)
            app.buttons["channel-menu"].tap()
            channelMenuItem(app, channel: "featured").tap()
            waitUntilHittable(app.buttons["featured-open-sina"])
            capture(app, "Featured-\(appearance)")
            app.buttons["featured-open-sina"].tap()
            waitUntilHittable(app.buttons["news-sina-0"].firstMatch)
            XCTAssertTrue(app.buttons["tab-sina"].isSelected)
            app.terminate()
        }
    }
    func testDoubanSubtleNumericRatings() {
        let app = XCUIApplication()
        for (appearance, accessibility) in [("light", false), ("dark", false), ("dark", true)] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "doubanMovie", "-native.readingSize", "system", "-native.feedDensity", "standard"]
            if accessibility { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
            app.launch()
            let rating = app.descendants(matching: .any).matching(identifier: "doubanMovie-rating-0").firstMatch
            waitUntilHittable(rating)
            XCTAssertNotNil(rating.label.range(of: #"评分 \d+(\.\d+)? 分，满分 10 分"#, options: .regularExpression))
            XCTAssertLessThanOrEqual(rating.frame.maxX, app.frame.maxX - 16)
            capture(app, "Douban-subtle-score-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            app.terminate()
            if !accessibility {
                app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "featured", "-native.readingSize", "system"]
                app.launch()
                let feed = app.scrollViews["feed-featured"]
                waitUntilHittable(feed)
                scrollToEnd(feed) { app.descendants(matching: .any).matching(identifier: "doubanMovie-rating-3").firstMatch }
                let overviewRating = app.descendants(matching: .any).matching(identifier: "doubanMovie-rating-0").firstMatch
                let railBottom = app.buttons["channel-menu"].frame.maxY
                let footerTop = app.buttons["mini-player"].exists ? app.buttons["mini-player"].frame.minY : app.buttons["nav-0"].frame.minY
                for _ in 0..<12 {
                    if overviewRating.isHittable && overviewRating.frame.minY >= railBottom + 4 && overviewRating.frame.maxY < footerTop - 4 { break }
                    if overviewRating.frame.minY < railBottom + 4 { feed.swipeDown(velocity: .slow) }
                    else { feed.swipeUp(velocity: .slow) }
                }
                waitUntilHittable(overviewRating)
                XCTAssertTrue(overviewRating.label.contains("满分 10 分"))
                capture(app, "Featured-Douban-subtle-score-\(appearance)")
                app.terminate()
            }
        }
    }
    func testFeaturedAnalysisScrollsBeyondFirstFourModelsAndMovieRatings() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "featured", "-native.readingSize", "system"]
            app.launch()
            let feed = app.scrollViews["feed-featured"]
            let plot = app.descendants(matching: .any)["analysis-intelligence-chart"].firstMatch
            let firstPoint = app.buttons["analysis-intelligence-point-0"].firstMatch
            waitUntilHittable(feed)
            for _ in 0..<40 where !firstPoint.isHittable { feed.swipeUp() }
            waitUntilHittable(firstPoint)
            for _ in 0..<4 where firstPoint.frame.minY < app.buttons["channel-menu"].frame.maxY + 16 {
                feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                    .press(forDuration: 0.05, thenDragTo: feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
            }
            XCTAssertFalse(app.buttons["analysis-intelligence-detail"].exists)
            XCTAssertFalse(app.staticTexts["点选柱形查看详情 · 横向滑动查看更多"].exists)
            capture(app, "Featured-Analysis-\(appearance)")
            let beforeScroll = openAnalysisModel(app, plot: plot)
            let laterPoint = app.buttons["analysis-intelligence-point-4"].firstMatch
            for _ in 0..<8 where !laterPoint.isHittable { feed.swipeUp() }
            XCTAssertNotEqual(openAnalysisModel(app, plot: plot, index: 4), beforeScroll,
                           "Overview must retain models beyond the first four")
            XCTAssertTrue(app.buttons["tab-featured"].isSelected)
            capture(app, "Featured-Analysis-\(appearance)-scrolled")
            let rating = app.descendants(matching: .any)["doubanMovie-rating-0"].firstMatch
            for _ in 0..<32 where !rating.isHittable { feed.swipeUp() }
            XCTAssertTrue(rating.isHittable)
            XCTAssertTrue(rating.label.contains("满分 10 分"))
            for _ in 0..<4 where rating.frame.maxY > app.buttons["nav-0"].frame.minY - 100 {
                feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                    .press(forDuration: 0.05, thenDragTo: feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
            }
            capture(app, "Featured-Douban-\(appearance)")
            app.buttons["channel-menu"].tap()
            channelMenuItem(app, channel: "doubanMovie").tap()
            waitUntilHittable(app.descendants(matching: .any)["doubanMovie-rating-0"].firstMatch)
            capture(app, "Douban-stars-\(appearance)")
            app.terminate()
        }
    }
    func testNewChannelAccessibilityLayoutAndChartOverview() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "github", "-native.readingSize", "system",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        waitUntilHittable(app.segmentedControls["github-period"])
        let heading = app.descendants(matching: .any)["github-heading"].firstMatch
        XCTAssertLessThan(app.segmentedControls["github-period"].frame.minY, heading.frame.maxY,
                          "System text changes must retain the standard inline heading controls")
        XCTAssertLessThanOrEqual(heading.frame.maxX, app.frame.maxX - 16)
        capture(app, "GitHub-accessibility-heading")
        let feed = app.scrollViews["feed-github"]
        let language = app.staticTexts["github-language-daily-0"].firstMatch
        for _ in 0..<6 where !language.isHittable { feed.swipeUp() }
        waitUntilHittable(language)
        XCTAssertLessThanOrEqual(language.frame.maxX, app.frame.maxX - 16)
        capture(app, "GitHub-accessibility-metadata")
        app.terminate()
        app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "artificialAnalysis", "-native.readingSize", "system",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let plot = app.descendants(matching: .any)["analysis-cost-map"].firstMatch
        XCTAssertTrue(plot.waitForExistence(timeout: 15))
        let analysisFeed = app.scrollViews["feed-artificialAnalysis"]
        let firstPoint = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'analysis-marker-'")).firstMatch
        let footerTop = app.buttons["mini-player"].exists ? app.buttons["mini-player"].frame.minY : app.buttons["nav-0"].frame.minY
        for _ in 0..<8 where !firstPoint.isHittable || firstPoint.frame.maxY > footerTop - 18 { analysisFeed.swipeUp() }
        waitUntilHittable(firstPoint)
        XCTAssertLessThanOrEqual(firstPoint.frame.maxX, app.frame.maxX - 16)
        XCTAssertGreaterThanOrEqual(firstPoint.frame.height, 44)
        XCTAssertLessThanOrEqual(firstPoint.frame.maxY, footerTop - 18)
        firstPoint.tap()
        XCTAssertEqual(app.buttons["analysis-selected"].label, firstPoint.label)
        capture(app, "AI-Analysis-accessibility-icons")
        openCostMapSource(app, snapshot: "AI-Analysis-details-accessibility")
        XCTAssertTrue(app.buttons["tab-artificialAnalysis"].isSelected)
    }

    func testAnalysisCostMapSelectionBudgetPagingAndModelActions() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_ANALYSIS"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for (appearance, readingSize) in [("light", "system"), ("dark", "large")] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "artificialAnalysis",
                                   "-native.readingSize", readingSize, "-native.syncEnabled", "NO"]
            app.launch()
            let feed = app.scrollViews["feed-artificialAnalysis"]
            let plot = app.descendants(matching: .any)["analysis-cost-map"].firstMatch
            let first = app.buttons["analysis-marker-0"].firstMatch
            let third = app.buttons["analysis-marker-2"].firstMatch
            let card = app.buttons["analysis-selected"]
            waitUntilHittable(third)
            let heading = app.descendants(matching: .any)["analysis-heading"].firstMatch
            let chartHeading = app.descendants(matching: .any)["analysis-intelligence-heading"].firstMatch
            XCTAssertEqual(chartHeading.frame.minX, heading.frame.minX, accuracy: 1)
            XCTAssertEqual(first.label, "Claude Opus 5.5 (max with fallback)")
            XCTAssertTrue((first.value as? String ?? "").contains("70.0"))
            XCTAssertGreaterThanOrEqual(first.frame.height, 44)
            XCTAssertTrue(first.isSelected)
            third.tap()
            XCTAssertEqual(card.label, "Gemini 4 Carbon (high)")
            XCTAssertTrue(third.isSelected)
            capture(app, "AI-Analysis-map-\(appearance)")

            let start = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
            let end = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: end)
            let analysisTab = app.buttons["tab-artificialAnalysis"]
            let switched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == false"), object: analysisTab)
            XCTAssertEqual(XCTWaiter.wait(for: [switched], timeout: 5), .completed,
                           "A horizontal swipe beginning on the plot must switch channels")
            analysisTab.tap()
            waitUntilHittable(first)
            XCTAssertEqual(card.label, third.label)

            let menu = app.buttons["analysis-budget"]
            menu.tap()
            app.buttons["每次 ≤ $0.25"].tap()
            XCTAssertTrue(first.isSelected)
            XCTAssertFalse(third.isEnabled)
            XCTAssertEqual(card.label, first.label)
            XCTAssertTrue(app.buttons["analysis-row-1"].exists)
            XCTAssertFalse(app.buttons["analysis-row-2"].exists)
            capture(app, "AI-Analysis-budget-\(appearance)")
            menu.tap()
            app.buttons["不限预算"].tap()
            XCTAssertTrue(third.isEnabled)
            XCTAssertEqual(card.label, first.label, "Raising the limit keeps the current model selected")

            let last = app.buttons["analysis-row-8"].firstMatch
            scrollToEnd(feed) { last }
            assertAboveFooter(last, in: app, name: "AI-Analysis-table-\(appearance)")
            XCTAssertEqual(app.buttons["analysis-row-7"].label, "GLM-5.3 (max)")
            XCTAssertEqual(last.label, "MiMo-V2.6-Pro")
            let backToTop = app.buttons["back-to-top-artificialAnalysis"]
            if backToTop.exists {
                XCTAssertLessThanOrEqual(last.frame.maxY, backToTop.frame.minY + 1, "Keep the final row clear of the scroll button")
            }
            let later = app.buttons["analysis-row-6"]
            later.tap()
            waitUntilHittable(first)
            XCTAssertTrue(later.isSelected)
            XCTAssertEqual(card.label, "Extra Model (preview)")
            openCostMapSource(app, snapshot: "AI-Analysis-details-preview-\(appearance)")
            app.terminate()
        }
    }

    private func openCostMapSource(_ app: XCUIApplication, snapshot: String) {
        let card = app.buttons["analysis-selected"]
        waitUntilHittable(card)
        let model = card.label
        card.tap()
        let source = app.buttons["analysis-source"]
        waitUntilHittable(source)
        XCTAssertTrue(app.buttons["analysis-close"].isHittable)
        capture(app, snapshot)
        source.tap()
        XCTAssertTrue(app.buttons["reader-share"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["nav-0"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        waitUntilHittable(card)
        XCTAssertEqual(card.label, model)
    }
    @discardableResult private func openAnalysisModel(_ app: XCUIApplication, plot: XCUIElement, index: Int = 0) -> String {
        let point = app.buttons["analysis-intelligence-point-\(index)"].firstMatch
        waitUntilHittable(point)
        point.tap()
        XCTAssertTrue(app.buttons["reader-share"].waitForExistence(timeout: 5), "Model rows open their detail without a separate action")
        XCTAssertFalse(app.buttons["nav-0"].exists, "Use the existing reader path and hide its floating footer")
        app.navigationBars.buttons.firstMatch.tap()
        waitUntilHittable(point)
        let selected = plot.value as? String ?? ""
        XCTAssertFalse(selected.isEmpty)
        XCTAssertNotEqual(selected, "未选择模型")
        return selected
    }
    private func waitForDensity(_ density: String, app: XCUIApplication) {
        let feed = app.scrollViews.matching(NSPredicate(format: "identifier BEGINSWITH %@", "feed-")).firstMatch
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", density), object: feed)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
    }
    private func waitUntilHittable(_ element: XCUIElement) {
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 15), .completed)
    }
    private func dismissLoginKeyboard(in app: XCUIApplication) {
        XCTAssertFalse(app.buttons["login-dismiss-keyboard"].exists, "Login must not add a Done button when editing")
        XCTAssertFalse(app.navigationBars.buttons["完成"].exists)
        let form = app.scrollViews["login-scroll"]
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.exists)
        // A small upward scroll dismisses either native keyboard without dragging the sheet closed.
        let visibleBottom = min(form.frame.maxY, keyboard.frame.minY)
        let start = form.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: form.frame.width - 36, dy: visibleBottom - form.frame.minY - 32))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -44)))
        // The simulator can retain an off-screen keyboard accessibility node after dismissal.
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let hidden = !keyboard.exists || keyboard.frame.minY >= app.frame.maxY
            let focusedFields = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true"))
            return hidden && focusedFields.count == 0
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed)
        XCTAssertTrue(form.exists, "Dismissing the keyboard should keep the login sheet open")
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    func testPlayerCoverBackdropAndUnwrappedControls() {
        let app = XCUIApplication()
        for appearance in ["light", "dark", "accessibility"] {
            app.launchArguments = ["-native.appearance", appearance == "dark" ? "dark" : "light", "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system"]
            if appearance == "accessibility" {
                app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            }
            app.launch()
            ensureMiniPlayer(app)
            let miniToggle = app.buttons["mini-player-toggle"]
            if miniToggle.label == "播放" { miniToggle.tap() }
            let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "暂停"), object: miniToggle)
            XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 20), .completed)
            miniToggle.tap()
            let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "播放"), object: miniToggle)
            XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 5), .completed)
            let author = app.staticTexts["mini-player-metadata"].label
            app.buttons["mini-player"].tap()
            let scroll = app.scrollViews["player-scroll"]
            XCTAssertTrue(scroll.waitForExistence(timeout: 5))
            XCTAssertTrue(app.navigationBars["正在收听"].exists)
            capture(app, "Player-cover-backdrop-\(appearance)")
            let toggle = app.buttons["player-toggle"]
            for _ in 0..<5 where !toggle.isHittable || toggle.frame.maxY > scroll.frame.maxY - 16 { scroll.swipeUp() }
            waitUntilHittable(toggle)
            XCTAssertEqual(toggle.label, "播放", "Opening the player must preserve its paused state")
            for button in [toggle, app.buttons["后退 15 秒"], app.buttons["前进 30 秒"]] {
                XCTAssertTrue(button.isHittable)
                XCTAssertGreaterThanOrEqual(button.frame.width, 44)
                XCTAssertGreaterThanOrEqual(button.frame.height, 44)
                XCTAssertGreaterThanOrEqual(button.frame.minX, app.frame.minX)
                XCTAssertLessThanOrEqual(button.frame.maxX, app.frame.maxX)
                XCTAssertLessThanOrEqual(button.frame.maxY, scroll.frame.maxY, "Scroll large-text controls fully into view")
            }
            XCTAssertTrue(app.sliders["播放进度"].exists)
            capture(app, "Player-unwrapped-controls-\(appearance)")
            app.buttons["收起"].tap()
            XCTAssertTrue(scroll.waitForNonExistence(timeout: 5))
            XCTAssertEqual(miniToggle.label, "播放")
            XCTAssertEqual(app.staticTexts["mini-player-metadata"].label, author)
            app.terminate()
        }
    }
    func testStopPlaybackIsOnlyInAudioDetailAndDoesNotRestore() {
        let app = XCUIApplication()
        app.launchEnvironment["INFOHUB_UI_TEST_RSS"] = "success"
        app.launchEnvironment["INFOHUB_UI_TEST_PLAYER"] = "1"
        app.launchEnvironment["INFOHUB_TEST_FAKE_CREDENTIALS"] = "1"
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "xiaoyuzhou",
                                   "-native.readingSize", "system", "-native.syncEnabled", "NO"]
            app.launch()
            ensureMiniPlayer(app)
            let toggle = app.buttons["mini-player-toggle"]
            if toggle.label == "暂停" { toggle.tap() }
            XCTAssertFalse(app.buttons["mini-player-stop"].exists)
            XCTAssertFalse(app.buttons["player-stop"].exists)
            XCTAssertGreaterThanOrEqual(toggle.frame.width, 44)
            XCTAssertGreaterThanOrEqual(toggle.frame.height, 44)
            XCTAssertLessThanOrEqual(app.buttons["mini-player"].frame.maxX, toggle.frame.minX)
            XCTAssertLessThanOrEqual(toggle.frame.maxX, app.frame.maxX - 16)
            for tab in [1, 2, 0] {
                app.buttons["nav-\(tab)"].tap()
                waitUntilHittable(toggle)
                XCTAssertFalse(app.buttons["mini-player-stop"].exists)
            }
            capture(app, "Mini-player-without-stop-\(appearance)")
            app.buttons["mini-player"].tap()
            let scroll = app.scrollViews["player-scroll"]
            XCTAssertTrue(scroll.waitForExistence(timeout: 5))
            let stop = app.buttons["player-stop"]
            XCTAssertTrue(stop.waitForExistence(timeout: 5))
            waitUntilHittable(stop)
            XCTAssertGreaterThanOrEqual(stop.frame.width, 44)
            XCTAssertGreaterThanOrEqual(stop.frame.height, 44)
            let navigationBar = app.navigationBars["正在收听"]
            XCTAssertEqual(app.buttons.matching(identifier: "player-stop").count, 1)
            XCTAssertFalse(navigationBar.buttons["player-stop"].exists)
            XCTAssertEqual(stop.frame.midX, app.frame.midX, accuracy: 1)
            XCTAssertGreaterThan(stop.frame.minY, app.frame.maxY - 110)
            XCTAssertLessThanOrEqual(stop.frame.maxY, app.frame.maxY - 28,
                                     "The stop button must clear the home-indicator safe area")
            XCTAssertEqual(stop.label, "结束播放")
            capture(app, "Audio-detail-stop-visible-on-open-\(appearance)")
            let stopFrame = stop.frame
            scroll.swipeUp()
            XCTAssertTrue(stop.isHittable, "Stopping must remain available while browsing the detail page")
            XCTAssertEqual(stop.frame.minY, stopFrame.minY, accuracy: 1)
            let transport = app.buttons["player-toggle"]
            for _ in 0..<5 where !transport.isHittable || transport.frame.maxY > stop.frame.minY - 12 {
                scroll.swipeUp()
            }
            XCTAssertTrue(transport.isHittable)
            XCTAssertLessThanOrEqual(transport.frame.maxY, stop.frame.minY - 12,
                                     "Playback controls must scroll clear of the fixed stop action")
            capture(app, "Audio-detail-stop-pinned-\(appearance)")
            stop.tap()
            XCTAssertTrue(scroll.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons["mini-player"].waitForNonExistence(timeout: 5))
            XCTAssertFalse(toggle.exists)
            XCTAssertFalse(stop.exists)
            XCTAssertTrue(app.buttons["nav-0"].isHittable)
            capture(app, "Audio-detail-stopped-\(appearance)")
            app.terminate()
            app.launch()
            waitUntilHittable(app.buttons["channel-menu"])
            XCTAssertFalse(app.buttons["mini-player"].exists, "A stopped episode must not restore the audio bar")
            app.terminate()
        }
    }
    func testMiniPlayerAuthorSurvivesPauseAndRestore() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system"]
            app.launch()
            ensureMiniPlayer(app)
            let metadata = app.staticTexts["mini-player-metadata"]
            let toggle = app.buttons["mini-player-toggle"]
            XCTAssertTrue(metadata.waitForExistence(timeout: 5))
            let author = metadata.label
            XCTAssertFalse(author.isEmpty)
            XCTAssertFalse(["正在播放", "已暂停"].contains(author), "Show the podcast author, not just its playback state")
            if toggle.label == "播放" { toggle.tap() }
            let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "暂停"), object: toggle)
            XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 20), .completed)
            XCTAssertEqual(metadata.label, author)
            toggle.tap()
            XCTAssertEqual(toggle.label, "播放")
            XCTAssertEqual(metadata.label, author, "Pausing must not replace the author with a status message")
            capture(app, "Mini-player-author-paused-\(appearance)")
            for tab in [1, 2, 0] {
                app.buttons["nav-\(tab)"].tap()
                XCTAssertEqual(metadata.label, author, "Keep author metadata across all main tabs")
            }
            app.terminate()
            app.launch()
            XCTAssertTrue(metadata.waitForExistence(timeout: 5))
            XCTAssertEqual(toggle.label, "播放", "A restored podcast remains paused")
            XCTAssertEqual(metadata.label, author, "Restoring a paused episode keeps its author")
            app.terminate()
        }
    }
    func testSettingsBottomClearsFloatingPlayer() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system"]
        app.launch()
        XCTAssertTrue(app.buttons["nav-2"].waitForExistence(timeout: 15))
        if !app.buttons["mini-player"].exists {
            let play = app.buttons["播放"].firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 15))
            play.tap()
        }
        XCTAssertTrue(app.buttons["mini-player"].waitForExistence(timeout: 5))
        app.buttons["nav-2"].tap()
        let form = app.scrollViews["settings-scroll"]
        let privacy = app.descendants(matching: .any).matching(identifier: "settings-privacy").firstMatch
        for _ in 0..<6 { form.swipeUp(velocity: .fast) }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Settings-bottom-player"; screenshot.lifetime = .keepAlways; add(screenshot)
        XCTAssertTrue(privacy.isHittable)
        XCTAssertLessThanOrEqual(privacy.frame.maxY, app.buttons["mini-player"].frame.minY - 12,
                                 "The entire last row must scroll above the mini-player, not just above navigation")
        assertAboveFooter(app.descendants(matching: .any).matching(identifier: "settings-version").firstMatch, in: app, name: "My-inline-about-player")
    }
    func testAllChannelEndsClearFloatingPlayer() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system"]
        app.launch()
        XCTAssertTrue(app.buttons["channel-menu"].waitForExistence(timeout: 15))
        ensureMiniPlayer(app)
        for channel in ["sina", "zhihu", "sspai", "arena", "xiaoyuzhou", "tiobe", "doubanMovie", "nnGroup", "bilibili", "36kr", "history", "stock"] {
            app.buttons["channel-menu"].tap()
            channelMenuItem(app, channel: channel).tap()
            let feed = app.scrollViews["feed-\(channel)"]
            waitUntilHittable(feed)
            let lastItem = {
                if channel == "stock" {
                    return app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stock-sector-'"))
                        .allElementsBoundByIndex.max { $0.frame.maxY < $1.frame.maxY } ?? feed
                }
                return self.lastNewsItem(app, channel: channel, fallback: feed)
            }
            XCTAssertTrue(lastItem().waitForExistence(timeout: 15), channel)
            scrollToEnd(feed, lastItem: lastItem)
            assertAboveFooter(lastItem(), in: app, name: "Feed-bottom-\(channel)")
            if channel == "arena" {
                // Labs is a second list on the same scrolling surface.
                let labs = app.segmentedControls.buttons["Labs"]
                for _ in 0..<45 {
                    if labs.exists && labs.isHittable { break }
                    feed.swipeDown(velocity: .fast)
                }
                XCTAssertTrue(labs.exists && labs.isHittable)
                labs.tap()
                scrollToEnd(feed, lastItem: lastItem)
                assertAboveFooter(lastItem(), in: app, name: "Feed-bottom-arena-labs")
            }
        }
    }
    func testFormEndsClearFooterWithAndWithoutPlayer() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system"]
            app.launch()
            XCTAssertTrue(app.buttons["nav-2"].waitForExistence(timeout: 15))
            ensureMiniPlayer(app)
            for withPlayer in [true, false] {
                if !withPlayer {
                    app.buttons["mini-player"].tap()
                    let stop = app.buttons["结束播放"]
                    XCTAssertTrue(stop.waitForExistence(timeout: 5))
                    stop.tap()
                    XCTAssertTrue(app.buttons["mini-player"].waitForNonExistence(timeout: 5))
                }
                app.buttons["nav-1"].tap()
                let list = app.descendants(matching: .any).matching(identifier: "subscriptions-scroll").firstMatch
                let lastSubscription = { app.switches.allElementsBoundByIndex.last ?? list }
                scrollToEnd(list, lastItem: lastSubscription)
                XCTAssertFalse(app.staticTexts["点编辑调整频道顺序；RSS 频道可左滑编辑或删除。"].exists)
                assertAboveFooter(lastSubscription(), in: app, name: "Subscriptions-bottom-\(appearance)-player-\(withPlayer)")
                app.buttons["nav-2"].tap()
                let form = app.descendants(matching: .any).matching(identifier: "settings-scroll").firstMatch
                let version = app.descendants(matching: .any).matching(identifier: "settings-version").firstMatch
                scrollToEnd(form) { version }
                assertAboveFooter(version, in: app, name: "My-bottom-\(appearance)-player-\(withPlayer)")
                let privacy = app.buttons["settings-privacy"]
                assertAboveFooter(privacy, in: app, name: "Settings-bottom-\(appearance)-player-\(withPlayer)")
                privacy.tap()
                let legal = app.scrollViews["legal-scroll"]
                let document = app.staticTexts["legal-end"]
                XCTAssertTrue(document.waitForExistence(timeout: 5))
                scrollToEnd(legal) { document }
                assertAboveFooter(document, in: app, name: "Legal-bottom-\(appearance)-player-\(withPlayer)")
                app.navigationBars.buttons.firstMatch.tap()
            }
            app.terminate()
        }
    }
    func testLargeTextBottomClearance() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["nav-2"].waitForExistence(timeout: 15))
        ensureMiniPlayer(app)
        app.buttons["nav-2"].tap()
        let form = app.descendants(matching: .any).matching(identifier: "settings-scroll").firstMatch
        let version = app.descendants(matching: .any).matching(identifier: "settings-version").firstMatch
        scrollToEnd(form) { version }
        assertAboveFooter(version, in: app, name: "My-bottom-accessibility")
        let privacy = app.buttons["settings-privacy"]
        assertAboveFooter(privacy, in: app, name: "Settings-bottom-accessibility")
        app.buttons["nav-0"].tap()
        let feed = app.scrollViews["feed-xiaoyuzhou"]
        let lastItem = {
            self.lastNewsItem(app, channel: "xiaoyuzhou", fallback: feed)
        }
        scrollToEnd(feed, lastItem: lastItem)
        assertAboveFooter(lastItem(), in: app, name: "Podcast-bottom-accessibility")
    }
    func testReaderReturnKeepsBottomClearance() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "xiaoyuzhou", "-native.readingSize", "system"]
        app.launch()
        XCTAssertTrue(app.buttons["channel-menu"].waitForExistence(timeout: 15))
        ensureMiniPlayer(app)
        app.buttons["channel-menu"].tap()
        channelMenuItem(app, channel: "sina").tap()
        let feed = app.scrollViews["feed-sina"]
        let lastItem = {
            self.lastNewsItem(app, channel: "sina", fallback: feed)
        }
        scrollToEnd(feed, lastItem: lastItem)
        let last = lastItem()
        let bottom = last.frame.maxY
        last.tap()
        XCTAssertTrue(app.buttons["reader-share"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["mini-player"].exists)
        XCTAssertFalse(app.buttons["nav-0"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["mini-player"].waitForExistence(timeout: 5))
        XCTAssertEqual(last.frame.maxY, bottom, accuracy: 2, "Returning must not clamp the feed's bottom scroll position")
        assertAboveFooter(last, in: app, name: "Feed-bottom-after-reader")
    }
    private func ensureMiniPlayer(_ app: XCUIApplication) {
        if !app.buttons["mini-player"].exists {
            let play = app.buttons["播放"].firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 15))
            play.tap()
        }
        XCTAssertTrue(app.buttons["mini-player"].waitForExistence(timeout: 5))
    }
    private func lastNewsItem(_ app: XCUIApplication, channel: String, fallback: XCUIElement) -> XCUIElement {
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "news-\(channel)-")).allElementsBoundByIndex
        guard let identifier = rows.last?.identifier else { return fallback }
        // Podcast cards have two accessible buttons with the row ID: measure all the text,
        // not just the smaller play button in the middle of a tall accessibility-size card.
        return rows.reversed().prefix { $0.identifier == identifier }.max { $0.frame.maxY < $1.frame.maxY } ?? fallback
    }
    private func scrollToEnd(_ scroll: XCUIElement, lastItem: () -> XCUIElement) {
        var previous = CGRect.null
        var previousID = ""
        var settled = 0
        for _ in 0..<45 {
            scroll.swipeUp(velocity: .fast)
            let item = lastItem()
            // Form/List virtualize their trailing rows, especially at accessibility text sizes.
            guard item.exists else { settled = 0; continue }
            let frame = item.frame
            settled = !frame.isEmpty && frame == previous && item.identifier == previousID ? settled + 1 : 0
            if settled >= 2 { return }
            previous = frame; previousID = item.identifier
        }
        XCTFail("The scroll view must reach a stable end position")
    }
    private func assertAboveFooter(_ item: XCUIElement, in app: XCUIApplication, name: String) {
        let miniPlayer = app.buttons["mini-player"]
        let footerTop = miniPlayer.exists ? miniPlayer.frame.minY - 6 : app.buttons["nav-0"].frame.minY - 4
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name; screenshot.lifetime = .keepAlways; add(screenshot)
        XCTAssertTrue(item.exists)
        XCTAssertLessThanOrEqual(item.frame.maxY, footerTop - 12, "Last content must clear the entire floating footer: \(name)")
    }
    func testVisibleChannelSelectionKeepsRailStationary() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", "system", "-native.feedDensity", "standard"]
            app.launch()
            waitUntilHittable(app.buttons["tab-sina"])
            let rail = app.scrollViews["channel-rail-scroll"]
            XCTAssertTrue(rail.exists)
            let viewport = rail.frame.insetBy(dx: -1, dy: -1)
            let visibleTabs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tab-"))
                .allElementsBoundByIndex.filter { !$0.frame.isEmpty && viewport.contains($0.frame) }
            let tabs = Array(visibleTabs.prefix(3))
            guard tabs.count >= 2 else { return XCTFail("The rail must show at least two complete tabs") }
            let originalFrames = tabs.map(\.frame)
            for tab in tabs + tabs.reversed() {
                tab.tap()
                XCTAssertTrue(tab.isSelected)
                XCTAssertGreaterThanOrEqual(tab.frame.height, 44)
                for (visibleTab, frame) in zip(tabs, originalFrames) {
                    XCTAssertEqual(visibleTab.frame.minX, frame.minX, accuracy: 1, "Keep fully visible tabs in place")
                    XCTAssertEqual(visibleTab.frame.width, frame.width, accuracy: 1, "Keep tab widths stable during selection")
                }
                let channel = tab.identifier.dropFirst("tab-".count)
                XCTAssertEqual(app.scrollViews["feed-\(channel)"].frame.minX, 0, accuracy: 1, "Keep the selected page and indicator synchronized")
            }
            app.buttons["channel-menu"].tap()
            channelMenuItem(app, channel: "history").tap()
            waitUntilHittable(app.buttons["tab-history"])
            XCTAssertTrue(app.buttons["tab-history"].isSelected)
            XCTAssertLessThanOrEqual(app.buttons["tab-history"].frame.maxX, app.buttons["channel-menu"].frame.minX + 1, "Reveal the entire offscreen selection without covering the menu")
            capture(app, "Channel-selection-\(appearance)")
            app.terminate()
        }
    }
    func testChannelPagingKeepsScrollingAndSelectionInSync() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", "system"]
            app.launch()
            let firstSina = app.descendants(matching: .any).matching(identifier: "news-sina-0").firstMatch
            XCTAssertTrue(firstSina.waitForExistence(timeout: 15))
            swipeChannel(app, left: true)
            let firstZhihu = app.descendants(matching: .any).matching(identifier: "news-zhihu-0").firstMatch
            XCTAssertTrue(firstZhihu.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["tab-zhihu"].isSelected)
            app.scrollViews["feed-zhihu"].swipeUp()
            XCTAssertFalse(firstZhihu.isHittable, "Vertical scrolling must still work inside a page")
            swipeChannel(app, left: true)
            XCTAssertTrue(app.buttons["tab-sspai"].isSelected)
            swipeChannel(app, left: false)
            XCTAssertTrue(app.buttons["tab-zhihu"].isSelected)
            XCTAssertFalse(firstZhihu.isHittable, "Keep each channel's scroll position when returning")
            app.buttons["channel-menu"].tap()
            channelMenuItem(app, channel: "arena").tap()
            XCTAssertTrue(app.segmentedControls.buttons["Labs"].waitForExistence(timeout: 5))
            swipeChannel(app, left: true)
            XCTAssertTrue(app.buttons["tab-xiaoyuzhou"].isSelected, "Paging must also work from Arena")
            XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout: 5))
            app.buttons["channel-menu"].tap()
            channelMenuItem(app, channel: "sina").tap()
            swipeChannel(app, left: false)
            XCTAssertTrue(app.buttons["tab-featured"].isSelected, "The added editorial overview precedes Sina")
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Paging-and-fonts-\(appearance)"; screenshot.lifetime = .keepAlways; add(screenshot)
            app.terminate()
        }
    }
    func testChannelMenuLogosAndSelection() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sspai", "-native.readingSize", "system", "-native.feedDensity", "standard"]
            app.launch()
            waitUntilHittable(app.buttons["channel-menu"])
            app.buttons["channel-menu"].tap()
            for channel in ["featured", "sina", "zhihu", "sspai", "arena", "xiaoyuzhou", "stock", "36kr", "doubanMovie", "bilibili", "nnGroup", "tiobe", "history", "github", "artificialAnalysis"] {
                XCTAssertTrue(channelMenuItem(app, channel: channel).waitForExistence(timeout: 5))
            }
            XCTAssertTrue(channelMenuItem(app, channel: "sspai").isSelected)
            capture(app, "Channel-menu-logos-\(appearance)")
            channelMenuItem(app, channel: "sina").tap()
            XCTAssertTrue(app.buttons["tab-sina"].isSelected)
            XCTAssertTrue(app.buttons["news-sina-0"].firstMatch.waitForExistence(timeout: 5))
            app.buttons["channel-menu"].tap()
            XCTAssertTrue(channelMenuItem(app, channel: "sina").isSelected)
            XCTAssertFalse(channelMenuItem(app, channel: "sspai").isSelected)
            capture(app, "Channel-menu-logos-selected-\(appearance)")
            channelMenuItem(app, channel: "sspai").tap()
            XCTAssertTrue(app.buttons["tab-sspai"].isSelected)
            app.buttons["channel-menu"].tap()
            XCTAssertFalse(app.buttons["紧凑"].exists, "The channel menu no longer changes individual feed density")
            XCTAssertFalse(app.buttons["open-channel-overview"].exists)
            app.terminate()
        }
    }
    func testOverviewIconSelectedUnselectedAndMenu() {
        let app = XCUIApplication()
        for (appearance, accessibility) in [("light", false), ("dark", false), ("dark", true)] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "featured", "-native.readingSize", "system"]
            if accessibility { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
            app.launch()
            let overview = app.buttons["tab-featured"]
            waitUntilHittable(overview)
            XCTAssertTrue(overview.isSelected)
            XCTAssertEqual(overview.label, "总览")
            XCTAssertGreaterThanOrEqual(overview.frame.height, 44)
            capture(app, "Overview-app-logo-selected-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            app.buttons["tab-sina"].tap()
            XCTAssertFalse(overview.isSelected)
            capture(app, "Overview-app-logo-unselected-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            app.buttons["channel-menu"].tap()
            let entry = channelMenuItem(app, channel: "featured")
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            capture(app, "Overview-app-logo-menu-\(appearance)-\(accessibility ? "accessibility" : "standard")")
            entry.tap()
            XCTAssertTrue(overview.isSelected)
            app.terminate()
        }
    }
    private func channelMenuItem(_ app: XCUIApplication, channel: String) -> XCUIElement {
        if #unavailable(iOS 26) {
            // iOS 18 exposes the native Picker as unlabeled cells in channel order.
            let tabs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tab-'")).allElementsBoundByIndex
            if let index = tabs.firstIndex(where: { $0.identifier == "tab-\(channel)" }) {
                return app.collectionViews.cells.element(boundBy: index)
            }
        }
        return app.buttons.matching(NSPredicate(format: "identifier == '' AND label == %@", app.buttons["tab-\(channel)"].label)).element
    }
    private func swipeChannel(_ app: XCUIApplication, left: Bool) {
        app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.85 : 0.15, dy: 0.45)).press(forDuration: 0.05,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.15 : 0.85, dy: 0.45)))
    }
    func testReaderHidesAppNavigation() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina"]
            app.launch()
            let article = app.descendants(matching: .any).matching(identifier: "news-sina-0").firstMatch
            XCTAssertTrue(article.waitForExistence(timeout: 15))
            article.tap()
            XCTAssertTrue(app.buttons["reader-share"].waitForExistence(timeout: 5))
            let webView = app.webViews.firstMatch
            XCTAssertTrue(webView.waitForExistence(timeout: 5))
            XCTAssertEqual(webView.frame.maxY, app.frame.maxY, accuracy: 1,
                           "The webpage must scroll through the bottom safe area")
            // iOS 27 also exposes the top action group as a toolbar. Check our bottom actions, not all toolbar roles.
            XCTAssertFalse(app.buttons["网页后退"].exists, "Webpage actions must stay in the menu, not a bottom toolbar")
            XCTAssertFalse(app.buttons["刷新"].exists)
            app.buttons["reader-actions"].tap()
            XCTAssertTrue(app.buttons["刷新"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["在 Safari 打开"].exists)
            app.buttons["刷新"].tap()
            XCTAssertFalse(app.tabBars.firstMatch.exists)
            for index in 0..<3 { XCTAssertFalse(app.buttons["nav-\(index)"].exists, "App navigation must be hidden in the reader") }
            let back = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(back.exists, "Keep the native Back button")
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Reader-\(appearance)"; screenshot.lifetime = .keepAlways; add(screenshot)
            if appearance == "light" {
                back.tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).press(forDuration: 0.05,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
            }
            XCTAssertTrue(app.buttons["channel-menu"].waitForExistence(timeout: 5))
            for index in 0..<3 { XCTAssertTrue(app.buttons["nav-\(index)"].exists, "Restore app navigation after returning") }
            app.terminate()
        }
    }
    func testSubscriptionSwitchesInBothAppearances() {
        let app = XCUIApplication()
        for appearance in ["dark", "light"] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.syncEnabled", "NO"]
            app.launch()
            XCTAssertTrue(app.buttons["nav-1"].waitForExistence(timeout: 15))
            app.buttons["nav-1"].tap()
            let toggle = app.switches["订阅 知乎"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            let original = toggle.value as? String
            XCTAssertNotNil(original)
            toggle.tap()
            XCTAssertNotEqual(toggle.value as? String, original)
            let changed = XCTAttachment(screenshot: app.screenshot())
            changed.name = "Subscriptions-\(appearance)-toggled"; changed.lifetime = .keepAlways; add(changed)
            toggle.tap()
            XCTAssertEqual(toggle.value as? String, original, "Restore the original subscription state")
            let restored = XCTAttachment(screenshot: app.screenshot())
            restored.name = "Subscriptions-\(appearance)-restored"; restored.lifetime = .keepAlways; add(restored)
            app.terminate()
        }
    }
    func testDarkModeArenaAndPodcast() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "dark"]
        app.launch()
        XCTAssertTrue(app.buttons["channel-menu"].waitForExistence(timeout: 15))
        app.buttons["channel-menu"].tap()
        let arena = channelMenuItem(app, channel: "arena")
        XCTAssertTrue(arena.waitForExistence(timeout: 5))
        arena.tap()
        XCTAssertTrue(app.segmentedControls.buttons["Labs"].waitForExistence(timeout: 5))
        let description = app.staticTexts["arena-description"]
        XCTAssertTrue(description.waitForExistence(timeout: 5))
        XCTAssertTrue(description.label.contains("Agent Mode"))
        XCTAssertGreaterThanOrEqual(description.frame.minY, app.segmentedControls.buttons["Labs"].frame.maxY)
        app.segmentedControls.buttons["Labs"].tap()
        XCTAssertTrue(description.exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Dark Arena labs"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["channel-menu"].tap()
        let podcasts = channelMenuItem(app, channel: "xiaoyuzhou")
        XCTAssertTrue(podcasts.waitForExistence(timeout: 5))
        podcasts.tap()
        XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout: 10))
    }
    func testNativeNavigationAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "dark", "-native.selectedChannel", "sina"]
        app.launch()
        XCTAssertTrue(app.buttons["nav-1"].waitForExistence(timeout: 15))
        app.buttons["nav-1"].tap()
        XCTAssertTrue(app.navigationBars["资讯订阅"].exists)
        XCTAssertTrue(app.buttons["nav-1"].isSelected)
        XCTAssertFalse(app.tabBars.firstMatch.exists, "System tab bar must not duplicate the horizontal navigation")
        let navigation = app.buttons["nav-1"]
        XCTAssertGreaterThanOrEqual(navigation.frame.height, 44, "Navigation keeps a full touch target")
        let bottomClearance = app.frame.maxY - navigation.frame.maxY
        XCTAssertGreaterThanOrEqual(bottomClearance, 4, "Navigation must remain inside the screen")
        XCTAssertLessThanOrEqual(bottomClearance, 34, "Do not leave an extra safe-area gap below navigation")
        let switches = app.switches.allElementsBoundByIndex.filter(\.isHittable)
        if let edge = switches.first?.frame.maxX {
            // Native switch accessibility bounds can differ by 2 pt from their enclosing control.
            for toggle in switches { XCTAssertEqual(toggle.frame.maxX, edge, accuracy: 2, "Subscription toggles must align") }
        }
        let subscriptions = XCTAttachment(screenshot: app.screenshot())
        subscriptions.name = "Parity-subscriptions"; subscriptions.lifetime = .keepAlways; add(subscriptions)
        app.buttons["添加 RSS 频道"].tap()
        XCTAssertTrue(app.textFields["rss-editor-name"].waitForExistence(timeout: 5))
        app.buttons["取消"].tap()
        app.buttons["nav-2"].tap()
        XCTAssertTrue(app.buttons["使用邮箱登录"].exists)
        XCTAssertTrue(app.buttons["nav-2"].isSelected)
        let profile = XCTAttachment(screenshot: app.screenshot())
        profile.name = "Parity-profile"; profile.lifetime = .keepAlways; add(profile)
        app.buttons["使用邮箱登录"].tap()
        XCTAssertTrue(app.textFields["邮箱地址"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["发送验证码"].isEnabled)
        app.buttons["关闭"].tap()
        app.buttons["nav-0"].tap()
        XCTAssertTrue(app.buttons["channel-menu"].exists)
        XCTAssertTrue(app.buttons["nav-0"].isSelected)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Native discovery"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
    func testFeedLayoutParity() {
        let app = XCUIApplication()
        app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", "sina", "-native.feedDensity", "standard"]
        app.launch()
        XCTAssertTrue(app.buttons["channel-menu"].waitForExistence(timeout: 15))
        for channel in ["sina", "zhihu", "sspai", "arena", "xiaoyuzhou", "tiobe", "doubanMovie", "nnGroup", "bilibili", "36kr", "history", "stock"] {
            app.buttons["channel-menu"].tap()
            channelMenuItem(app, channel: channel).tap()
            waitUntilHittable(app.scrollViews["feed-\(channel)"])
            if channel != "stock" {
                let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "news-\(channel)-")).firstMatch
                XCTAssertTrue(first.waitForExistence(timeout: 10), channel)
                if channel == "sina" {
                    XCTAssertLessThan(first.frame.minY, 180, "Feed should start directly below channel bar")
                    XCTAssertLessThanOrEqual(first.frame.height, 112, "Allow two headline lines and secondary heat without an oversized card")
                }
                if ["bilibili", "36kr", "xiaoyuzhou"].contains(channel) {
                    let title = app.staticTexts["\(channel)-title-0"]
                    XCTAssertTrue(title.exists)
                    XCTAssertGreaterThanOrEqual(title.frame.minX - first.frame.minX, channel == "xiaoyuzhou" ? 100 : 150, "Keep the original cover on the left: \(channel)")
                    XCTAssertLessThan(first.frame.height, 220, "Standard density must not become a full-width cover feed")
                }
                if channel == "36kr" {
                    let metadata = app.descendants(matching: .any).matching(identifier: "36kr-metadata-0").firstMatch
                    XCTAssertFalse(metadata.label.contains("#"), "Do not display the board label in news metadata")
                    XCTAssertNotNil(metadata.label.range(of: #"\d{2}:\d{2}"#, options: .regularExpression), "Show publication time, not a raw Unix timestamp")
                }
                if channel == "doubanMovie" {
                    let rating = app.descendants(matching: .any).matching(identifier: "doubanMovie-rating-0").firstMatch
                    XCTAssertTrue(rating.label.contains("满分 10 分"), "Keep the original star rating with its accessible numeric score")
                }
            } else {
                XCTAssertTrue(app.staticTexts["stock-updated"].label.contains("北京"), "Keep the original acquisition-time label")
            }
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Parity-\(channel)"; shot.lifetime = .keepAlways; add(shot)
        }
        app.buttons["channel-menu"].tap()
        channelMenuItem(app, channel: "xiaoyuzhou").tap()
        app.buttons["播放"].firstMatch.tap()
        XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Parity-player"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["暂停"].firstMatch.tap()
    }
    func testEditorialLayoutsInDarkModeAndLargeType() {
        let app = XCUIApplication()
        let channels = ["sina", "zhihu", "sspai", "arena", "xiaoyuzhou", "tiobe", "doubanMovie", "nnGroup", "bilibili", "36kr", "history", "stock"]
        for (appearance, size) in [("dark", "system"), ("light", "large")] {
            app.launchArguments = ["-native.appearance", appearance, "-native.selectedChannel", "sina", "-native.readingSize", size, "-native.feedDensity", "standard"]
            app.launch()
            XCTAssertTrue(app.buttons["channel-menu"].waitForExistence(timeout: 15))
            for channel in channels {
                app.buttons["channel-menu"].tap()
                channelMenuItem(app, channel: channel).tap()
                XCTAssertTrue(app.buttons["tab-\(channel)"].isSelected)
                if channel != "stock" {
                    let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "news-\(channel)-")).firstMatch
                    XCTAssertTrue(first.waitForExistence(timeout: 10), channel)
                    XCTAssertTrue(first.isHittable, "The first item must remain readable in \(channel)")
                    XCTAssertGreaterThanOrEqual(first.frame.minX, app.frame.minX + 12)
                    XCTAssertLessThanOrEqual(first.frame.maxX, app.frame.maxX - 12, "Cards must not overflow horizontally")
                }
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.name = "Editorial-\(appearance)-\(size)-\(channel)"
                screenshot.lifetime = .keepAlways; add(screenshot)
            }
            app.terminate()
        }
    }
    func testAccessibilityReadingLayout() {
        let app = XCUIApplication()
        for channel in ["sina", "zhihu", "tiobe", "arena", "xiaoyuzhou", "sspai", "bilibili", "36kr", "doubanMovie", "nnGroup", "history"] {
            // Start at the channel directly: native menus virtualize offscreen entries at AX sizes.
            app.launchArguments = ["-native.appearance", "light", "-native.selectedChannel", channel, "-native.readingSize", "system", "-native.feedDensity", "standard",
                                   "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launch()
            let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "news-\(channel)-")).firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 15))
            if !first.isHittable { app.scrollViews["feed-\(channel)"].swipeUp() }
            XCTAssertTrue(first.isHittable)
            XCTAssertGreaterThanOrEqual(first.frame.minX, app.frame.minX + 12)
            XCTAssertLessThanOrEqual(first.frame.maxX, app.frame.maxX - 12)
            if channel == "tiobe" { XCTAssertTrue(app.staticTexts["语言"].exists, "System accessibility text must retain the standard table header") }
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Editorial-accessibility-\(channel)"; screenshot.lifetime = .keepAlways; add(screenshot)
            app.terminate()
        }
    }
}
