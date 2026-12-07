// The timer button in the menu bar, left of the context button, its menu and the custom-time question.
import AppKit

private let settingsSuite = "local.pomodoro"
private let refreshInterval: TimeInterval = 0.25
private let workPresets = [15, 25, 45, 50]
private let breakPresets = [5, 10, 15]
private let alarmSound = "Glass"

private let sidePadding: CGFloat = 8
/// Room a text label needs around its text (2 points on each side).
private let labelInset: CGFloat = 4
private let cornerRadius: CGFloat = 8
private let gapBetweenButtons: CGFloat = 6
/// The context button's place: its gap before the notch, its widest size, and its left edge without a notch.
private let contextGapBeforeNotch: CGFloat = 8
private let contextWidestWidth: CGFloat = 90
private let contextLeftEdgeWithoutNotch: CGFloat = 320
private let gapAboveMenu: CGFloat = 2
private let answerFieldSize = NSSize(width: 220, height: 24)

private let buttonFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

/// Left of the context button on the screen with a notch; otherwise right of it in the first screen's menu bar.
@MainActor
private func panelFrame(width: CGFloat) -> NSRect? {
    for screen in NSScreen.screens {
        guard let area = screen.auxiliaryTopLeftArea else { continue }
        let contextSpace = contextGapBeforeNotch + contextWidestWidth + gapBetweenButtons
        let right = screen.frame.minX + area.width - contextSpace
        return NSRect(x: right - width, y: screen.frame.maxY - area.height, width: width, height: area.height)
    }
    guard let screen = NSScreen.screens.first else { return nil }
    // The menu bar takes no space while it is hidden automatically, so fall back to its usual thickness.
    let height = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
    let left = screen.frame.minX + contextLeftEdgeWithoutNotch + contextWidestWidth + gapBetweenButtons
    return NSRect(x: left, y: screen.frame.maxY - height, width: width, height: height)
}

/// A stretchable rounded rectangle: the way to round the corners of a behind-window blur.
private func roundedMask(radius: CGFloat) -> NSImage {
    let side = radius * 2 + 1
    let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
        NSColor.black.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        return true
    }
    image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    image.resizingMode = .stretch
    return image
}

/// The clickable background. The first click counts, although this app is never the active one.
private final class ButtonView: NSVisualEffectView {
    var onClick: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The whole button takes the click, including the part covered by the label.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

@MainActor
private func makePanel(content: NSView) -> NSPanel {
    // Non-activating: clicking the button leaves the app being worked in active.
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
    // No .fullScreenAuxiliary: the button stays off full-screen apps.
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    panel.hidesOnDeactivate = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    // Dark to match the notch, and so the text stays readable in light mode too. The menu inherits it.
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.contentView = content
    return panel
}

/// Asks until the answer is a usable number of minutes. Nil when cancelled.
@MainActor
private func askMinutes(title: String, current: Int) -> Int? {
    let range = "A whole number from \(allowedMinutes.lowerBound) to \(allowedMinutes.upperBound)."
    let field = NSTextField(frame: NSRect(origin: .zero, size: answerFieldSize))
    field.stringValue = "\(current)"
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = range
    alert.accessoryView = field
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    while true {
        // Typing needs the app to be active, which this one otherwise never is.
        NSApplication.shared.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        if let minutes = parseMinutes(field.stringValue) { return minutes }
        alert.informativeText = "That is not a usable time. \(range)"
    }
}

@MainActor
private final class PomodoroButton: NSObject {
    private let store: UserDefaults
    private var settings: Settings
    private var state = PomodoroState.ready
    private let label = NSTextField(labelWithString: "")
    private let button = ButtonView()
    private lazy var panel = makePanel(content: button)

    init(store: UserDefaults) {
        self.store = store
        settings = loadSettings(from: store)
        super.init()
        button.material = .menu
        button.blendingMode = .behindWindow
        button.state = .active
        button.maskImage = roundedMask(radius: cornerRadius)
        label.maximumNumberOfLines = 1
        button.addSubview(label)
        button.onClick = { [weak self] in self?.openMenu() }
    }

    func start() {
        refresh()
        let timer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            // The timer is on the main run loop, so this runs on the main thread.
            MainActor.assumeIsolated { self?.refresh() }
        }
        // Common modes: the countdown keeps going while the menu or the question is open.
        RunLoop.main.add(timer, forMode: .common)
    }

    private func refresh() {
        let now = Date()
        let step = advanced(state, settings: settings, now: now)
        state = step.state
        if step.finished != nil { playAlarm() }
        show(buttonTitle(state, settings: settings, now: now))
    }

    private func playAlarm() {
        if NSSound(named: alarmSound)?.play() != true { NSSound.beep() }
    }

    private func show(_ title: String) {
        let isPaused = if case .paused = state { true } else { false }
        let color: NSColor = isPaused ? .secondaryLabelColor : .labelColor
        let text = NSAttributedString(string: title, attributes: [.font: buttonFont, .foregroundColor: color])
        let textWidth = ceil(text.size().width) + labelInset
        guard let frame = panelFrame(width: textWidth + 2 * sidePadding) else {
            panel.orderOut(nil)
            return
        }
        label.attributedStringValue = text
        panel.setFrame(frame, display: true)
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(x: sidePadding, y: ((frame.height - height) / 2).rounded(), width: textWidth, height: height)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    /// "Work time: 25 min" with the offered times and a custom one underneath.
    private func timeMenu(_ name: String, current: Int, presets: [Int], choose: Selector, custom: Selector) -> NSMenuItem {
        let submenu = NSMenu()
        for minutes in choices(presets: presets, current: current) {
            let choice = item("\(minutes) min", choose)
            choice.tag = minutes
            choice.state = minutes == current ? .on : .off
            submenu.addItem(choice)
        }
        submenu.addItem(.separator())
        submenu.addItem(item("Custom…", custom))
        let parent = NSMenuItem(title: "\(name): \(current) min", action: nil, keyEquivalent: "")
        parent.submenu = submenu
        return parent
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item(mainActionTitle(state), #selector(startOrPause)))
        menu.addItem(item("Reset", #selector(reset)))
        let skip = item(skipTitle(state), #selector(skip(_:)))
        skip.representedObject = state.phase
        menu.addItem(skip)
        menu.addItem(.separator())
        menu.addItem(timeMenu(
            "Work time", current: settings.workMinutes, presets: workPresets,
            choose: #selector(chooseWork(_:)), custom: #selector(customWork)))
        menu.addItem(timeMenu(
            "Break time", current: settings.breakMinutes, presets: breakPresets,
            choose: #selector(chooseBreak(_:)), custom: #selector(customBreak)))
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApplication.shared
        menu.addItem(quit)
        return menu
    }

    private func openMenu() {
        makeMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: -gapAboveMenu), in: button)
    }

    private func move(to next: PomodoroState) {
        state = next
        refresh()
    }

    private func apply(_ next: Settings) {
        settings = next
        saveSettings(next, to: store)
        refresh()
    }

    @objc private func startOrPause() {
        let now = Date()
        if case .running = state {
            move(to: paused(state, now: now))
        } else {
            move(to: started(state, settings: settings, now: now))
        }
    }

    @objc private func reset() {
        move(to: .ready)
    }

    @objc private func skip(_ sender: NSMenuItem) {
        // If the phase ended while the menu was open, it has already moved on: do not skip the next one too.
        guard sender.representedObject as? Phase == state.phase else { return }
        move(to: skipped(state, settings: settings, now: Date()))
    }

    @objc private func chooseWork(_ sender: NSMenuItem) {
        apply(Settings(workMinutes: sender.tag, breakMinutes: settings.breakMinutes))
    }

    @objc private func chooseBreak(_ sender: NSMenuItem) {
        apply(Settings(workMinutes: settings.workMinutes, breakMinutes: sender.tag))
    }

    @objc private func customWork() {
        guard let minutes = askMinutes(title: "Work time in minutes", current: settings.workMinutes) else { return }
        apply(Settings(workMinutes: minutes, breakMinutes: settings.breakMinutes))
    }

    @objc private func customBreak() {
        guard let minutes = askMinutes(title: "Break time in minutes", current: settings.breakMinutes) else { return }
        apply(Settings(workMinutes: settings.workMinutes, breakMinutes: minutes))
    }
}

// The top level of a program runs on the main thread.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let pomodoro = PomodoroButton(store: UserDefaults(suiteName: settingsSuite) ?? .standard)
    pomodoro.start()
    // The timer and the button hold it weakly, so it has to be kept alive here.
    withExtendedLifetime(pomodoro) { app.run() }
}
