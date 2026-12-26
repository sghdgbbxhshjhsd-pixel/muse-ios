import SwiftUI

struct ContentView: View {
    @StateObject private var model = WebViewModel()
    @State private var buttonPos: CGPoint? = nil
    @State private var dragStartPos: CGPoint? = nil
    @State private var buttonDocked = true
    @State private var pulse = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                model.backdropColor
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.3),
                               value: model.backdropColor)

                // Web content fills bottom/leading/trailing; only the
                // top respects the safe area (status bar / Dynamic Island).
                WebView(model: model)
                    .ignoresSafeArea(.container,
                                     edges: [.bottom, .leading, .trailing])

                if model.isLoading && model.progress < 1 {
                    ProgressView(value: model.progress)
                        .progressViewStyle(.linear)
                        .tint(.orange)
                }

                menuButton(in: geo.size)

                if model.showSplash {
                    splashOverlay
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: model.showSplash)
        }
        .preferredColorScheme(model.themeMode == 1 ? .dark
            : (model.themeMode == 2 ? .light
               : (model.backdropIsDark ? .dark : .light)))
        .sheet(isPresented: $model.showMenu) {
            menuSheet
                .presentationDetents([.medium, .large])
        }
    }

    private var menuSheet: some View {
        NavigationStack {
            List {
                Section("应用") {
                    Button {
                        model.showMenu = false
                        model.loadHome()
                    } label: { Label("回首页", systemImage: "house") }
                    Button {
                        model.showMenu = false
                        model.reload()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    Button {
                        model.cycleTheme()
                    } label: {
                        Label(model.themeLabel,
                              systemImage: "circle.lefthalf.filled")
                    }
                    Button {
                        model.showMenu = false
                        model.openInSafari()
                    } label: {
                        Label("在 Safari 打开", systemImage: "safari")
                    }
                    Button {
                        model.showMenu = false
                        model.clearCache()
                    } label: {
                        Label("清除缓存（保留登录）",
                              systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }
            .navigationTitle("Muse Pro")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var splashOverlay: some View {
        ZStack {
            model.backdropColor.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "sparkles")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 76, height: 76)
                    .background(
                        RoundedRectangle(cornerRadius: 18)
                            .fill(LinearGradient(
                                colors: [Color(red: 0.35, green: 0.20,
                                               blue: 0.75),
                                         Color(red: 1.0, green: 0.55,
                                               blue: 0.15)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing))
                    )
                    .shadow(color: .purple.opacity(0.35), radius: 18,
                            x: 0, y: 6)
                    .scaleEffect(pulse ? 1.06 : 1.0)
                    .animation(.easeInOut(duration: 0.9)
                        .repeatForever(autoreverses: true), value: pulse)
                VStack(spacing: 4) {
                    Text("Muse Pro")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundColor(model.backdropIsDark
                                         ? .white : .black)
                    Text("muse.ai")
                        .font(.footnote)
                        .foregroundColor((model.backdropIsDark
                                          ? Color.white : Color.black)
                            .opacity(0.55))
                }
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule().fill(Color.orange)
                        .frame(width: 160 * max(0.08, min(1, model.progress)))
                        .animation(.easeOut(duration: 0.3),
                                   value: model.progress)
                }
                .frame(width: 160, height: 4)
            }
        }
        .onAppear { pulse = true }
    }

    /// Draggable menu button; snaps to the nearest edge and docks
    /// half-hidden so it does not cover the chat.
    private func menuButton(in size: CGSize) -> some View {
        let defaultPos = CGPoint(x: size.width - 2, y: size.height - 160)
        let pos = buttonPos ?? defaultPos
        return Image(systemName: "sparkles")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(.white.opacity(buttonDocked ? 0.55 : 0.9))
            .shadow(color: .black.opacity(0.4), radius: 4, x: 0, y: 1)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(pos)
            .animation(.easeOut(duration: 0.25), value: buttonPos)
            .animation(.easeOut(duration: 0.25), value: buttonDocked)
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        if dragStartPos == nil {
                            dragStartPos = pos
                            buttonDocked = false
                        }
                        let start = dragStartPos ?? pos
                        buttonPos = CGPoint(
                            x: start.x + value.translation.width,
                            y: start.y + value.translation.height)
                    }
                    .onEnded { _ in
                        let current = buttonPos ?? defaultPos
                        let snappedX = current.x < size.width / 2
                            ? 2 : size.width - 2
                        let clampedY = min(max(current.y, 90),
                                           size.height - 70)
                        buttonPos = CGPoint(x: snappedX, y: clampedY)
                        dragStartPos = nil
                        buttonDocked = true
                    }
            )
            .onTapGesture { model.showMenu = true }
    }
}
