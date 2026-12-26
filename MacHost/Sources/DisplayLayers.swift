import SwiftUI

extension Color {
    static let signalOrange = Color(red: 1, green: 0.38, blue: 0.12)
    static let graphite = Color(red: 0.095, green: 0.098, blue: 0.11)
}

/// The screens float apart while looking for a tablet, then lock together.
struct DisplayLayers: View {
    enum Connection { case idle, waiting, streaming }

    let connection: Connection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var gap: CGFloat = 20

    var body: some View {
        let motion = reduceMotion && connection == .waiting ? .idle : connection
        ZStack {
            draftingGrid
            plate(face: Color(white: 0.73), edge: Color(white: 0.44))
                .offset(y: gap)
            plate(face: Color(white: 0.96), edge: Color(white: 0.72))
            plate(face: .signalOrange, edge: Color(red: 0.86, green: 0.26, blue: 0.03), screen: true)
                .offset(y: -gap)
        }
        .frame(width: 164, height: 126)
        .accessibilityHidden(true)
        .task(id: motion) {
            // A repeatForever animation can outlive the search and keep moving during a stream.
            if motion == .waiting {
                while !Task.isCancelled {
                    withAnimation(.easeInOut(duration: 1.25)) { gap = gap == 14 ? 24 : 14 }
                    try? await Task.sleep(for: .milliseconds(1250))
                }
            } else {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                    gap = motion == .streaming ? 6 : 20
                }
            }
        }
    }

    private var draftingGrid: some View {
        Canvas { context, size in
            var grid = Path()
            for x in stride(from: -336, through: 576, by: 48) {
                for slope: CGFloat in [-0.47, 0.47] {
                    grid.move(to: CGPoint(x: CGFloat(x), y: 0))
                    grid.addLine(to: CGPoint(x: CGFloat(x) + size.height / slope, y: size.height))
                }
            }
            context.stroke(grid, with: .color(.white.opacity(0.09)), lineWidth: 0.5)
            var marks = Path()
            for x: CGFloat in [55, 201] {
                for y: CGFloat in [22, size.height - 22] {
                    marks.move(to: CGPoint(x: x - 4, y: y))
                    marks.addLine(to: CGPoint(x: x + 4, y: y))
                    marks.move(to: CGPoint(x: x, y: y - 4))
                    marks.addLine(to: CGPoint(x: x, y: y + 4))
                }
            }
            context.stroke(marks, with: .color(.white.opacity(0.36)), lineWidth: 0.7)
        }
        .background(RadialGradient(colors: [.signalOrange.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: 110))
        .mask(LinearGradient(colors: [.clear, .white, .white, .white], startPoint: .leading, endPoint: .trailing))
        .frame(width: 256, height: 138)
    }

    private func plate(face: Color, edge: Color, screen: Bool = false) -> some View {
        Canvas { context, _ in
            let outline = Path { path in
                path.move(to: CGPoint(x: 2, y: 20))
                path.addLine(to: CGPoint(x: 43, y: 1))
                path.addQuadCurve(to: CGPoint(x: 49, y: 1), control: CGPoint(x: 46, y: -0.4))
                path.addLine(to: CGPoint(x: 114, y: 31))
                path.addQuadCurve(to: CGPoint(x: 114, y: 35), control: CGPoint(x: 118, y: 33))
                path.addLine(to: CGPoint(x: 73, y: 54))
                path.addQuadCurve(to: CGPoint(x: 67, y: 54), control: CGPoint(x: 70, y: 55.4))
                path.addLine(to: CGPoint(x: 2, y: 24))
                path.addQuadCurve(to: CGPoint(x: 2, y: 20), control: CGPoint(x: -2, y: 22))
            }
            let side = Path { path in
                path.move(to: CGPoint(x: 0, y: 22))
                path.addLine(to: CGPoint(x: 0, y: 28))
                path.addLine(to: CGPoint(x: 70, y: 60))
                path.addLine(to: CGPoint(x: 116, y: 39))
                path.addLine(to: CGPoint(x: 116, y: 33))
                path.closeSubpath()
            }
            if connection == .idle && !screen {
                context.fill(outline, with: .color(.graphite.opacity(0.8)))
                context.stroke(outline, with: .color(face.opacity(0.8)), lineWidth: 1)
                return
            }
            var rim = context
            rim.fill(outline.offsetBy(dx: 0, dy: 6), with: .color(edge))
            rim.fill(side, with: .color(edge))
            rim.clip(to: Path(CGRect(x: 70, y: 30, width: 46, height: 31)))
            rim.fill(outline.offsetBy(dx: 0, dy: 6), with: .color(.black.opacity(0.23)))
            context.fill(outline, with: .color(face))
            if screen {
                let inset = outline.applying(CGAffineTransform(a: 0.88, b: 0, c: 0, d: 0.88, tx: 6.96, ty: 3.3))
                context.stroke(inset, with: .color(.white.opacity(0.6)), lineWidth: 0.75)
                var port = Path()
                port.move(to: CGPoint(x: 88, y: 50))
                port.addLine(to: CGPoint(x: 97, y: 45.8))
                context.stroke(port, with: .color(.black.opacity(0.65)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
        }
        .frame(width: 116, height: 61)
        .shadow(color: .black.opacity(0.28), radius: 5, y: 4)
    }
}
