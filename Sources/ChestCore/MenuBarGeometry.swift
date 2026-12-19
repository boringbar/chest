import CoreGraphics

/// Menu bar geometry decisions, in Cocoa screen coordinates (origin at the bottom left of the
/// primary display) unless a name says otherwise.
public enum MenuBarGeometry {
    /// A menu hanging from a menu bar has its top edge at, or a few points below, the bar's
    /// bottom edge. Context menus elsewhere on screen do not count.
    public static let menuGap: CGFloat = 12

    /// How far into a menu bar a menu's top edge may reach. Measured on macOS 27: a status
    /// item's menu hangs 1 point below the bar.
    public static let menuOverlap: CGFloat = 2

    /// The menus among `menus` that hang from one of `menuBars`. A window whose top reaches
    /// into a menu bar covers it rather than hanging from it: an overlay some utilities keep
    /// on screen at the menu level, invisible and click-through, which is never a menu.
    public static func menuBarMenus(_ menus: [CGRect], menuBars: [CGRect]) -> [CGRect] {
        menus.filter { menu in
            menuBars.contains { bar in
                menu.maxY >= bar.minY - menuGap && menu.maxY <= bar.minY + menuOverlap
                    && menu.maxX > bar.minX && menu.minX < bar.maxX
            }
        }
    }

    /// Whether `window` covers one of `menuBars`, reaching past its middle. What a menu bar
    /// item opens (a menu, a popover, a panel) hangs below the bar, a popover's arrow a few
    /// points into it (measured on macOS 27: 4 points of a 30-point bar); a window that covers
    /// it is something else, such as a full-screen overlay.
    public static func coversMenuBar(_ window: CGRect, menuBars: [CGRect]) -> Bool {
        menuBars.contains { bar in
            window.maxY > bar.midY && window.minY < bar.maxY
                && window.maxX > bar.minX && window.minX < bar.maxX
        }
    }

    /// How far below a menu bar the top edge of something an item opened may sit, in points.
    /// Chosen, not measured: what was measured on macOS 27 sits much closer (a popover's
    /// arrow reaches into the bar, a SwiftUI window extra hangs 2 points below it); this
    /// leaves room for panels an app places a little lower.
    public static let panelGap: CGFloat = 40

    /// Whether `window` hangs from one of `menuBars`, as what a menu bar item opens (a menu,
    /// a popover, a panel) does: its top edge at, or a little below, the bar's bottom edge,
    /// without covering the bar (`coversMenuBar`). Widgets some apps keep on screen for good
    /// sit elsewhere: Wispr Flow's Flow bar, 120 by 72 points at level 1000, stays at the
    /// bottom of the active display. Taken for an open panel, it kept every item hidden left
    /// of the dot in the menu bar once the chest closed.
    public static func hangsFromMenuBar(_ window: CGRect, menuBars: [CGRect]) -> Bool {
        !coversMenuBar(window, menuBars: menuBars) && menuBars.contains { bar in
            window.maxY >= bar.minY - panelGap && window.maxY <= bar.maxY
                && window.maxX > bar.minX && window.minX < bar.maxX
        }
    }

    /// How much the margins of a window listed round what it shows may differ, in points.
    public static let marginTolerance: CGFloat = 1

    /// The part of `window` that shows, given the frames of its app's off-screen windows at
    /// the same level (`offScreen`). Measured on macOS 27.2 with an external display as the
    /// main one: a status item's menu, 236 by 258 points hanging 1 point below the bar, is
    /// listed on screen 75 points larger on every side, its top 44 points above the screen,
    /// and the menu itself is listed off screen. Taken whole, it covered the menu bar, so it
    /// was no menu, and a click in it closed the chest. So a window with an off-screen one
    /// centred inside it, the same margin on every side, is taken as that one. Any other
    /// window is returned as is: this only ever shrinks a frame to one the app listed.
    public static func shownFrame(_ window: CGRect, offScreen: [CGRect]) -> CGRect {
        offScreen.first { inner in
            guard inner.width >= minVisibleSide, inner.height >= minVisibleSide else { return false }
            let margins = [inner.minX - window.minX, window.maxX - inner.maxX, inner.minY - window.minY, window.maxY - inner.maxY]
            guard let least = margins.min(), let most = margins.max() else { return false }
            return least > 0 && most - least <= marginTolerance
        } ?? window
    }

    /// Least opacity, and least width and height in points, of a window that shows anything.
    public static let minVisibleAlpha = 0.05
    public static let minVisibleSide: CGFloat = 4

    /// Whether a window with `frame` and `alpha` shows anything. Some utilities keep a window
    /// on screen at a high level that is nearly transparent, tiny or both, to keep a service
    /// going: MonitorControl's "Gamma Activity Enforcer" is 1 by 1 point at 0.01 opacity, at
    /// the screen saver level. Taken for an open popover, it kept hidden items from ever
    /// going back.
    public static func isVisible(_ frame: CGRect, alpha: Double) -> Bool {
        alpha >= minVisibleAlpha && frame.width >= minVisibleSide && frame.height >= minVisibleSide
    }

    /// Whether a click at `point` is outside every menu bar, every menu hanging from one,
    /// and every rectangle in `keep` (the drawer, say).
    public static func isOutside(_ point: CGPoint, menuBars: [CGRect], menus: [CGRect], keep: [CGRect] = []) -> Bool {
        !menuBars.contains { $0.contains(point) }
            && !menuBarMenus(menus, menuBars: menuBars).contains { $0.contains(point) }
            && !keep.contains { $0.contains(point) }
    }

    /// Where an item dropped at `x` goes among `frames` (the other items in its menu bar,
    /// sorted left to right): the index of the first item whose centre is right of `x`.
    public static func insertionIndex(at x: CGFloat, among frames: [CGRect]) -> Int {
        frames.firstIndex { $0.midX > x } ?? frames.count
    }

    /// Origin of a drawer of `size` hanging under `dot`: centred on it, `gap` below the menu
    /// bar, and kept `inset` inside `screen`.
    public static func drawerOrigin(size: CGSize, under dot: CGRect, in screen: CGRect, gap: CGFloat = 6, inset: CGFloat = 8) -> CGPoint {
        let minX = screen.minX + inset
        let maxX = screen.maxX - inset - size.width
        let x = min(max(dot.midX - size.width / 2, minX), max(minX, maxX))
        return CGPoint(x: x.rounded(), y: (dot.minY - gap - size.height).rounded())
    }
}
