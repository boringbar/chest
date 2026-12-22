import AppKit
import Combine
import SwiftUI

/// First-launch window: what Chest does, how to use it, and what it needs, each with its
/// live status: Accessibility, with a button that opens its pane of System Settings, and the
/// two protected files, each with a button that asks for it (`FileAccess`).
@MainActor
final class WelcomeWindowController {
    private var window: NSWindow?
    private var hosting: NSHostingController<WelcomeView>?

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: makeView(maxHeight: nil))
            self.hosting = hosting
            fitToScreen()
            let window = NSWindow(contentViewController: hosting)
            window.title = "Welcome to Chest"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            // Size to the content before centring; the hosting view sizes itself lazily.
            window.setContentSize(hosting.view.fittingSize)
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        // Activation is a request that a frontmost app may decline (a terminal running
        // `swift run`, say); the window shows either way.
        window?.orderFrontRegardless()
    }

    func close() {
        window?.close()
    }

    private func makeView(maxHeight: CGFloat?) -> WelcomeView {
        WelcomeView(
            maxHeight: maxHeight,
            onDone: { [weak self] in self?.close() },
            onAccessibilityGranted: { [weak self] in self?.accessibilityGranted() }
        )
    }

    /// The steps for granting Accessibility make the window taller than a 13" screen can
    /// show. When it would not fit, it takes the screen's height and scrolls, with the button
    /// pinned below; once the steps go, it fits again and stops scrolling.
    private func fitToScreen() {
        guard let hosting else { return }
        hosting.rootView = makeView(maxHeight: nil)
        // The title bar sits over the content (full-size content view) and adds to it.
        let titleBar = NSWindow.frameRect(forContentRect: .zero, styleMask: .titled).height
        let limit = ((window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800) - 40 - titleBar
        if hosting.view.fittingSize.height > limit {
            hosting.rootView = makeView(maxHeight: limit)
        }
    }

    private func accessibilityGranted() {
        fitToScreen()
        comeForward()
    }

    /// Once Accessibility is granted in System Settings the window would stay behind it, and
    /// Chest has no Dock icon to bring it back with.
    private func comeForward() {
        guard let window, window.isVisible else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}

private struct WelcomeView: View {
    /// Set when the content is taller than the screen allows: it then scrolls.
    let maxHeight: CGFloat?
    let onDone: () -> Void
    let onAccessibilityGranted: () -> Void

    @State private var hasAccessibility = Permissions.hasAccessibility
    @State private var hasFiles = Dictionary(uniqueKeysWithValues: ProtectedFile.allCases.map { ($0, Permissions.hasFile($0)) })
    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            if maxHeight != nil {
                ScrollView(.vertical) {
                    content.padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 20)
                }
                Divider()
                footer.padding(.horizontal, 24).padding(.vertical, 16)
            } else {
                content.padding(.horizontal, 24).padding(.top, 32)
                footer.padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 24)
            }
        }
        .frame(width: 460)
        .frame(height: maxHeight)
        .onReceive(refresh) { _ in
            hasAccessibility = Permissions.hasAccessibility
            for file in ProtectedFile.allCases { hasFiles[file] = Permissions.hasFile(file) }
        }
        .onChange(of: hasAccessibility) { _, granted in
            if granted { onAccessibilityGranted() }
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button(hasAccessibility && !hasFiles.values.contains(false) ? "Get Started" : "Later", action: onDone)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                AppIcon()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chest").font(.title2.weight(.semibold))
                    Text("Tuck menu bar items away, open them when you need them.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Step(symbol: "command", text: "Hold ⌘ and drag a menu bar item onto the chest that appears under the dot to keep it in the drawer, or leave it left of the dot to hide it there.")
                Step(symbol: "circle.fill", text: "Click the dot to bring back the hidden items and open the drawer.")
                Step(symbol: "cursorarrow.click", text: "Click an item in the drawer to use it. Drag it to the menu bar to put it back.")
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                Text("Chest needs three permissions").font(.headline)
                PermissionRow(
                    title: "System & App Protection Override",
                    detail: "Called Accessibility before macOS 27.3. To see where menu bar items are, and to open them from the drawer.",
                    isGranted: hasAccessibility,
                    actionTitle: "Open Settings…",
                    action: Permissions.requestAccessibility,
                    steps: [
                        "Click **Open Settings…**, then **+** below the list, and choose **Chest**.",
                        "Choose **Override System Protections**. With **Choose Apps**, Chest can't see the menu bar items of apps you don't pick.",
                        "macOS lists everything an app with this access could do. Click **OK** on each item (scroll for all five), then **Allow System & App Protection Override**, and enter your password.",
                    ],
                    stepsNote: "macOS shows this red warning for every app that uses Accessibility. Chest only reads the menu bar and opens its items."
                )
                ForEach(ProtectedFile.allCases, id: \.self) { file in
                    PermissionRow(
                        title: file.title,
                        detail: file.detail,
                        isGranted: hasFiles[file] ?? false,
                        actionTitle: "Choose File…",
                        action: { FileAccess.choose(file) { hasFiles[file] = $0 } }
                    )
                }
            }
        }
    }
}

/// Chest's own icon. A build run outside the app bundle (`swift run`) has none, so it shows
/// the chest symbol instead.
private struct AppIcon: View {
    var body: some View {
        if Bundle.main.url(forResource: "AppIcon", withExtension: "icns") != nil {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 76, height: 76)
        } else {
            Image(systemName: "archivebox.fill")
                .font(.system(size: 28))
                .foregroundStyle(.tint)
        }
    }
}

private struct Step: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .frame(width: 18)
                .foregroundStyle(.secondary)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let isGranted: Bool
    let actionTitle: String
    let action: () -> Void
    /// How to grant it by hand, shown until it is granted.
    var steps: [LocalizedStringKey] = []
    var stepsNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if !isGranted && !steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(index + 1).").monospacedDigit()
                            Text(step).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let stepsNote {
                        Text(stepsNote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.callout)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
                .padding(.leading, 28)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isGranted ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 16))
                .foregroundStyle(isGranted ? Color.green : Color.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if isGranted {
                Text("Granted").font(.callout).foregroundStyle(.secondary)
            } else {
                Button(actionTitle, action: action)
            }
        }
    }
}
