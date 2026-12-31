// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

/// One page for the library and search. The width decides the frame, not the device: a compact width (an iPhone, an
/// iPad in a narrow window) gets one navigation stack with the chip row, a regular one a sidebar beside the grid.
struct LibraryRootView: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var library: LibraryModel
    @State private var wantedColumns: NavigationSplitViewVisibility?
    @State private var automaticColumns: NavigationSplitViewVisibility?

    init(library: LibraryModel = LibraryModel()) {
        _library = State(initialValue: library)
    }

    private var layoutSizeClass: UserInterfaceSizeClass? {
        #if DEBUG
        library.forcedSizeClass ?? sizeClass
        #else
        sizeClass
        #endif
    }

    /// A `-UITestMode` launch can say the scene is being captured, since a simulator never reports a real capture.
    private static var forcesSceneCapture: Bool {
        #if DEBUG
        LaunchMode.current == .uiTest && AppDefaults.store.value(for: Setting.uitestForcesSceneCapture)
        #else
        false
        #endif
    }

    var body: some View {
        ZStack {
            // Sibling behind `content` with `.onGeometryChange` inside `.ignoresSafeArea(.all)` so opening the
            // software keyboard on iPad landscape never shrinks `proxy.size.height` below `sidebarMinimumHeight` and
            // collapses the NavigationSplitView sidebar (M3 / B59).
            Color.clear
                .onGeometryChange(for: NavigationSplitViewVisibility?.self) { proxy in
                    proxy.size.width > 0
                        ? LibraryChrome.initialColumns(width: proxy.size.width, height: proxy.size.height)
                        : nil
                } action: { wanted in
                    wantedColumns = wanted
                    decideColumns()
                }
                .ignoresSafeArea(.all)
            content
        }
        .onChange(of: layoutSizeClass) { _, _ in
            automaticColumns = nil
            decideColumns()
        }
        #if DEBUG
        .overlay(alignment: .bottomLeading) { UITestLayout.swapControl(library: library, actual: sizeClass) }
        #endif
        .background(SceneCaptureReader { appState.secretReveal.isScreenCaptured = $0 || Self.forcesSceneCapture })
        .background(PrivacyCoverHost())
        .modifier(WelcomePresentation(onDismiss: handleWelcomeDismissed))
        .onAppear { appState.connectTextEdits(to: library) }
        .onChange(of: appState.hasBooted, initial: true) { _, booted in
            if booted, appState.keyRecoveryState == nil { appState.presentWelcomeOnFirstLaunch() }
        }
        .animation(Motion.animation(.pestoWash), value: appState.isHistoryLocked)
        .onChange(of: appState.isHistoryLocked) { _, locked in if locked { library.closeEverything() } }
        .task(id: scenePhase == .active ? appState.historyStore?.revision : nil) {
            guard scenePhase == .active, appState.historyStore != nil else { return }
            await appState.waitForTimedExpirations()
        }
    }

    @ViewBuilder
    private var content: some View {
        if let keyRecovery = appState.keyRecoveryState {
            KeyRecoveryScreenView(decision: keyRecovery) { library.openSettings(at: .sync) }.transition(.opacity)
        } else if appState.isHistoryLocked {
            LockScreenView().transition(.opacity)
        } else if let container = appState.historyContainer, let store = appState.historyStore {
            Group {
                if layoutSizeClass == .regular {
                    // Built only once the width has decided the columns: built with the default and changed after
                    // the first layout, the split view's pending transition wrote the sidebar back as shown.
                    if wantedColumns != nil { PadLibraryView(store: store) } else { Color.clear }
                } else {
                    PhoneLibraryView(store: store)
                }
            }
            .environment(library)
            .modifier(ForcedSizeClass(forced: library.forcedSizeClassIfDebug, actual: sizeClass))
            .modelContainer(container)
            .transition(.asymmetric(insertion: .opacity, removal: .identity))
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background:
                    library.noteDidEnterBackground(at: appState.clock())
                case .active:
                    library.handleDidBecomeActive(at: appState.clock())
                default:
                    break
                }
            }
            .onChange(of: appState.linkedClip, initial: true) { _, linked in
                guard let linked else { return }
                library.show(linked.id, opensDetail: linked.opensDetail)
                appState.linkedClip = nil
            }
            .onChange(of: appState.linkedSettings, initial: true) { _, linked in
                guard let linked else { return }
                switch linked.target {
                case .settings:
                    library.openSettings()
                case .keyboardSettings:
                    library.openSettings(at: .keyboard)
                case .quickInsertSetup:
                    library.showsQuickInsertSetup = true
                case .unlock, .importInbox:
                    break
                }
                appState.linkedSettings = nil
            }
            .onChange(of: appState.shortcutSearchQuery, initial: true) { _, pending in
                guard pending != nil, let query = appState.takeShortcutSearchQuery() else { return }
                library.openSearch(query)
            }
        } else if appState.hasBooted {
            ContentUnavailableView(
                "History Unavailable",
                systemImage: "exclamationmark.triangle",
                description: Text("Pesto could not open its history. Restart Pesto to try again.")
            )
        } else if !appState.showsWelcome, !appState.willPresentWelcomeOnFirstLaunch() {
            ProgressView()
        } else {
            Color.clear
        }
    }
}

extension LibraryRootView {
    private func handleWelcomeDismissed() {
        let startedSync = startRequestedSync()
        appState.inboxDidBecomeActive()
        if !startedSync {
            Task { await appState.clipboardDidBecomeActive() }
        }
    }

    /// Turn On Sync in the welcome: the library opens the sync flow once the welcome has gone.
    @discardableResult
    private func startRequestedSync() -> Bool {
        guard appState.takeSyncSetUpRequest(), let sync = appState.sync, !sync.isEnabled else { return false }
        if sync.canBeginSetUp { sync.beginSetUp() } else { library.picksSyncFolder = true }
        return true
    }

    /// A regular width starts with the sidebar shown or hidden by how wide the window is, and follows the width until
    /// the person shows or hides the sidebar themselves. A compact width keeps them decided too, so a change to regular
    /// (unfolding, a wider Split View) builds the split view with them instead of changing them under it.
    private func decideColumns() {
        guard let wanted = wantedColumns else { return }
        guard automaticColumns == nil || library.columns == automaticColumns else { return }
        automaticColumns = wanted
        library.columns = wanted
    }
}

private struct ForcedSizeClass: ViewModifier {
    let forced: UserInterfaceSizeClass?
    let actual: UserInterfaceSizeClass?

    func body(content: Content) -> some View {
        if let forced, forced != actual {
            content.environment(\.horizontalSizeClass, forced)
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func softBottomScrollEdge() -> some View {
        if #available(iOS 26, *) {
            scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            self
        }
    }
}
