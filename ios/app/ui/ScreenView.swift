// A live view of the Mac's screen, shown at the top of the Mac tab. It's a view, not remote control.
// Light on battery and data: a phone-sized picture, nothing downloaded when the screen hasn't changed,
// slower checks while it stays the same, and none at all while the tab or the app isn't in front.
import SwiftUI

struct LiveScreen: View {
    @Environment(AppModel.self) private var app
    let paused: Bool
    @Binding var updated: Date?
    @State private var image: UIImage?
    @State private var error: String?
    @State private var zoom: CGFloat = 1
    @State private var lastZoom: CGFloat = 1
    @State private var etag: String?
    @State private var unchangedCount = 0
    @State private var imageWidth = 0
    @Environment(\.scenePhase) private var phase

    /// About one frame a second while the screen changes, easing off to one every 6 s while it doesn't.
    private var interval: Duration { .milliseconds(min(6000, 1200 + unchangedCount * 800)) }
    /// Sharper when zoomed in.
    private var width: Int { zoom > 1.3 ? 1800 : 900 }

    var body: some View {
        VStack(spacing: 8) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(zoom)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .gesture(MagnificationGesture()
                        .onChanged { zoom = max(1, min(4, lastZoom * $0)) }
                        .onEnded { _ in lastZoom = zoom })
                    .onTapGesture(count: 2) { withAnimation { zoom = 1; lastZoom = 1 } }
                    .accessibilityLabel("The Mac's screen")
            } else if error == nil {
                ProgressView("Loading the Mac's screen…").frame(maxWidth: .infinity, minHeight: 160)
            }
            if let error { ErrorBanner(text: error) }
        }
        .task(id: paused || phase != .active) {
            guard !paused, phase == .active else { return }
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: interval)
            }
        }
    }

    private func load() async {
        guard let client = app.client else { return }
        do {
            let w = width
            // Reuse the ETag only at the same size: after zooming in, the sharper picture must come through.
            switch try await client.screen(width: w, quality: 0.55, etag: image == nil || w != imageWidth ? nil : etag) {
            case .unchanged:
                unchangedCount += 1
            case .image(let data, let newTag):
                if let img = UIImage(data: data) {
                    image = img
                    etag = newTag
                    imageWidth = w
                    unchangedCount = 0
                }
            }
            updated = Date()
            error = nil
        } catch JarvisError.server(let m) {
            error = m   // e.g. Screen Recording permission is off on the Mac
        } catch {
            // Leaving the tab cancels the fetch; that's not an error to show next time.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { return }
            self.error = error.localizedDescription
        }
    }
}
