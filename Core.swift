// The timer's states and rules, its texts and its saved times. No UI.
import Foundation

enum Phase: Equatable { case work, rest }

struct Settings: Equatable {
    let workMinutes: Int
    let breakMinutes: Int
}

/// A break never waits for a start, so only work has a waiting state.
enum PomodoroState: Equatable {
    case ready
    case running(Phase, end: Date)
    case paused(Phase, left: TimeInterval)

    var phase: Phase {
        switch self {
        case .ready: return .work
        case .running(let phase, _), .paused(let phase, _): return phase
        }
    }
}

let allowedMinutes = 1...240
private let defaultSettings = Settings(workMinutes: 25, breakMinutes: 5)
private let workKey = "workMinutes"
private let breakKey = "breakMinutes"
private let secondsPerMinute = 60

private func duration(of phase: Phase, _ settings: Settings) -> TimeInterval {
    let minutes = phase == .work ? settings.workMinutes : settings.breakMinutes
    return TimeInterval(minutes * secondsPerMinute)
}

/// Starts a waiting round or resumes a paused one.
func started(_ state: PomodoroState, settings: Settings, now: Date) -> PomodoroState {
    switch state {
    case .ready: return .running(.work, end: now.addingTimeInterval(duration(of: .work, settings)))
    case .paused(let phase, let left): return .running(phase, end: now.addingTimeInterval(left))
    case .running: return state
    }
}

func paused(_ state: PomodoroState, now: Date) -> PomodoroState {
    guard case .running(let phase, let end) = state else { return state }
    return .paused(phase, left: max(0, end.timeIntervalSince(now)))
}

/// What follows the current phase: a running break after work, a waiting round after a break.
func skipped(_ state: PomodoroState, settings: Settings, now: Date) -> PomodoroState {
    switch state.phase {
    case .work: return .running(.rest, end: now.addingTimeInterval(duration(of: .rest, settings)))
    case .rest: return .ready
    }
}

/// Moves on when a running phase is over. `finished` names that phase, and is nil when nothing changed.
func advanced(_ state: PomodoroState, settings: Settings, now: Date) -> (state: PomodoroState, finished: Phase?) {
    guard case .running(let phase, let end) = state, now >= end else { return (state, nil) }
    return (skipped(state, settings: settings, now: now), phase)
}

/// Whole seconds still to go, rounded up so that 0:00 only shows when the time is over.
func secondsLeft(_ state: PomodoroState, settings: Settings, now: Date) -> Int {
    let left: TimeInterval
    switch state {
    case .ready: left = duration(of: .work, settings)
    case .running(_, let end): left = end.timeIntervalSince(now)
    case .paused(_, let remaining): left = remaining
    }
    // To the millisecond first: date arithmetic is a hair off, which must not add a second.
    let milliseconds = (left * 1000).rounded()
    return max(0, Int((milliseconds / 1000).rounded(.up)))
}

func clockText(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / secondsPerMinute, seconds % secondsPerMinute)
}

func buttonTitle(_ state: PomodoroState, settings: Settings, now: Date) -> String {
    let symbol: String
    switch state {
    case .paused: symbol = "⏸"
    case .ready, .running: symbol = state.phase == .work ? "🍅" : "☕"
    }
    return "\(symbol) \(clockText(secondsLeft(state, settings: settings, now: now)))"
}

func mainActionTitle(_ state: PomodoroState) -> String {
    switch state {
    case .ready: return "Start"
    case .running: return "Pause"
    case .paused: return "Resume"
    }
}

func skipTitle(_ state: PomodoroState) -> String {
    state.phase == .work ? "Skip to break" : "Skip to work"
}

/// A typed number of minutes: digits only, within `allowedMinutes`.
func parseMinutes(_ text: String) -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.allSatisfy(\.isWholeNumber), let minutes = Int(trimmed), allowedMinutes.contains(minutes) else {
        return nil
    }
    return minutes
}

/// The times offered in a menu: the presets, plus the current one if it is a custom time.
func choices(presets: [Int], current: Int) -> [Int] {
    Set(presets + [current]).sorted()
}

/// A missing or unusable saved value falls back to the default.
func loadSettings(from store: UserDefaults) -> Settings {
    func minutes(_ key: String, or fallback: Int) -> Int {
        guard let saved = store.object(forKey: key) as? Int, allowedMinutes.contains(saved) else { return fallback }
        return saved
    }
    return Settings(
        workMinutes: minutes(workKey, or: defaultSettings.workMinutes),
        breakMinutes: minutes(breakKey, or: defaultSettings.breakMinutes))
}

func saveSettings(_ settings: Settings, to store: UserDefaults) {
    store.set(settings.workMinutes, forKey: workKey)
    store.set(settings.breakMinutes, forKey: breakKey)
}
