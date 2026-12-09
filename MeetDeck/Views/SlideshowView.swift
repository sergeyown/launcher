import SwiftUI
import AVFoundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Слайд-шоу фото и видео во время простоя комнаты. Любое касание закрывает его.
struct SlideshowView: View {
    let items: [URL]
    let interval: TimeInterval
    let onDismiss: () -> Void

    @State private var index = 0
    @State private var image: PlatformImage?
    @State private var player: AVPlayer?
    @State private var advanceTask: Task<Void, Never>?
    @State private var endObserver: NSObjectProtocol?

    var body: some View {
        ZStack {
            Color.black
            if let player {
                PlayerLayerView(player: player)
            } else if let image {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFit()
                    .id(index)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { onDismiss() }
        .onAppear { show(0) }
        .onDisappear { stop() }
        .animation(.easeInOut(duration: 0.8), value: index)
    }

    private func show(_ i: Int) {
        stop()
        guard !items.isEmpty else { return }
        index = i % items.count
        let url = items[index]
        if Storage.videoExtensions.contains(url.pathExtension.lowercased()) {
            image = nil
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            p.isMuted = true
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { _ in
                MainActor.assumeIsolated { show(index + 1) }
            }
            player = p
            p.play()
        } else {
            player = nil
            image = PlatformImageLoader.load(url)
            advanceTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(max(1, interval)))
                if !Task.isCancelled { show(index + 1) }
            }
        }
    }

    private func stop() {
        advanceTask?.cancel()
        advanceTask = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        player?.pause()
    }
}

#if os(macOS)
struct PlayerLayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        v.layer = CALayer()
        v.layer?.addSublayer(layer)
        layer.frame = v.bounds
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        if let layer = nsView.layer?.sublayers?.first as? AVPlayerLayer {
            layer.player = player
            layer.frame = nsView.bounds
        }
    }
}
#else
final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.playerLayer.videoGravity = .resizeAspect
        v.playerLayer.player = player
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.playerLayer.player = player
    }
}
#endif
