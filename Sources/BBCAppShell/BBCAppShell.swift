import AppKit
import BBCFrame
import Foundation

/// Standard window configuration for Redbreva macOS games.
public struct BBCWindowConfig {
    public var title: String
    public var logicalSize: CGSize
    public var minSize: NSSize
    public var maxScale: CGFloat
    public var lockAspectRatio: Bool

    public init(
        title: String,
        logicalSize: CGSize = FrameLayout.logical,
        minSize: NSSize = NSSize(width: 640, height: 520),
        maxScale: CGFloat = 1.4,
        lockAspectRatio: Bool = true
    ) {
        self.title = title
        self.logicalSize = logicalSize
        self.minSize = minSize
        self.maxScale = maxScale
        self.lockAspectRatio = lockAspectRatio
    }
}

/// Describes one extra menu item injected into the shared `Game` or `View` menu.
public struct BBCMenuItemSpec {
    public var title: String
    public var keyEquivalent: String
    public var modifiers: NSEvent.ModifierFlags
    public var action: () -> Void

    public init(
        title: String,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = [],
        action: @escaping () -> Void
    ) {
        self.title = title
        self.keyEquivalent = keyEquivalent
        self.modifiers = modifiers
        self.action = action
    }
}

/// Standard `App` / `Game` / `View` menu bar configuration.
public struct BBCMenuConfig {
    public var appName: String
    public var pauseTitle: String
    public var onPauseResume: (() -> Void)?
    public var endGameTitle: String
    public var onEndGame: (() -> Void)?
    public var extraGameItems: [BBCMenuItemSpec]
    public var displayModeTitle: String
    public var onToggleDisplayMode: (() -> Void)?
    public var extraViewItems: [BBCMenuItemSpec]
    public var onToggleFullScreen: () -> Void

    public init(
        appName: String,
        pauseTitle: String = "Pause / Resume (F2)",
        onPauseResume: (() -> Void)? = nil,
        endGameTitle: String = "End Current Game (F11)",
        onEndGame: (() -> Void)? = nil,
        extraGameItems: [BBCMenuItemSpec] = [],
        displayModeTitle: String = "Hi-Res / BBC Micro Picture",
        onToggleDisplayMode: (() -> Void)? = nil,
        extraViewItems: [BBCMenuItemSpec] = [],
        onToggleFullScreen: @escaping () -> Void
    ) {
        self.appName = appName
        self.pauseTitle = pauseTitle
        self.onPauseResume = onPauseResume
        self.endGameTitle = endGameTitle
        self.onEndGame = onEndGame
        self.extraGameItems = extraGameItems
        self.displayModeTitle = displayModeTitle
        self.onToggleDisplayMode = onToggleDisplayMode
        self.extraViewItems = extraViewItems
        self.onToggleFullScreen = onToggleFullScreen
    }
}

private final class ClosureMenuTarget: NSObject {
    let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    @objc func invoke(_ sender: Any?) { handler() }
}

/// Shared macOS window, menu bar, and CLI launcher helpers (`--icon`, `--snapshot`).
public enum BBCAppShell {
    private static var menuTargets: [ClosureMenuTarget] = []

    /// Creates a centered, screen-fitted, aspect-locked game window with mouse-move tracking enabled.
    public static func makeWindow(_ config: BBCWindowConfig, delegate: NSWindowDelegate? = nil) -> NSWindow {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let k = min(
            config.maxScale,
            min(
                screen.width * 0.9 / max(1, config.logicalSize.width),
                screen.height * 0.9 / max(1, config.logicalSize.height)
            )
        )
        let w = config.logicalSize.width * k
        let h = config.logicalSize.height * k
        let rect = NSRect(x: screen.midX - w / 2, y: screen.midY - h / 2, width: w, height: h)

        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = config.title
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentMinSize = config.minSize
        if config.lockAspectRatio {
            window.contentAspectRatio = config.logicalSize
        }
        window.backgroundColor = .black
        window.colorSpace = .sRGB
        window.delegate = delegate
        window.acceptsMouseMovedEvents = true
        return window
    }

    /// Installs the standard Redbreva `App` / `Game` / `View` menu bar onto `NSApp.mainMenu`.
    public static func installStandardMenu(_ config: BBCMenuConfig) {
        menuTargets.removeAll()
        let main = NSMenu()

        func addItem(to menu: NSMenu, title: String, key: String = "", mods: NSEvent.ModifierFlags = [], handler: @escaping () -> Void) {
            let target = ClosureMenuTarget(handler)
            menuTargets.append(target)
            let item = menu.addItem(withTitle: title, action: #selector(ClosureMenuTarget.invoke(_:)), keyEquivalent: key)
            item.target = target
            if !mods.isEmpty { item.keyEquivalentModifierMask = mods }
        }

        // App menu
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About \(config.appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(config.appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(config.appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        // Game menu
        let gameItem = NSMenuItem()
        main.addItem(gameItem)
        let gameMenu = NSMenu(title: "Game")
        if let onPause = config.onPauseResume {
            addItem(to: gameMenu, title: config.pauseTitle, handler: onPause)
        }
        if let onEnd = config.onEndGame {
            addItem(to: gameMenu, title: config.endGameTitle, handler: onEnd)
        }
        if (!config.extraGameItems.isEmpty) && (config.onPauseResume != nil || config.onEndGame != nil) {
            gameMenu.addItem(.separator())
        }
        for spec in config.extraGameItems {
            addItem(to: gameMenu, title: spec.title, key: spec.keyEquivalent, mods: spec.modifiers, handler: spec.action)
        }
        gameItem.submenu = gameMenu

        // View menu
        let viewItem = NSMenuItem()
        main.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        if let onDisplay = config.onToggleDisplayMode {
            addItem(to: viewMenu, title: config.displayModeTitle, key: "g", handler: onDisplay)
        }
        for spec in config.extraViewItems {
            addItem(to: viewMenu, title: spec.title, key: spec.keyEquivalent, mods: spec.modifiers, handler: spec.action)
        }
        addItem(to: viewMenu, title: "Toggle Full Screen", key: "f", mods: [.command, .control], handler: config.onToggleFullScreen)
        viewItem.submenu = viewMenu

        NSApp.mainMenu = main
    }

    /// Parses standard `--icon <png>` and `--snapshot <dir>` CLI arguments.
    /// Returns `true` if a CLI handler ran (so the caller can exit cleanly with `exit(0)`).
    @discardableResult
    public static func handleStandardCLI(
        arguments: [String] = CommandLine.arguments,
        onIcon: ((URL) -> Void)? = nil,
        onSnapshot: ((URL) -> Void)? = nil
    ) -> Bool {
        if let onIcon, let i = arguments.firstIndex(of: "--icon"), i + 1 < arguments.count {
            onIcon(URL(fileURLWithPath: arguments[i + 1]))
            return true
        }
        if let onSnapshot, let i = arguments.firstIndex(of: "--snapshot"), i + 1 < arguments.count {
            onSnapshot(URL(fileURLWithPath: arguments[i + 1]))
            return true
        }
        return false
    }
}
