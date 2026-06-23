import SwiftUI

/// The mockup's icon set, ported from its SVG sprite (16×16 viewBox) so the app uses
/// the exact mock shapes — not SF Symbols. Drawn with Canvas; tinted via `color`,
/// with knock-out details (check/x/!) in `knockout` to read as holes on the dark HUD.
enum JKIconKind {
    case run, ok, fail, warn, err, queue, bell, bellSolid, plus, pin, link, search, chevron, close, folder, person, personFill, slash, check, gear
}

struct JKIcon: View {
    let kind: JKIconKind
    var size: CGFloat = 16
    var color: Color = .primary
    var knockout: Color = Color(hex: 0x16171C)
    var spinning = false

    var body: some View {
        // Rotation lives ONLY inside the `spinning` branch (driven by TimelineView), so a
        // non-spinning icon is a plain static canvas — no lingering repeatForever to leak.
        if spinning {
            TimelineView(.animation) { timeline in
                canvas.rotationEffect(.degrees(JKIcon.spinAngle(timeline.date)))
            }
        } else {
            canvas
        }
    }

    private var canvas: some View {
        Canvas { context, canvasSize in
            context.scaleBy(x: canvasSize.width / 16, y: canvasSize.height / 16)
            draw(into: &context)
        }
        .frame(width: size, height: size)
    }

    /// One full rotation every 1.1s, derived from the wall clock.
    private static func spinAngle(_ date: Date) -> Double {
        let period = 1.1
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
        return (t / period) * 360
    }

    private func stroke(_ path: Path, in ctx: inout GraphicsContext, _ width: CGFloat = 1.5,
                        _ c: Color? = nil, dash: [CGFloat] = []) {
        ctx.stroke(path, with: .color(c ?? color),
                   style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
    }

    private func draw(into ctx: inout GraphicsContext) {
        let center = CGPoint(x: 8, y: 8)
        switch kind {
        case .run:
            var arc = Path()
            arc.addArc(center: center, radius: 5.4, startAngle: .degrees(-55), endAngle: .degrees(235), clockwise: false)
            stroke(arc, in: &ctx, 1.7)
            let a = -55.0 * .pi / 180
            let p = CGPoint(x: center.x + 5.4 * cos(a), y: center.y + 5.4 * sin(a))
            var head = Path()
            head.move(to: CGPoint(x: p.x - 2.6, y: p.y - 0.2))
            head.addLine(to: p)
            head.addLine(to: CGPoint(x: p.x + 0.2, y: p.y - 2.6))
            stroke(head, in: &ctx, 1.7)

        case .ok:
            ctx.fill(Path(ellipseIn: CGRect(x: 0.8, y: 0.8, width: 14.4, height: 14.4)), with: .color(color))
            var check = Path()
            check.move(to: CGPoint(x: 4.7, y: 8.2))
            check.addLine(to: CGPoint(x: 6.8, y: 10.3))
            check.addLine(to: CGPoint(x: 11.2, y: 5.7))
            stroke(check, in: &ctx, 1.7, knockout)

        case .fail:
            var oct = Path()
            let pts = [(5.2, 1.0), (10.8, 1.0), (15.0, 5.2), (15.0, 10.8), (10.8, 15.0), (5.2, 15.0), (1.0, 10.8), (1.0, 5.2)]
            oct.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
            for p in pts.dropFirst() { oct.addLine(to: CGPoint(x: p.0, y: p.1)) }
            oct.closeSubpath()
            ctx.fill(oct, with: .color(color))
            var x = Path()
            x.move(to: CGPoint(x: 6, y: 6)); x.addLine(to: CGPoint(x: 10, y: 10))
            x.move(to: CGPoint(x: 10, y: 6)); x.addLine(to: CGPoint(x: 6, y: 10))
            stroke(x, in: &ctx, 1.6, knockout)

        case .warn:
            var tri = Path()
            tri.move(to: CGPoint(x: 8, y: 1.4))
            tri.addLine(to: CGPoint(x: 14.6, y: 13.6))
            tri.addLine(to: CGPoint(x: 1.4, y: 13.6))
            tri.closeSubpath()
            ctx.fill(tri, with: .color(color))
            var stem = Path()
            stem.move(to: CGPoint(x: 8, y: 5.6)); stem.addLine(to: CGPoint(x: 8, y: 9.6))
            stroke(stem, in: &ctx, 1.6, knockout)
            ctx.fill(Path(ellipseIn: CGRect(x: 7.1, y: 10.7, width: 1.8, height: 1.8)), with: .color(knockout))

        case .err:
            stroke(Path(ellipseIn: CGRect(x: 1, y: 1, width: 14, height: 14)), in: &ctx, 1.4, dash: [2.6, 2.2])
            var bolt = Path()
            bolt.move(to: CGPoint(x: 8.8, y: 4.2))
            bolt.addLine(to: CGPoint(x: 5, y: 8.6))
            bolt.addLine(to: CGPoint(x: 7.4, y: 8.6))
            bolt.addLine(to: CGPoint(x: 7, y: 11.8))
            bolt.addLine(to: CGPoint(x: 11, y: 7))
            bolt.addLine(to: CGPoint(x: 8.4, y: 7))
            bolt.closeSubpath()
            ctx.fill(bolt, with: .color(color))

        case .queue:
            stroke(Path(ellipseIn: CGRect(x: 1.4, y: 1.4, width: 13.2, height: 13.2)), in: &ctx, 1.4)
            var hands = Path()
            hands.move(to: CGPoint(x: 8, y: 4.4))
            hands.addLine(to: CGPoint(x: 8, y: 8))
            hands.addLine(to: CGPoint(x: 10.6, y: 9.6))
            stroke(hands, in: &ctx, 1.4)

        case .bell:
            var body = Path()
            body.move(to: CGPoint(x: 4.4, y: 11.4))
            body.addQuadCurve(to: CGPoint(x: 3.4, y: 12.6), control: CGPoint(x: 3.4, y: 12.0))
            body.addLine(to: CGPoint(x: 12.6, y: 12.6))
            body.addQuadCurve(to: CGPoint(x: 11.6, y: 11.4), control: CGPoint(x: 12.6, y: 12.0))
            body.addLine(to: CGPoint(x: 11.6, y: 6.4))
            body.addArc(center: CGPoint(x: 8, y: 6.4), radius: 3.6, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
            body.closeSubpath()
            stroke(body, in: &ctx, 1.3)
            var clapper = Path()
            clapper.addArc(center: CGPoint(x: 8, y: 12.6), radius: 1.4, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            stroke(clapper, in: &ctx, 1.3)

        case .bellSolid:
            // A filled bell silhouette — the app's stable menu-bar identity (rendered as a
            // template image there, so the menu bar tints it for light/dark).
            ctx.fill(Path(ellipseIn: CGRect(x: 7.0, y: 1.0, width: 2.0, height: 2.0)), with: .color(color))
            var bell = Path()
            bell.move(to: CGPoint(x: 8, y: 2.6))
            bell.addQuadCurve(to: CGPoint(x: 11.2, y: 6.8), control: CGPoint(x: 11.1, y: 3.0))
            bell.addQuadCurve(to: CGPoint(x: 12.6, y: 11.6), control: CGPoint(x: 11.5, y: 9.4))
            bell.addLine(to: CGPoint(x: 3.4, y: 11.6))
            bell.addQuadCurve(to: CGPoint(x: 4.8, y: 6.8), control: CGPoint(x: 4.5, y: 9.4))
            bell.addQuadCurve(to: CGPoint(x: 8, y: 2.6), control: CGPoint(x: 4.9, y: 3.0))
            bell.closeSubpath()
            ctx.fill(bell, with: .color(color))
            ctx.fill(Path(ellipseIn: CGRect(x: 6.85, y: 12.1, width: 2.3, height: 2.3)), with: .color(color))

        case .plus:
            stroke(Path(ellipseIn: CGRect(x: 1, y: 1, width: 14, height: 14)), in: &ctx, 1.3)
            var p = Path()
            p.move(to: CGPoint(x: 8, y: 5)); p.addLine(to: CGPoint(x: 8, y: 11))
            p.move(to: CGPoint(x: 5, y: 8)); p.addLine(to: CGPoint(x: 11, y: 8))
            stroke(p, in: &ctx, 1.4)

        case .pin:
            var p = Path()
            p.move(to: CGPoint(x: 8, y: 2.5)); p.addLine(to: CGPoint(x: 8, y: 10))
            p.move(to: CGPoint(x: 5, y: 5.5)); p.addLine(to: CGPoint(x: 8, y: 2.5)); p.addLine(to: CGPoint(x: 11, y: 5.5))
            p.move(to: CGPoint(x: 3.5, y: 13)); p.addLine(to: CGPoint(x: 12.5, y: 13))
            stroke(p, in: &ctx, 1.5)

        case .link:
            var box = Path()
            box.move(to: CGPoint(x: 8.5, y: 4)); box.addLine(to: CGPoint(x: 4, y: 4))
            box.addLine(to: CGPoint(x: 4, y: 12.5)); box.addLine(to: CGPoint(x: 12.5, y: 12.5))
            box.addLine(to: CGPoint(x: 12.5, y: 8))
            stroke(box, in: &ctx, 1.4)
            var arrow = Path()
            arrow.move(to: CGPoint(x: 9.5, y: 3.5)); arrow.addLine(to: CGPoint(x: 13, y: 3.5)); arrow.addLine(to: CGPoint(x: 13, y: 7))
            arrow.move(to: CGPoint(x: 13, y: 3.5)); arrow.addLine(to: CGPoint(x: 7.4, y: 9.1))
            stroke(arrow, in: &ctx, 1.4)

        case .search:
            stroke(Path(ellipseIn: CGRect(x: 2.6, y: 2.6, width: 8.8, height: 8.8)), in: &ctx, 1.5)
            var handle = Path()
            handle.move(to: CGPoint(x: 10.6, y: 10.6)); handle.addLine(to: CGPoint(x: 13.4, y: 13.4))
            stroke(handle, in: &ctx, 1.5)

        case .chevron:
            var p = Path()
            p.move(to: CGPoint(x: 6.5, y: 4)); p.addLine(to: CGPoint(x: 10.5, y: 8)); p.addLine(to: CGPoint(x: 6.5, y: 12))
            stroke(p, in: &ctx, 1.6)

        case .close:
            ctx.fill(Path(ellipseIn: CGRect(x: 1, y: 1, width: 14, height: 14)), with: .color(color))
            var x = Path()
            x.move(to: CGPoint(x: 5.6, y: 5.6)); x.addLine(to: CGPoint(x: 10.4, y: 10.4))
            x.move(to: CGPoint(x: 10.4, y: 5.6)); x.addLine(to: CGPoint(x: 5.6, y: 10.4))
            stroke(x, in: &ctx, 1.5, knockout)

        case .folder:
            var f = Path()
            f.move(to: CGPoint(x: 2, y: 5)); f.addLine(to: CGPoint(x: 6, y: 5)); f.addLine(to: CGPoint(x: 7.4, y: 6.6))
            f.addLine(to: CGPoint(x: 14, y: 6.6)); f.addLine(to: CGPoint(x: 14, y: 13)); f.addLine(to: CGPoint(x: 2, y: 13))
            f.closeSubpath()
            stroke(f, in: &ctx, 1.4)

        case .person, .personFill:
            let head = Path(ellipseIn: CGRect(x: 5.4, y: 2.4, width: 5.2, height: 5.2))
            var bodyArc = Path()
            bodyArc.addArc(center: CGPoint(x: 8, y: 14.5), radius: 4.6, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
            stroke(Path(ellipseIn: CGRect(x: 1, y: 1, width: 14, height: 14)), in: &ctx, 1.3)
            if kind == .personFill {
                ctx.fill(head, with: .color(color)); ctx.fill(bodyArc.strokedPath(StrokeStyle(lineWidth: 2.4, lineCap: .round)), with: .color(color))
            } else {
                stroke(head, in: &ctx, 1.3); stroke(bodyArc, in: &ctx, 1.3)
            }

        case .check:
            var p = Path()
            p.move(to: CGPoint(x: 3, y: 8.4)); p.addLine(to: CGPoint(x: 6, y: 11.4)); p.addLine(to: CGPoint(x: 13, y: 4))
            stroke(p, in: &ctx, 1.7)

        case .gear:
            let c = CGPoint(x: 8, y: 8)
            for i in 0..<8 {
                let a = Double(i) * .pi / 4
                var tooth = Path()
                tooth.move(to: CGPoint(x: c.x + 4.6 * cos(a), y: c.y + 4.6 * sin(a)))
                tooth.addLine(to: CGPoint(x: c.x + 6.6 * cos(a), y: c.y + 6.6 * sin(a)))
                stroke(tooth, in: &ctx, 1.5)
            }
            stroke(Path(ellipseIn: CGRect(x: 3.4, y: 3.4, width: 9.2, height: 9.2)), in: &ctx, 1.4)
            stroke(Path(ellipseIn: CGRect(x: 6.2, y: 6.2, width: 3.6, height: 3.6)), in: &ctx, 1.4)

        case .slash:
            var p = Path()
            p.move(to: CGPoint(x: 8, y: 1.6))
            p.addArc(center: CGPoint(x: 8, y: 5.2), radius: 3.6, startAngle: .degrees(-90), endAngle: .degrees(180), clockwise: false)
            stroke(p, in: &ctx, 1.3)
            var line = Path(); line.move(to: CGPoint(x: 3, y: 3)); line.addLine(to: CGPoint(x: 13, y: 13))
            stroke(line, in: &ctx, 1.4)
        }
    }
}
