import SwiftUI

@main
struct SogonMirrorApp: App {
    var body: some Scene {
        WindowGroup {
            MirrorView()
                .frame(minWidth: 640, minHeight: 360)
                .onAppear(perform: enterFullScreen)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 720)
    }

    private func enterFullScreen() {
        DispatchQueue.main.async {
            guard let window = NSApp.windows.first, !window.styleMask.contains(.fullScreen) else { return }
            window.toggleFullScreen(nil)
        }
    }
}
