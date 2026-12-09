import SwiftUI

/// Встроенная интерактивная доска для рисования на сенсорном экране.
struct WhiteboardView: View {
    let onClose: () -> Void

    struct Stroke: Identifiable {
        let id = UUID()
        var points: [CGPoint]
        var color: Color
        var width: CGFloat
    }

    @State private var strokes: [Stroke] = []
    @State private var current: Stroke?
    @State private var color: Color = .black
    @State private var width: CGFloat = 5
    @State private var eraser = false
    @State private var dark = false

    private let palette: [Color] = [.black, .white, Color(hex: "#E53935")!, Color(hex: "#1E88E5")!,
                                    Color(hex: "#43A047")!, Color(hex: "#FB8C00")!, Color(hex: "#8E24AA")!]

    private var paper: Color { dark ? Color(hex: "#1D2330")! : .white }

    var body: some View {
        ZStack(alignment: .top) {
            paper.ignoresSafeArea()

            Canvas { ctx, _ in
                for s in strokes + (current.map { [$0] } ?? []) {
                    var path = Path()
                    guard let first = s.points.first else { continue }
                    path.move(to: first)
                    if s.points.count == 1 {
                        path.addEllipse(in: CGRect(x: first.x - s.width / 2, y: first.y - s.width / 2, width: s.width, height: s.width))
                        ctx.fill(path, with: .color(s.color))
                        continue
                    }
                    for p in s.points.dropFirst() { path.addLine(to: p) }
                    ctx.stroke(path, with: .color(s.color),
                               style: StrokeStyle(lineWidth: s.width, lineCap: .round, lineJoin: .round))
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { v in
                        if current == nil {
                            current = Stroke(points: [v.location], color: eraser ? paper : color,
                                             width: eraser ? width * 6 : width)
                        } else {
                            current?.points.append(v.location)
                        }
                    }
                    .onEnded { _ in
                        if let c = current { strokes.append(c) }
                        current = nil
                    }
            )
            .ignoresSafeArea()

            toolbar
                .padding(.top, 20)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 14) {
            ForEach(Array(palette.enumerated()), id: \.offset) { _, c in
                Circle()
                    .fill(c)
                    .frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(.gray.opacity(0.5), lineWidth: 1))
                    .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: (!eraser && c == color) ? 4 : 0).padding(-5))
                    .onTapGesture { color = c; eraser = false }
            }
            Divider().frame(height: 30)
            ForEach([CGFloat(3), 6, 12], id: \.self) { w in
                Circle()
                    .fill(Color.gray)
                    .frame(width: w + 8, height: w + 8)
                    .frame(width: 34, height: 34)
                    .background(width == w ? Color.accentColor.opacity(0.25) : .clear, in: Circle())
                    .onTapGesture { width = w }
            }
            Divider().frame(height: 30)
            toolButton("eraser.fill", active: eraser) { eraser.toggle() }
            toolButton("arrow.uturn.backward") { if !strokes.isEmpty { strokes.removeLast() } }
            toolButton("trash") { strokes.removeAll() }
            toolButton(dark ? "sun.max.fill" : "moon.fill") { dark.toggle() }
            Divider().frame(height: 30)
            Button(action: onClose) {
                Label("Закрыть", systemImage: "xmark")
                    .font(.headline)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }

    private func toolButton(_ symbol: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(active ? Color.accentColor.opacity(0.25) : .clear, in: Circle())
        }
        .buttonStyle(.plain)
    }
}
