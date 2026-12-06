import AVFoundation
import SwiftUI

struct MirrorView: View {
    @State private var capture = MirrorCapture()
    @State private var cursor = CursorHider()

    var body: some View {
        GeometryReader { proxy in
            Stage(
                scale: min(proxy.size.width / Stage.canvas.width, proxy.size.height / Stage.canvas.height),
                screenSize: capture.screenSize,
                isConnected: capture.deviceName != nil,
                layer: capture.pipeline.displayLayer
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(.black)
        .ignoresSafeArea()
        .task { await capture.start() }
        .onContinuousHover { _ in cursor.hideWhenIdle() }
    }
}

@MainActor
private final class CursorHider {
    private var task: Task<Void, Never>?

    func hideWhenIdle() {
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }
}

private struct Stage: View {
    static let canvas = CGSize(width: 1920, height: 1080)
    static let centerX: CGFloat = 950
    static let bottomInset: CGFloat = 64
    static let phoneTop: CGFloat = 184
    static let phoneHeight: CGFloat = canvas.height - bottomInset - phoneTop
    static let bezelRatio: CGFloat = 0.028
    static let textColor = Color(red: 0xF2 / 255, green: 0xF4 / 255, blue: 0xF8 / 255)
    static let logo = Bundle.main.url(forResource: "sogon", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
    static let qr = Bundle.main.url(forResource: "testflight-qr", withExtension: "png")
        .flatMap(NSImage.init(contentsOf:))

    let scale: CGFloat
    let screenSize: CGSize
    let isConnected: Bool
    let layer: CALayer

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(red: 0x07 / 255, green: 0x08 / 255, blue: 0x16 / 255), .black],
                startPoint: .top,
                endPoint: .bottom
            )

            glow(color: Color(red: 0x5A / 255, green: 0x5F / 255, blue: 0x6B / 255), width: 560, height: 820, blur: 140)
            glow(color: Color(red: 0x50 / 255, green: 0x8B / 255, blue: 0xFA / 255).opacity(0.35),
                 width: 380, height: 600, blur: 110)

            if let logo = Self.logo {
                Image(nsImage: logo)
                    .resizable()
                    .frame(width: 560 * scale, height: 176 * scale)
                    .position(x: Self.centerX * scale, y: 136 * scale)
            }

            phone

            VStack(alignment: .leading, spacing: 13) {
                if let qr = Self.qr {
                    Image(nsImage: qr)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: 207, height: 207)
                }
                Text("Now Live on TestFlight")
                    .font(.custom("Pretendard-Medium", size: 20))
            }
            .foregroundStyle(Self.textColor)
            .fixedSize()
            .padding(.leading, Self.bottomInset * scale)
            .padding(.bottom, Self.bottomInset * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(width: Self.canvas.width * scale, height: Self.canvas.height * scale)
        .clipped()
    }

    private func glow(color: Color, width: CGFloat, height: CGFloat, blur: CGFloat) -> some View {
        Ellipse()
            .fill(color)
            .frame(width: width * scale, height: height * scale)
            .rotationEffect(.degrees(-5.23))
            .blur(radius: blur * scale)
            .position(x: Self.centerX * scale, y: (Self.phoneTop + Self.phoneHeight / 2 + 20) * scale)
    }

    private var phone: some View {
        let ratio = screenSize.width / screenSize.height
        let screenHeight = Self.phoneHeight / (1 + 2 * Self.bezelRatio * ratio)
        let screen = CGSize(width: screenHeight * ratio * scale, height: screenHeight * scale)
        let radius = screen.width * 0.148
        let bezel = screen.width * Self.bezelRatio

        return ZStack {
            DisplayLayerView(layer: layer, cornerRadius: radius)
                .opacity(isConnected ? 1 : 0)
            if !isConnected {
                Text("Connect iPhone with a cable")
                    .font(.custom("Pretendard-Medium", size: 15 * scale))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(width: screen.width, height: screen.height)
        .padding(bezel)
        .background(
            RoundedRectangle(cornerRadius: radius + bezel, style: .continuous)
                .fill(Color(white: 0.06))
                .strokeBorder(Color(white: 0.22), lineWidth: 1.5 * scale)
        )
        .position(x: Self.centerX * scale, y: (Self.phoneTop + Self.phoneHeight / 2) * scale)
    }
}

private struct DisplayLayerView: NSViewRepresentable {
    let layer: CALayer
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        layer.cornerRadius = cornerRadius
    }
}
