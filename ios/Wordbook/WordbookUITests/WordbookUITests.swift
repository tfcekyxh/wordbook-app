import XCTest

final class WordbookUITests: XCTestCase {
    private var app: XCUIApplication!
    private var dbName: String = ""

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        dbName = "e2e-\(UUID().uuidString).db"

        app = XCUIApplication()
        app.launchEnvironment["WORDBOOK_TEST_DB"] = dbName
        app.launchEnvironment["WORDBOOK_TEST_CANDIDATES"] = "苹果|苹果果|Apple fruit"
    }

    override func tearDown() {
        app?.terminate()
        super.tearDown()
    }

    private func launchApp() {
        app.launch()
        XCTAssertTrue(app.textFields["wordInput"].waitForExistence(timeout: 15))
    }

    private func addWord(_ word: String) -> Int64 {
        let input = app.textFields["wordInput"]
        input.tap()
        input.typeText(word)
        app.buttons["addWordButton"].tap()
        XCTAssertTrue(app.staticTexts["已添加"].waitForExistence(timeout: 5))
        return 1
    }

    private func card(_ id: Int64) -> XCUIElement {
        app.otherElements["wordCard-\(id)"]
    }

    private func meaningField(_ id: Int64) -> XCUIElement {
        app.textFields["meaning-\(id)"]
    }

    private func waitForMeaning(_ text: String, id: Int64, timeout: TimeInterval = 10) {
        let field = meaningField(id)
        let predicate = NSPredicate(format: "value == %@", text)
        expectation(for: predicate, evaluatedWith: field, handler: nil)
        waitForExpectations(timeout: timeout, handler: nil)
    }

    func testColdLaunchShowsEmptyState() {
        launchApp()
        XCTAssertTrue(app.staticTexts["空"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["wordCount"].label, "0")
    }

    func testAddWordAppearsImmediatelyAndMeaningFillsAsynchronously() {
        launchApp()
        let id = addWord("apple")

        XCTAssertTrue(app.buttons["wordText-\(id)"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["wordInput"].value as? String ?? "", "")
        XCTAssertEqual(app.staticTexts["wordCount"].label, "1")
        waitForMeaning("苹果", id: id)
    }

    func testDuplicateWordIsRejected() {
        launchApp()
        _ = addWord("apple")
        waitForMeaning("苹果", id: 1)

        let input = app.textFields["wordInput"]
        input.tap()
        input.typeText("Apple")
        app.buttons["addWordButton"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '单词已存在'")).firstMatch.exists)
        XCTAssertEqual(app.staticTexts["wordCount"].label, "1")
    }

    func testCandidateSwitchPersistsMeaning() {
        launchApp()
        _ = addWord("apple")
        waitForMeaning("苹果", id: 1)

        XCTAssertTrue(app.buttons["swapMeaning-1"].waitForExistence(timeout: 5))
        app.buttons["swapMeaning-1"].tap()
        XCTAssertTrue(app.buttons["candidate-苹果果"].waitForExistence(timeout: 5))
        app.buttons["candidate-苹果果"].tap()
        waitForMeaning("苹果果", id: 1)
        XCTAssertTrue(app.staticTexts["已保存"].waitForExistence(timeout: 5))
    }

    /// Regression: tapping a candidate must update the card's visible meaning field.
    /// Previously the local @State kept the old value because onChange only synced when empty.
    func testCandidateSwitchUpdatesVisibleCardMeaning() {
        launchApp()
        _ = addWord("apple")
        waitForMeaning("苹果", id: 1)

        XCTAssertEqual(meaningField(1).value as? String ?? "", "苹果", "切换前显示首个候选")
        app.buttons["swapMeaning-1"].tap()
        XCTAssertTrue(app.buttons["candidate-Apple fruit"].waitForExistence(timeout: 5))
        app.buttons["candidate-Apple fruit"].tap()

        waitForMeaning("Apple fruit", id: 1)
        XCTAssertEqual(meaningField(1).value as? String ?? "", "Apple fruit", "切换后卡片显示新候选")

        app.terminate()
        launchApp()
        XCTAssertEqual(meaningField(1).value as? String ?? "", "Apple fruit", "冷重启后显示切换后的释义")
    }

    func testTagCreationDefaultAndAssignment() {
        launchApp()
        _ = addWord("apple")
        waitForMeaning("苹果", id: 1)

        app.buttons["wordText-1"].tap()
        let newTag = app.textFields["newTagInput"]
        XCTAssertTrue(newTag.waitForExistence(timeout: 5))
        newTag.tap()
        newTag.typeText("考研")
        app.buttons["addTagButton"].tap()
        XCTAssertTrue(app.buttons["tagCheckbox-考研"].waitForExistence(timeout: 5))

        app.buttons["tagDefault-考研"].tap()
        XCTAssertTrue(app.buttons["tagCheckbox-考研"].waitForExistence(timeout: 5))
        app.buttons["tagCheckbox-考研"].tap()
        app.buttons["saveWordTags"].tap()
        XCTAssertTrue(app.staticTexts["已更新"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["考研"].waitForExistence(timeout: 5))

        _ = addWord("book")
        waitForMeaning("苹果", id: 2)
        XCTAssertTrue(app.buttons["wordText-2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == '考研'")).count >= 2)
    }

    func testDeleteWordRequiresConfirmation() {
        launchApp()
        _ = addWord("apple")
        waitForMeaning("苹果", id: 1)

        app.buttons["deleteWord-1"].tap()
        XCTAssertTrue(app.buttons["删除"].waitForExistence(timeout: 5))
        app.buttons["删除"].tap()
        XCTAssertFalse(app.buttons["wordText-1"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["wordCount"].label, "0")
    }

    func testDataPersistsAcrossRelaunch() {
        launchApp()
        _ = addWord("apple")
        waitForMeaning("苹果", id: 1)

        app.terminate()
        launchApp()
        XCTAssertTrue(app.buttons["wordText-1"].waitForExistence(timeout: 10))
        XCTAssertEqual(meaningField(1).value as? String ?? "", "苹果")
    }

}
