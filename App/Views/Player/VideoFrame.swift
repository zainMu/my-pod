import SwiftUI
import WebKit

/// Holds the one YouTube player, which moves between the full player and the floating window.
struct VideoFrame: UIViewRepresentable {
    let engine: YouTubeEngine

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        attach(to: view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}

    private func attach(to view: UIView) {
        let video = engine.webView
        video.frame = view.bounds
        video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(video)
    }
}

/// Keeps the video in sight while the user looks around the app. Its size is the smallest
/// YouTube allows, and its buttons sit below the picture, not over it.
struct FloatingVideo: View {
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @State private var isAtTop = false
    @State private var drag = CGSize.zero

    var body: some View {
        VStack(spacing: 0) {
            VideoFrame(engine: model.videoEngine).frame(width: 260, height: 200).clipShape(.rect(cornerRadius: 16, style: .continuous))
            HStack {
                Button("إغلاق الفيديو", systemImage: "xmark") { player.stop() }
                Spacer()
                Capsule().fill(.secondary).frame(width: 36, height: 5)
                Spacer()
                Button("تكبير", systemImage: "arrow.up.left.and.arrow.down.right") { model.isPlayerShown = true }
            }
            .labelStyle(.iconOnly).buttonStyle(.plain).font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12).frame(width: 260, height: 40).contentShape(.rect)
        }
        .padding(6)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .offset(drag)
        .gesture(DragGesture().onChanged { drag = $0.translation }.onEnded { end in
            withAnimation(.snappy) {
                if abs(end.translation.height) > 120 { isAtTop = end.translation.height < 0 }
                drag = .zero
            }
        })
        .padding(.top, 60).padding(.bottom, 130).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isAtTop ? .topTrailing : .bottomTrailing)
    }
}
