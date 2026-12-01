import XCTest

/// 실제로 화면을 눌러 보며 주요 흐름을 확인한다.
/// 학교는 디버그 전용 실행 인자로 서울고 1학년 1반을 넣고, 급식·시간표·일정은 실제 서버에서 받아 온다.
final class SchoolDayUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ screen: String, extra: [String] = []) {
        app.launchArguments = ["-screenshotScreen", screen, "-screenshotTime", "1105", "-debugResetUserData", "1"] + extra
        app.launch()
    }

    private func button(startingWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: 탭 · 화면 이동

    func testTabsAndNavigation() {
        launch("home")
        XCTAssertTrue(app.staticTexts["오늘의 급식"].waitForExistence(timeout: 20), "홈이 뜨지 않음")

        app.tabBars.buttons["시간표"].tap()
        XCTAssertTrue(app.navigationBars["시간표"].waitForExistence(timeout: 10))
        app.tabBars.buttons["급식"].tap()
        XCTAssertTrue(app.navigationBars["급식"].waitForExistence(timeout: 10))
        app.tabBars.buttons["MY"].tap()
        XCTAssertTrue(app.navigationBars["MY"].waitForExistence(timeout: 10))

        button(startingWith: "알림").tap()
        XCTAssertTrue(app.navigationBars["알림 설정"].waitForExistence(timeout: 10), "MY → 알림 설정 이동 실패")
        app.navigationBars["알림 설정"].buttons.firstMatch.tap()

        app.tabBars.buttons["홈"].tap()
        let schedule = app.buttons["학사 일정 전체 보기"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 10), "홈에 학사 일정 전체 보기가 없음")
        schedule.tap()
        XCTAssertTrue(app.navigationBars["학사 일정"].waitForExistence(timeout: 10), "홈 → 학사 일정 이동 실패")
    }

    // MARK: 시간표 수정 · 저장 · 되돌리기

    func testTimetableEditSaveAndRevert() {
        launch("timetable")
        let row = button(startingWith: "3교시")
        XCTAssertTrue(row.waitForExistence(timeout: 25), "시간표 3교시가 보이지 않음")
        row.tap()

        let field = app.textFields["과목 이름"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "수정 시트가 열리지 않음")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        field.typeText("UITestSubject")
        app.buttons["저장"].tap()

        XCTAssertTrue(button(containing: "UITestSubject").waitForExistence(timeout: 10), "저장한 과목이 시간표에 반영되지 않음")
        attachScreen("timetable-edited")

        button(containing: "UITestSubject").tap()
        let revert = app.buttons["학교 정보로 되돌리기"]
        XCTAssertTrue(revert.waitForExistence(timeout: 10), "되돌리기 버튼이 없음")
        revert.tap()
        XCTAssertFalse(button(containing: "UITestSubject").waitForExistence(timeout: 3), "되돌린 뒤에도 수정 내용이 남아 있음")
    }

    // MARK: 시간표 일주일 표에서 수정 화면 열기

    func testWeekGridOpensEditor() {
        launch("timetable")
        XCTAssertTrue(button(startingWith: "3교시").waitForExistence(timeout: 25), "시간표가 뜨지 않음")
        app.buttons["일주일"].tap()
        let cell = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND NOT (label CONTAINS %@)", "2교시", "수업 없음")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10), "일주일 표가 보이지 않음")
        attachScreen("week-grid")
        cell.tap()
        XCTAssertTrue(app.textFields["과목 이름"].waitForExistence(timeout: 10), "칸을 눌러도 수정 화면이 열리지 않음")
        app.buttons["닫기"].tap()
    }

    // MARK: 시간표 이미지 공유

    func testTimetableShareOpensShareSheet() {
        launch("timetable")
        XCTAssertTrue(button(startingWith: "3교시").waitForExistence(timeout: 25))
        app.buttons["시간표 메뉴"].tap()
        app.buttons["시간표 공유"].tap()

        let share = app.buttons["이미지로 공유하기"]
        XCTAssertTrue(share.waitForExistence(timeout: 20), "공유 이미지가 준비되지 않음")
        share.tap()

        // iOS 공유 창
        let sheet = app.otherElements["ActivityListView"]
        let opened = sheet.waitForExistence(timeout: 15)
            || app.navigationBars["UIActivityContentView"].exists
            || app.buttons["Copy"].exists
            || app.cells["Copy"].exists
            || app.staticTexts["Copy"].exists
            || app.staticTexts["Save to Files"].exists
        attachScreen("share-sheet")
        XCTAssertTrue(opened, "공유 창이 열리지 않음\n" + app.debugDescription.prefix(3000))
    }

    // MARK: 급식 날짜 변경

    func testMealDateChange() {
        launch("meal")
        let title = app.staticTexts["periodTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), "급식 화면이 뜨지 않음")
        let today = title.label

        // 일간: 하루씩 이동
        app.buttons["다음"].tap()
        XCTAssertNotEqual(title.label, today, "다음 날로 이동하지 않음")
        let reset = app.buttons["오늘"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5), "오늘 버튼이 나타나지 않음")
        reset.tap()
        XCTAssertEqual(title.label, today, "오늘로 돌아오지 않음")

        // 날짜 띠에서 다른 날 선택
        let days = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "요일"))
        XCTAssertGreaterThanOrEqual(days.count, 7, "날짜 띠가 7일이 아님")
        let target = days.element(boundBy: 3)
        target.tap()
        XCTAssertTrue(target.isSelected, "날짜를 눌러도 선택되지 않음")

        // 주간 · 월간 전환
        app.buttons["주간"].tap()
        XCTAssertTrue(title.label.contains(" – "), "주간 제목이 아님: \(title.label)")
        app.buttons["월간"].tap()
        XCTAssertTrue(title.label.contains("년"), "월간 제목이 아님: \(title.label)")
        let monthDays = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "급식"))
        XCTAssertGreaterThanOrEqual(monthDays.count, 28, "월간 달력이 보이지 않음")
        attachScreen("meal-monthly")
    }

    // MARK: 일정 추가 · 삭제

    func testAddAndDeleteEvent() {
        launch("schedule")
        let add = app.buttons["일정 추가"]
        XCTAssertTrue(add.waitForExistence(timeout: 20), "학사 일정 화면이 뜨지 않음")
        add.tap()

        let field = app.textFields["일정 이름"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "일정 추가 시트가 열리지 않음")
        field.tap()
        field.typeText("UITest Event")
        app.buttons["저장"].tap()

        XCTAssertTrue(app.staticTexts["UITest Event"].waitForExistence(timeout: 10), "추가한 일정이 보이지 않음")
        attachScreen("event-added")

        // 상세 → 수정
        let row = app.buttons["UITest Event, 개인 일정"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "일정 줄을 누를 수 없음")
        row.tap()
        let edit = app.buttons["일정 수정"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "일정 상세가 열리지 않음")
        attachScreen("event-detail")
        edit.tap()
        let editField = app.textFields["일정 이름"]
        XCTAssertTrue(editField.waitForExistence(timeout: 10), "수정 화면이 열리지 않음")
        editField.tap()
        editField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        editField.typeText("UITest Edited")
        app.buttons["수행평가"].tap()
        app.buttons["저장"].tap()
        XCTAssertTrue(app.staticTexts["UITest Edited"].waitForExistence(timeout: 10), "수정한 일정 이름이 반영되지 않음")
        XCTAssertTrue(app.buttons["UITest Edited, 수행평가"].exists, "수정한 유형이 반영되지 않음")

        let delete = app.buttons["UITest Edited 삭제"]
        XCTAssertTrue(delete.exists, "삭제 버튼이 없음")
        delete.tap()
        XCTAssertFalse(app.staticTexts["UITest Edited"].waitForExistence(timeout: 3), "삭제한 일정이 남아 있음")
    }

    // MARK: 알림 설정

    func testNotificationToggle() {
        launch("notifications")
        let toggle = app.switches["오늘의 시간표"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 20), "알림 설정 화면이 뜨지 않음")
        XCTAssertEqual(toggle.value as? String, "0", "알림이 기본으로 켜져 있음")

        let inner = toggle.switches.firstMatch
        (inner.exists ? inner : toggle).tap()

        // 처음 켤 때 뜨는 시스템 권한 창
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 8) { allow.tap() }

        let on = NSPredicate(format: "value == %@", "1")
        expectation(for: on, evaluatedWith: toggle)
        waitForExpectations(timeout: 10)
        attachScreen("notification-on")
    }

    // MARK: 오류 화면

    func testErrorStateWhenServerUnreachable() {
        launch("home", extra: ["-debugBaseURL", "https://unreachable.invalid/hub"])
        XCTAssertTrue(
            app.staticTexts["시간표를 불러오지 못했어요"].waitForExistence(timeout: 40),
            "서버에 연결할 수 없을 때 오류 화면이 나오지 않음 (로딩이 끝나지 않음)"
        )
        XCTAssertTrue(app.buttons["다시 시도"].firstMatch.exists, "다시 시도 버튼이 없음")
        attachScreen("error-state")
    }
}
