import SwiftUI
import AVFoundation

@main struct InfoHubApp: App {
    @State private var store = AppStore()
    @State private var player = PodcastPlayer()
    var body: some Scene {
        WindowGroup {
            RootView().environment(store).environment(player)
                // Keep app typography stable; reading-size preferences remain independent.
                .dynamicTypeSize(.large)
                .onAppear {
                    // Presented UIKit/SwiftUI hosts also need the same window-scene baseline.
                    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                        scene.traitOverrides.preferredContentSizeCategory = .large
                    }
                }
                .tint(.primary)
                .toggleStyle(SwitchToggleStyle(tint: .infoHubSelection))
                .task {
                    #if DEBUG
                    // Hosted unit tests provide their own stores and isolated network sessions.
                    if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
                    #endif
                    await store.start()
                }
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(PodcastPlayer.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var navigationSelectionWidth: CGFloat = 108
    @State private var selectedTab = 0
    @State private var discoveryPath: [NewsItem] = []
    @State private var readerScheme: ColorScheme?
    @State private var playerPresented = false
    @State private var loginDestination: LoginDestination?
    @State private var lastActive = Date.now
    @State private var footerHeight: CGFloat = 0
    private var footerVisible: Bool { selectedTab != 0 || discoveryPath.isEmpty }
    private var tabs: some View {
        TabView(selection: $selectedTab) {
            NavigationStack(path: $discoveryPath) {
                DiscoveryView().toolbar(.hidden, for: .tabBar)
                    .environment(\.newsPath, $discoveryPath)
            }.tabItem { Text("发现") }.tag(0)
            NavigationStack { SubscriptionsView().toolbar(.hidden, for: .tabBar) }.tabItem { Text("订阅") }.tag(1)
            NavigationStack {
                SettingsView { loginDestination = $0 }.toolbar(.hidden, for: .tabBar)
            }.tabItem { Text("我的") }.tag(2)
        }
        .toolbar(.hidden, for: .tabBar)
    }
    private var navigationItems: some View {
        HStack(spacing: 4) {
            // Original NavBar.js Ionicons: navigate-circle-outline, logo-rss, person-circle-outline.
            ForEach(Array([("发现", "\u{ed6f}"), ("订阅", "\u{ed0f}"), ("我的", "\u{edab}")].enumerated()), id: \.offset) { index, item in
                Button { selectedTab = index } label: {
                    HStack(spacing: 8) {
                        Text(item.1).font(.custom("Ionicons", size: index == 1 ? 20 : 24, relativeTo: .body)).accessibilityHidden(true)
                        Text(item.0).font(.subheadline.weight(selectedTab == index ? .semibold : .regular)).lineLimit(1)
                    }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Capsule())
                        .foregroundStyle(selectedTab == index || colorScheme == .dark ? Color.white : .secondary)
                }.buttonStyle(.plain)
                    .accessibilityLabel(item.0)
                    .accessibilityIdentifier("nav-\(index)")
                    .accessibilityAddTraits(selectedTab == index ? .isSelected : [])
            }
        }.background {
            GeometryReader { geometry in
                let width = max(0, (geometry.size.width - 8) / 3)
                // One persistent selection plate, like the original NavBar.js translateX.
                Capsule().fill(Color.infoHubSelection)
                    .padding(.horizontal, max(4, (width - navigationSelectionWidth) / 2)).padding(.vertical, 3)
                    .frame(width: width, height: geometry.size.height)
                    .offset(x: CGFloat(selectedTab) * (width + 4) * (layoutDirection == .rightToLeft ? -1 : 1))
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: selectedTab)
            }.allowsHitTesting(false).accessibilityHidden(true)
        }.padding(4)
    }
    private var navigationBar: some View {
        navigationItems.glassSurface(in: Capsule())
    }
    private var miniPlayer: some View {
        Group {
            if let item = player.item {
                HStack(spacing: 12) {
                    Button { playerPresented = true } label: {
                        HStack {
                            Artwork(url: item.image, symbol: "headphones").frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 10))
                            VStack(alignment: .leading) {
                                Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(item.raw["author"].text.nilIfEmpty ?? (player.isPlaying ? "正在播放" : "已暂停"))
                                    .font(.caption).lineLimit(1).accessibilityIdentifier("mini-player-metadata")
                                    .foregroundStyle(colorScheme == .dark ? Color(white: 170.0 / 255) : .secondary)
                            }
                            Spacer()
                        }
                    }.buttonStyle(.plain).accessibilityIdentifier("mini-player")
                    Button { player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 44, height: 44) }
                        .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
                        .accessibilityIdentifier("mini-player-toggle")
                }.padding(.horizontal, 12).padding(.vertical, 6)
            }
        }
    }
    var body: some View {
        GeometryReader { geometry in
            // Keep the footer outside TabView's changing page hosts.
            tabs
                .accessibilityHidden(loginDestination == .syncPrompt)
                // Keep offscreen feeds' scroll position stable while the Web reader hides the footer.
                .environment(\.appFooterHeight, footerHeight)
                .overlay(alignment: .bottom) {
                    if footerVisible {
                        VStack(spacing: 8) {
                            if player.item != nil {
                                miniPlayer.glassSurface()
                            }
                            navigationBar
                        }
                        .accessibilityHidden(loginDestination == .syncPrompt)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(maxWidth: 520)
                        // The page extends underneath glass and the home indicator, with no opaque shelf.
                        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, max(8, geometry.safeAreaInsets.bottom - 8))
                        .frame(maxWidth: .infinity)
                        .onGeometryChange(for: CGFloat.self) { footer in
                            footer.size.height
                        } action: { height in
                            // Measure the current controls directly, including decreases when playback ends.
                            if height > 0 { footerHeight = height }
                        }
                    }
                }
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        // The status bar follows the window appearance, even when the toolbar has its own scheme.
        .onPreferenceChange(ReaderSchemeKey.self) { readerScheme = $0 }
        .preferredColorScheme(footerVisible ? store.colorScheme : readerScheme ?? store.colorScheme)
        .allowsHitTesting(loginDestination != .syncPrompt)
        .overlay {
            // Cover the floating player and tab bar as well as the settings page.
            ZStack {
                if loginDestination == .syncPrompt {
                    SyncLoginPrompt(onCancel: { loginDestination = nil }, onLogin: { loginDestination = .email })
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: loginDestination == .syncPrompt)
        }
        .sheet(isPresented: Binding(get: { loginDestination == .email }, set: { if !$0 { loginDestination = nil } })) {
            LoginView()
        }
        .sheet(isPresented: $playerPresented) { PlayerView() }
        .sheet(isPresented: Binding(get: { store.update != nil }, set: { if !$0 { store.update = nil } })) {
            VStack(spacing: 24) {
                Image(systemName: "arrow.down.app").font(.largeTitle).foregroundStyle(.secondary)
                Text("新版本 \(store.update?["latestVersion"].text ?? "")").font(.title.bold())
                Text(store.update?["updateMessage"].text ?? "")
                HStack(spacing: 24) {
                    if store.update?["isMandatory"].flag != true {
                        Button { store.update = nil } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                            .accessibilityLabel("稍后")
                    }
                    if let url = webURL(store.update?["updateUrl"].text ?? "") {
                        Link(destination: url) { Image(systemName: "arrow.down.app").frame(width: 44, height: 44) }
                            .accessibilityLabel("前往更新")
                    }
                }.font(.headline)
            }.padding(28).presentationDetents([.medium])
                .interactiveDismissDisabled(store.update?["isMandatory"].flag == true)
        }
        .alert("无法完成操作", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button { store.error = nil } label: { Text("✓").accessibilityLabel("好") }.accessibilityLabel("好")
        } message: { Text(store.error ?? "") }
        .alert("InfoHub", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button { store.message = nil } label: { Text("✓").accessibilityLabel("好") }.accessibilityLabel("好")
        } message: { Text(store.message ?? "") }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && Date.now.timeIntervalSince(lastActive) > 600 {
                lastActive = .now
                Task { await store.refresh() }
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var newsPath: Binding<[NewsItem]>?
}

extension Color {
    static let infoHubSelection = Color(white: 64.0 / 255) // Original #404040 selection color.
}

extension View {
    /// Reserve scrollable space for the shared floating controls, not a fixed screen-size spacer.
    func avoidsAppFooter(readingClearance: CGFloat = 16) -> some View { modifier(AppFooterClearance(readingClearance: readingClearance)) }

    func glassSurface(tint: Color? = nil, in shape: some Shape = RoundedRectangle(cornerRadius: 24)) -> some View {
        modifier(GlassSurface(tint: tint, shape: shape))
    }

    /// Older navigation bars need their system backdrop when content scrolls under the controls.
    @ViewBuilder func floatingNavigationBar() -> some View {
        if #available(iOS 26, *) {
            toolbarBackground(.hidden, for: .navigationBar)
        } else {
            self
        }
    }
}

private enum AppFooterHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var appFooterHeight: CGFloat {
        get { self[AppFooterHeightKey.self] }
        set { self[AppFooterHeightKey.self] = newValue }
    }
}

private struct AppFooterClearance: ViewModifier {
    let readingClearance: CGFloat
    @Environment(\.appFooterHeight) private var height
    func body(content: Content) -> some View {
        // TabView hosts don't consistently forward an outer safeAreaInset to Form/List/page feeds.
        // Set the margins on the scrolling surface itself; nil preserves defaults in footer-free sheets.
        content.contentMargins(.bottom, height > 0 ? height + readingClearance : nil, for: .scrollContent)
            .contentMargins(.bottom, height > 0 ? height : nil, for: .scrollIndicators)
    }
}

private struct GlassSurface<S: Shape>: ViewModifier {
    let tint: Color?
    let shape: S
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content.background(tint ?? Color(uiColor: .secondarySystemBackground), in: shape)
                .overlay { shape.stroke(Color.primary.opacity(0.2), lineWidth: 1).allowsHitTesting(false) }
        } else if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(tint), in: shape)
        } else {
            // Keep the edge visible over both blank pages and moving feed content.
            content.background {
                shape.fill(.regularMaterial)
                    .overlay { shape.fill(tint ?? Color(uiColor: .systemBackground).opacity(0.5)) }
                    .overlay { shape.stroke(Color(uiColor: .separator), lineWidth: 1 / displayScale) }
                    .shadow(color: .black.opacity(0.07), radius: 6, y: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct Artwork: View {
    var url: URL?
    var symbol = "newspaper"
    var showsLoadingSkeleton = false

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            case .empty where showsLoadingSkeleton && url != nil:
                ArtworkSkeleton()
            default:
                Rectangle().fill(.quaternary).overlay { Image(systemName: symbol).foregroundStyle(.secondary) }
            }
        }.clipped().accessibilityHidden(true)
    }
}

private struct ArtworkSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                if !reduceMotion {
                    GeometryReader { geometry in
                        LinearGradient(colors: [.clear, .white.opacity(colorScheme == .dark ? 0.18 : 0.55), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .phaseAnimator([-1.0, 1.0]) { highlight, phase in
                                highlight.offset(x: phase * geometry.size.width)
                            } animation: { phase in
                                phase > 0 ? .linear(duration: 1.3) : nil
                            }
                    }
                }
            }
    }
}

struct ChannelIcon: View {
    let channel: Channel
    var onRSSImage: ((URL, Image) -> Void)?
    private static let menuIcons = NSCache<NSString, UIImage>()
    private static let menuSize = CGSize(width: 20, height: 20)

    // A native menu needs a finished bitmap. Reuse the rail's download at display resolution.
    static func rssMenuImage(_ image: Image, scale: CGFloat) -> UIImage? {
        let renderer = ImageRenderer(content: image.resizable().scaledToFit()
            .frame(width: menuSize.width, height: menuSize.height))
        renderer.scale = scale
        return renderer.uiImage?.withRenderingMode(.alwaysOriginal)
    }

    static func menuImage(for channel: Channel, rssImages: [URL: UIImage] = [:]) -> UIImage? {
        if let url = channel.rssIconURL, let image = rssImages[url] { return image }
        let asset = channel.isRSS ? "RSSIcon" : channel.assetName
        if let cached = menuIcons.object(forKey: asset as NSString) { return cached }
        guard let image = UIImage(named: asset) ?? UIImage(systemName: channel.symbol)?.withRenderingMode(.alwaysTemplate) else { return nil }
        // Native menus extract the UIImage, ignoring the SwiftUI icon's frame.
        let icon = UIGraphicsImageRenderer(size: menuSize).image { _ in
            image.draw(in: AVMakeRect(aspectRatio: image.size, insideRect: CGRect(origin: .zero, size: menuSize)))
        }.withRenderingMode(image.renderingMode)
        menuIcons.setObject(icon, forKey: asset as NSString)
        return icon
    }
    var body: some View {
        if channel.isRSS {
            let url = channel.rssIconURL
            AsyncImage(url: url) { phase in
                if let image = phase.image, let url {
                    image.resizable().scaledToFit()
                        .onAppear { onRSSImage?(url, image) }
                } else {
                    Image("RSSIcon").resizable().scaledToFit()
                }
            }.id(url).accessibilityHidden(true)
        } else if UIImage(named: channel.assetName) != nil {
            Image(channel.assetName).resizable().scaledToFit()
                // NN/g's original black/red mark needs a light plate on a dark or selected rail.
                .background(channel.code == "nnGroup" ? Color.white : .clear, in: Circle())
                .accessibilityHidden(true)
        } else {
            Image(systemName: channel.symbol).resizable().scaledToFit().foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }
}
