import SwiftUI

struct TwoStrokeLogo: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ stroke: Color, _ width: CGFloat) {
                var p = Path()
                p.move(to: CGPoint(x: x1 * w, y: y1 * h))
                p.addLine(to: CGPoint(x: x2 * w, y: y2 * h))
                ctx.stroke(p, with: .color(stroke), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            line(0.50, 0.10, 0.50, 0.82, Color(red: 1, green: 0.165, blue: 0.165), 2.2)
            line(0.11, 0.88, 0.90, 0.12, Color(red: 1, green: 0.165, blue: 0.165), 2.2)
            line(0.50, 0.10, 0.50, 0.82, Color(red: 1, green: 0.416, blue: 0.416), 0.9)
            line(0.11, 0.88, 0.90, 0.12, Color(red: 1, green: 0.416, blue: 0.416), 0.9)
            line(0.50, 0.10, 0.50, 0.82, Color(red: 1, green: 0.882, blue: 0.882).opacity(0.9), 0.35)
            line(0.11, 0.88, 0.90, 0.12, Color(red: 1, green: 0.882, blue: 0.882).opacity(0.9), 0.35)
        }
        .shadow(color: Color(red: 1, green: 0.16, blue: 0.16).opacity(0.95), radius: 3)
        .shadow(color: HubTheme.mark.opacity(0.75), radius: 10)
        .accessibilityHidden(true)
    }
}

struct LuvMark: View {
    var heavy = false
    var body: some View {
        Image("LuvMark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: heavy ? 42 : 38, height: heavy ? 20 : 18)
            .opacity(heavy ? 1 : 0.52)
            .accessibilityHidden(true)
    }
}

struct HomeMark: View {
    var heavy = false
    var body: some View {
        Image(systemName: heavy ? "house.fill" : "house")
            .font(.system(size: heavy ? 20 : 17, weight: heavy ? .semibold : .regular))
            .accessibilityHidden(true)
    }
}

struct HerMark: View {
    var heavy = false
    var body: some View {
        Image("HerMark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: heavy ? 28 : 24, height: heavy ? 22 : 19)
            .opacity(heavy ? 1 : 0.52)
            .accessibilityHidden(true)
    }
}

struct TwinMark: View {
    var letter: Character
    var heavy = false
    var body: some View {
        Canvas { ctx, size in
            let mid = size.width / 2
            drawLetter(ctx: ctx, size: size, originX: mid)
            ctx.drawLayer { inner in
                inner.translateBy(x: mid, y: 0)
                inner.scaleBy(x: -1, y: 1)
                inner.translateBy(x: -mid, y: 0)
                drawLetter(ctx: inner, size: size, originX: mid)
            }
        }
        .frame(width: heavy ? 30 : 26, height: heavy ? 21 : 18)
        .accessibilityHidden(true)
    }

    private func drawLetter(ctx: GraphicsContext, size: CGSize, originX: CGFloat) {
        let s = size.height / 22
        var t = CGAffineTransform(translationX: originX, y: 0).scaledBy(x: s, y: s)
        let path = letter == "R" ? rPath() : bPath()
        ctx.fill(path.applying(t), with: .color(.primary), style: FillStyle(eoFill: true))
    }

    private func bPath() -> Path {
        var p = Path()
        p.addPath(Path(roundedRect: CGRect(x: 0, y: 1.4, width: 2.15, height: 19.2), cornerRadius: 0))
        p.move(to: CGPoint(x: 2.15, y: 1.4))
        p.addLine(to: CGPoint(x: 8.1, y: 1.4))
        p.addCurve(to: CGPoint(x: 14.3, y: 6.5), control1: CGPoint(x: 12.5, y: 1.4), control2: CGPoint(x: 14.3, y: 3.6))
        p.addCurve(to: CGPoint(x: 10.2, y: 10.7), control1: CGPoint(x: 14.3, y: 8.8), control2: CGPoint(x: 12.8, y: 10.3))
        p.addCurve(to: CGPoint(x: 15.1, y: 16.5), control1: CGPoint(x: 13.5, y: 11.2), control2: CGPoint(x: 15.1, y: 13.4))
        p.addCurve(to: CGPoint(x: 8, y: 20.6), control1: CGPoint(x: 15.1, y: 19.6), control2: CGPoint(x: 12.6, y: 20.6))
        p.addLine(to: CGPoint(x: 2.15, y: 20.6))
        p.closeSubpath()
        p.addRoundedRect(in: CGRect(x: 4.1, y: 3.6, width: 6.2, height: 5.2), cornerSize: CGSize(width: 2.4, height: 2.4))
        p.addRoundedRect(in: CGRect(x: 4.1, y: 12.6, width: 6.8, height: 5.6), cornerSize: CGSize(width: 2.6, height: 2.6))
        return p
    }

    private func rPath() -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 1.4))
        p.addLine(to: CGPoint(x: 8.3, y: 1.4))
        p.addCurve(to: CGPoint(x: 14.6, y: 6.7), control1: CGPoint(x: 12.7, y: 1.4), control2: CGPoint(x: 14.6, y: 3.7))
        p.addCurve(to: CGPoint(x: 9.1, y: 11.3), control1: CGPoint(x: 14.6, y: 9.6), control2: CGPoint(x: 12.6, y: 11.2))
        p.addLine(to: CGPoint(x: 15.6, y: 20.6))
        p.addLine(to: CGPoint(x: 12.3, y: 20.6))
        p.addLine(to: CGPoint(x: 6.5, y: 12.2))
        p.addLine(to: CGPoint(x: 2.15, y: 12.2))
        p.addLine(to: CGPoint(x: 2.15, y: 20.6))
        p.addLine(to: CGPoint(x: 0, y: 20.6))
        p.closeSubpath()
        p.addRoundedRect(in: CGRect(x: 4.1, y: 3.6, width: 6.4, height: 5.4), cornerSize: CGSize(width: 2.4, height: 2.4))
        return p
    }
}

struct LuvGlyph: View {
    var kind: LuvPick
    var heavy = false
    var body: some View {
        Canvas { ctx, size in
            let w = heavy ? 1.9 : 1.35
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            switch kind {
            case .a:
                let r = min(size.width, size.height) * 0.33
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.primary), style: StrokeStyle(lineWidth: w))
            case .b:
                var top = Path(); top.move(to: CGPoint(x: 5, y: 8)); top.addLine(to: CGPoint(x: 17, y: 8))
                var bot = Path(); bot.move(to: CGPoint(x: 5, y: 14)); bot.addLine(to: CGPoint(x: 17, y: 14))
                let s = size.width / 22
                var t = CGAffineTransform(scaleX: s, y: s)
                ctx.stroke(top.applying(t), with: .color(.primary), style: StrokeStyle(lineWidth: w, lineCap: .round))
                ctx.stroke(bot.applying(t), with: .color(.primary), style: StrokeStyle(lineWidth: w, lineCap: .round))
            case .c:
                var p = Path()
                p.move(to: CGPoint(x: 11, y: 3.2))
                p.addLine(to: CGPoint(x: 18.4, y: 11))
                p.addLine(to: CGPoint(x: 11, y: 18.8))
                p.addLine(to: CGPoint(x: 3.6, y: 11))
                p.closeSubpath()
                let s = size.width / 22
                ctx.stroke(p.applying(CGAffineTransform(scaleX: s, y: s)), with: .color(.primary), style: StrokeStyle(lineWidth: w, lineJoin: .round))
            }
        }
        .frame(width: heavy ? 22 : 20, height: heavy ? 22 : 20)
        .accessibilityHidden(true)
    }
}

struct SettingsMark: View {
    var body: some View {
        VStack(spacing: 5) {
            cap(offset: 0.28)
            cap(offset: 0.68)
            cap(offset: 0.46)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    private func cap(offset: CGFloat) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary).frame(height: 1.5)
                Circle().fill(.primary).frame(width: 6, height: 6)
                    .offset(x: g.size.width * offset - 3)
            }
        }
        .frame(height: 6)
    }
}

struct SingleU: View {
    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 1.2, y: 1.4))
            p.addLine(to: CGPoint(x: 1.2, y: 7.6))
            p.addCurve(to: CGPoint(x: 5, y: 11.4), control1: CGPoint(x: 1.2, y: 10.2), control2: CGPoint(x: 2.9, y: 11.4))
            p.addCurve(to: CGPoint(x: 8.8, y: 7.6), control1: CGPoint(x: 7.1, y: 11.4), control2: CGPoint(x: 8.8, y: 10.2))
            p.addLine(to: CGPoint(x: 8.8, y: 1.4))
        }
        .stroke(.primary, style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
        .frame(width: 10, height: 14)
        .accessibilityHidden(true)
    }
}

struct HerFenceField: View {
    var body: some View {
        Canvas { ctx, size in
            let xs: [CGFloat] = [0.1625, 0.3875, 0.6125, 0.8375]
            for x in xs {
                var p = Path()
                p.move(to: CGPoint(x: x * size.width, y: size.height * 0.05))
                p.addLine(to: CGPoint(x: x * size.width, y: size.height * 0.95))
                ctx.stroke(p, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 3.2, lineCap: .square))
            }
            for y: CGFloat in [0.35, 0.65] {
                var p = Path()
                p.move(to: CGPoint(x: size.width * 0.06, y: y * size.height))
                p.addLine(to: CGPoint(x: size.width * 0.94, y: y * size.height))
                ctx.stroke(p, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 3.2, lineCap: .square))
            }
        }
        .aspectRatio(320 / 220, contentMode: .fit)
        .padding(.vertical, 8)
        .accessibilityHidden(true)
    }
}
