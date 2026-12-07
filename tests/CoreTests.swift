// Tests for Core.swift. Run: sh build.sh core-tests && build/core-tests
import Foundation

// Only the single-threaded test run touches this.
nonisolated(unsafe) private var failures = 0

private func check<T: Equatable>(_ actual: T, _ expected: T, _ name: String, line: Int = #line) {
    guard actual != expected else { return }
    failures += 1
    print("FAIL \(name) (line \(line)): expected \(expected), got \(actual)")
}

private let now = Date(timeIntervalSinceReferenceDate: 800_000_000.123)
private let settings = Settings(workMinutes: 25, breakMinutes: 5)

private func later(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(seconds) }

private func testStartAndPause() {
    check(started(.ready, settings: settings, now: now), .running(.work, end: later(1500)), "start begins a work round")
    let working = PomodoroState.running(.work, end: later(1500))
    check(started(working, settings: settings, now: later(60)), working, "start leaves a running round alone")
    check(paused(working, now: later(60)), .paused(.work, left: 1440), "pause keeps the time left")
    check(paused(.ready, now: now), .ready, "pause does nothing before a start")
    check(paused(working, now: later(2000)), .paused(.work, left: 0), "pause never keeps a negative time")
    check(
        started(.paused(.rest, left: 90), settings: settings, now: later(500)),
        .running(.rest, end: later(590)), "resume continues the same phase with the time left")
}

private func testSkip() {
    let onBreak = PomodoroState.running(.rest, end: later(300))
    check(skipped(.ready, settings: settings, now: now), onBreak, "skip from waiting starts the break")
    check(skipped(.running(.work, end: later(900)), settings: settings, now: now), onBreak, "skip from work starts the break")
    check(skipped(.paused(.work, left: 30), settings: settings, now: now), onBreak, "skip from paused work starts the break")
    check(skipped(onBreak, settings: settings, now: now), .ready, "skip from a break waits for work")
    check(skipped(.paused(.rest, left: 30), settings: settings, now: now), .ready, "skip from a paused break waits for work")
}

private func testAdvance() {
    let working = PomodoroState.running(.work, end: later(1500))
    let early = advanced(working, settings: settings, now: later(1499))
    check(early.state, working, "a round that is not over stays")
    check(early.finished, nil, "nothing finished early")
    let over = advanced(working, settings: settings, now: later(1500))
    check(over.state, .running(.rest, end: later(1800)), "the break starts by itself")
    check(over.finished, .work, "work reported as finished")
    let afterSleep = advanced(working, settings: settings, now: later(9000))
    check(afterSleep.state, .running(.rest, end: later(9300)), "after sleep the break starts when noticed")
    let breakOver = advanced(.running(.rest, end: later(300)), settings: settings, now: later(300))
    check(breakOver.state, .ready, "after the break the next round waits")
    check(breakOver.finished, .rest, "break reported as finished")
    let held = advanced(.paused(.work, left: 0), settings: settings, now: later(10))
    check(held.state, .paused(.work, left: 0), "a paused round never advances")
    check(held.finished, nil, "nothing finished while paused")
}

private func testSecondsAndText() {
    check(secondsLeft(.ready, settings: settings, now: now), 1500, "waiting shows the work time")
    check(secondsLeft(.running(.work, end: later(1500)), settings: settings, now: now), 1500, "a fresh round shows the full time")
    check(secondsLeft(.running(.work, end: later(1500)), settings: settings, now: later(0.4)), 1500, "part seconds round up")
    check(secondsLeft(.running(.work, end: later(1500)), settings: settings, now: later(1)), 1499, "one second gone")
    check(secondsLeft(.running(.work, end: later(10)), settings: settings, now: later(60)), 0, "never negative")
    check(secondsLeft(.paused(.rest, left: 59.2), settings: settings, now: now), 60, "paused time rounds up")
    check(clockText(1500), "25:00", "minutes and seconds")
    check(clockText(299), "4:59", "minutes are not padded")
    check(clockText(5), "0:05", "under a minute")
    check(clockText(14400), "240:00", "the longest time")
}

private func testTitles() {
    check(buttonTitle(.ready, settings: settings, now: now), "🍅 25:00", "waiting")
    check(buttonTitle(.running(.work, end: later(1453)), settings: settings, now: now), "🍅 24:13", "working")
    check(buttonTitle(.running(.rest, end: later(299)), settings: settings, now: now), "☕ 4:59", "break")
    check(buttonTitle(.paused(.work, left: 1453), settings: settings, now: now), "⏸ 24:13", "paused")
    check(mainActionTitle(.ready), "Start", "waiting offers start")
    check(mainActionTitle(.running(.work, end: now)), "Pause", "running offers pause")
    check(mainActionTitle(.paused(.work, left: 1)), "Resume", "paused offers resume")
    check(skipTitle(.ready), "Skip to break", "skip from waiting")
    check(skipTitle(.paused(.rest, left: 1)), "Skip to work", "skip from a break")
}

private func testParseAndChoices() {
    check(parseMinutes("30"), 30, "a number")
    check(parseMinutes("  7 \n"), 7, "spaces are ignored")
    check(parseMinutes("1"), 1, "lowest")
    check(parseMinutes("240"), 240, "highest")
    for bad in ["0", "241", "-5", "+5", "2.5", "2,5", "ten", "", "99999999999999999999"] {
        check(parseMinutes(bad), nil, "rejects '\(bad)'")
    }
    check(choices(presets: [15, 25, 45, 50], current: 25), [15, 25, 45, 50], "a preset is not repeated")
    check(choices(presets: [5, 10, 15], current: 7), [5, 7, 10, 15], "a custom time joins the list in order")
}

private func testSettingsStorage() {
    let suite = "local.pomodoro.tests"
    guard let store = UserDefaults(suiteName: suite) else { return check(false, true, "test store opens") }
    store.removePersistentDomain(forName: suite)
    defer { store.removePersistentDomain(forName: suite) }
    check(loadSettings(from: store), Settings(workMinutes: 25, breakMinutes: 5), "defaults when nothing is saved")
    saveSettings(Settings(workMinutes: 50, breakMinutes: 12), to: store)
    check(loadSettings(from: store), Settings(workMinutes: 50, breakMinutes: 12), "saved times come back")
    store.set(0, forKey: "workMinutes")
    store.set("soon", forKey: "breakMinutes")
    check(loadSettings(from: store), Settings(workMinutes: 25, breakMinutes: 5), "bad saved values fall back")
}

@main
struct CoreTests {
    static func main() {
        testStartAndPause()
        testSkip()
        testAdvance()
        testSecondsAndText()
        testTitles()
        testParseAndChoices()
        testSettingsStorage()
        print(failures == 0 ? "core tests: all passed" : "core tests: \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
