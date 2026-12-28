// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 OrcaPad contributors
// Adapted for iPad Orca from Distribution/UITests/WorkflowTests.swift.
// Only the offline simulator project includes these tests.
import Metal
import UIKit
import XCTest

@MainActor
final class WorkflowTests: XCTestCase {
    private var app: XCUIApplication!
    private let machine = "Bambu Lab A1 0.4 nozzle"

    override func setUp() async throws {
        continueAfterFailure = false
        XCTAssertEqual(UIDevice.current.userInterfaceIdiom, .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    private func launch(_ tab: String, theme: String = "Light") {
        app = XCUIApplication()
        app.launchArguments = [
            "-tips.enabled", "NO", "-orcapad.initialTab", tab, "-app.theme", theme,
            "-preset.machine", machine, "-preset.filament", "Bambu PLA Basic @BBL A1",
            "-preset.process", "0.20mm Standard @BBL A1", "-slice.auto", "NO",
            "-autosave.intervalMinutes", "0"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["tab." + tab].waitForExistence(timeout: 60))
    }

    private func enabled(_ element: XCUIElement, timeout: TimeInterval = 60) {
        expectation(for: NSPredicate(format: "exists == true AND isEnabled == true"),
                    evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    private func folder() throws -> URL {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SHOTS_DIR"])
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func shot(_ name: String) throws {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(app.alerts.firstMatch.exists, "An alert obscures \(name)")
        let image = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let upright = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(at: .zero)
        }
        try XCTUnwrap(upright.pngData()).write(to: folder().appendingPathComponent(name + ".png"),
                                               options: .atomic)
    }

    func testDark() throws {
        launch("home", theme: "Dark")
        try shot("dark-home")
    }

    func testHome() throws {
        launch("home")
        try shot("home")
    }

    func testPreferences() throws {
        launch("home")
        app.buttons["menu.file"].tap()
        let settings = app.buttons["Preferences…"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Preferences"].waitForExistence(timeout: 10))
        try shot("preferences")
    }

    private func prepare(theme: String = "Light") {
        launch("prepare", theme: theme)
        let combo = app.buttons["combo.machine"]
        enabled(combo)
        expectation(for: NSPredicate(format: "label CONTAINS %@", machine), evaluatedWith: combo)
        waitForExpectations(timeout: 60)
    }

    private func chooser(_ kind: String) throws {
        prepare()
        let combo = app.buttons["combo." + kind]
        enabled(combo)
        combo.tap()
        XCTAssertTrue(app.textFields["presets.search"].waitForExistence(timeout: 10))
        try shot(kind)
    }

    func testPrinter() throws { try chooser("machine") }
    func testFilament() throws { try chooser("filament") }

    private func model() throws {
        prepare()
        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device in iPad Simulator")
        try gpu.name.write(to: folder().appendingPathComponent("metal.txt"), atomically: true, encoding: .utf8)
        let slice = app.buttons["action.slice"]
        XCTAssertTrue(slice.waitForExistence(timeout: 15))
        XCTAssertFalse(slice.isEnabled, "Expected an empty plate before STL import")
        app.open(try folder().appendingPathComponent("Cube.stl"))
        enabled(slice)
    }

    func testLayers() throws {
        try model()
        try shot("prepare")
        app.buttons["action.slice"].tap()
        let rail = app.descendants(matching: .any).matching(identifier: "preview.layerRange").firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: 240), "No toolpath after local slicing")
        let previous = app.buttons["preview.chevron.down"]
        enabled(previous)
        let original = try XCTUnwrap(rail.value as? String)
        previous.tap()
        expectation(for: NSPredicate(format: "value != %@", original), evaluatedWith: rail)
        waitForExpectations(timeout: 15)
        let changed = try XCTUnwrap(rail.value as? String)
        XCTAssertNotEqual(original, changed)
        try "\(original) → \(changed)\n".write(to: folder().appendingPathComponent("layers.txt"),
                                                atomically: true, encoding: .utf8)
        try shot("preview")
        app.buttons["tab.prepare"].tap()
        enabled(app.buttons["combo.machine"])
        app.buttons["menu.file"].tap()
        for item in ["Edit", "Select all"] {
            let command = app.buttons[item].firstMatch
            XCTAssertTrue(command.waitForExistence(timeout: 10))
            command.tap()
        }
        let pencil = app.buttons["plate.pencilEditsOnly"]
        enabled(pencil)
        if pencil.value as? String != "On" { pencil.tap() }
        let tools = app.buttons["plate.pencilTools"]
        enabled(tools)
        tools.tap()
        XCTAssertTrue(app.buttons["Paint supports"].firstMatch.waitForExistence(timeout: 10))
        try shot("pencil-tools")
    }
}
