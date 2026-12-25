import SwiftUI

enum Style: String, CaseIterable {
    case kinetic = "Kinetic (like the reel)", bubbles = "Chat bubbles", slam = "Slam", focus = "Focus", wall = "Wall"
}

func ease(_ x: Double) -> Double { let c = min(1, max(0, x)); return 1 - pow(1 - c, 3) }
func pop(_ x: Double) -> Double { let c = min(1, max(0, x)) - 1; return 1 + 2.7 * c * c * c + 1.7 * c * c }
func textWidth(_ s: String, _ size: CGFloat) -> CGFloat {
    (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .heavy)]).width
}

/// Everything on screen for one instant.
struct Frame: View {
    var lines: [Line]; var title: String; var artist: String; var palette: Palette
    var pos: Double; var clock: Double; var bass: Double; var loud: Double
    var style: Style; var glow: Bool; var locked: Bool; var reveal: Double; var size: CGSize
    var date = Date()

    var W: CGFloat { size.width }
    var H: CGFloat { size.height }
    var index: Int? { lines.lastIndex { $0.start - 0.2 <= pos } }   // switch slightly early so the first word can land on time

    var body: some View {
        ZStack {
            // Opaque black, except near the password field while someone is trying to unlock.
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.62),
                                   .init(color: .black.opacity(1 - reveal), location: 0.76), .init(color: .black.opacity(1 - reveal), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            lyric.frame(width: W, height: H).offset(y: -H * 0.02)
            if locked { clockView }
            if glow { GlowView(palette: palette, t: clock, bass: bass, loud: loud) }
        }.frame(width: W, height: H).clipped()
    }

    /// Each lyric style gets a clock drawn in a matching typeface.
    var clockFont: (time: Font, day: Font, caps: Bool) {
        let t = H * 0.115, d = H * 0.024
        switch style {
        case .kinetic: return (.system(size: t, weight: .heavy).width(.expanded), .system(size: d, weight: .bold).width(.expanded), false)
        case .bubbles: return (.system(size: t, weight: .semibold, design: .rounded), .system(size: d, weight: .semibold, design: .rounded), false)
        case .slam: return (.system(size: t * 1.25, weight: .black).width(.compressed), .system(size: d * 1.2, weight: .black).width(.compressed), true)
        case .focus: return (.system(size: t, weight: .thin), .system(size: d, weight: .regular), false)
        case .wall: return (.system(size: t, weight: .medium, design: .serif), .system(size: d, weight: .medium, design: .serif).italic(), false)
        }
    }
    var clockView: some View {
        let f = clockFont, day = date.formatted(.dateTime.weekday(.wide).month(.wide).day())
        return VStack(spacing: 0) {
            Text(f.caps ? day.uppercased() : day).font(f.day).foregroundStyle(palette.a.mix(with: .white, by: 0.55))
            Text(date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute()).font(f.time).monospacedDigit()
                .foregroundStyle(LinearGradient(colors: [.white, palette.a.mix(with: .white, by: 0.5)], startPoint: .top, endPoint: .bottom))
            Spacer()
            Text("\(title) – \(artist)").font(.system(size: H * 0.016, weight: .medium)).lineLimit(1).opacity(0.6 * (1 - reveal))
            Text("Touch ID or type your password").font(.system(size: H * 0.014)).opacity(0.4 * (1 - reveal)).padding(.top, 4)
        }.foregroundStyle(.white.opacity(0.75)).padding(.top, H * 0.07).padding(.bottom, H * 0.05)
    }

    @ViewBuilder var lyric: some View {
        if lines.isEmpty {
            VStack(spacing: 10) {
                Text(title).font(.system(size: H * 0.06, weight: .heavy)).foregroundStyle(palette.a)
                Text(artist).font(.system(size: H * 0.03, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            }.multilineTextAlignment(.center).lineLimit(2).frame(width: W * 0.8).scaleEffect(1 + bass * 0.02)
        } else if let i = index {
            switch style {
            case .kinetic: kinetic(lines[i])
            case .bubbles: bubbles(i)
            case .slam: slam(lines[i])
            case .focus: focus(lines[i])
            case .wall: wall(i)
            }
        } else {
            Image(systemName: "music.note").font(.system(size: H * 0.06)).foregroundStyle(palette.a).opacity(0.5 + bass * 0.5)
        }
    }

    func groups(_ words: [Word], max n: Int, chars: Int) -> [[Word]] {
        var out: [[Word]] = [[]]
        for w in words {
            let c = out.last!.reduce(0) { $0 + $1.text.count + 1 }
            if !out.last!.isEmpty && (out.last!.count >= n || c + w.text.count > chars) { out.append([]) }
            out[out.count - 1].append(w)
        }
        return out
    }
    func current(_ g: [[Word]]) -> [Word] { g.last { ($0.first?.start ?? 0) - 0.2 <= pos } ?? g.first ?? [] }
    func rowWidth(_ r: [Word], _ s: CGFloat, icons: Bool) -> CGFloat {
        r.reduce(0) { $0 + textWidth($1.text, s) + s * 0.24 + (icons && $1.icon != nil ? s * 1.15 : 0) }
    }

    // Words swing in from the side in 3D, with an icon beside the ones that have one.
    func kinetic(_ l: Line) -> some View {
        let g = groups(l.words, max: 4, chars: 20), row = current(g)
        let base = H * 0.13, s = base * min(1, W * 0.8 / max(rowWidth(row, base, icons: true), 1))
        let out = ease((pos - (l.end - 0.18)) / 0.18)
        return HStack(spacing: s * 0.24) {
            ForEach(row.indices, id: \.self) { i in
                let w = row[i], p = ease((pos - w.start + 0.2) / 0.3), hot = pos < w.end ? 1.0 : 0.0
                HStack(spacing: s * 0.12) {
                    if let ic = w.icon { Image(systemName: ic).font(.system(size: s * 0.72, weight: .heavy)).scaleEffect(max(0.01, pop((pos - w.start + 0.2) / 0.35))) }
                    Text(w.text).font(.system(size: s, weight: .heavy))
                }
                .fixedSize()
                .foregroundStyle(LinearGradient(colors: [palette.a, palette.b], startPoint: .topLeading, endPoint: .bottomTrailing))
                .brightness(hot * 0.15)
                .rotation3DEffect(.degrees((1 - p) * 85), axis: (x: 0.3, y: 1, z: 0.25), perspective: 0.7)
                .offset(x: (1 - p) * s * 1.2, y: (1 - p) * s * 0.25)
                .blur(radius: (1 - p) * 10).opacity(p)
            }
        }
        .rotation3DEffect(.degrees(sin(clock * 0.6) * 7), axis: (x: 0.2, y: 1, z: 0), perspective: 0.5)
        .scaleEffect(1 + bass * 0.035).opacity(1 - out).blur(radius: out * 8)
    }

    func bubbles(_ i: Int) -> some View {
        let s = H * 0.036
        return VStack(spacing: s * 0.45) {
            ForEach(Array(max(0, i - 4)...i), id: \.self) { k in
                let mine = k % 2 == 1, p = k == i ? pop((pos - lines[k].start) / 0.35) : 1
                HStack {
                    if mine { Spacer(minLength: 60) }
                    words(lines[k].words, dim: 0.45)
                        .font(.system(size: s, weight: .semibold)).padding(.horizontal, s * 0.75).padding(.vertical, s * 0.42)
                        .background(RoundedRectangle(cornerRadius: s * 0.85).fill(mine ? AnyShapeStyle(palette.a.opacity(0.55)) : AnyShapeStyle(Color(white: 0.17))))
                        .scaleEffect(max(0.01, p), anchor: mine ? .bottomTrailing : .bottomLeading)
                    if !mine { Spacer(minLength: 60) }
                }.opacity(1 - Double(i - k) * 0.2)
            }
        }.frame(width: min(W * 0.5, 760), height: H * 0.46, alignment: .bottom)
    }

    // Up to three huge stacked words.
    func slam(_ l: Line) -> some View {
        let g = current(groups(l.words, max: 3, chars: 60)), s = H * 0.13
        return VStack(spacing: -s * 0.12) {
            ForEach(g.indices, id: \.self) { i in
                let w = g[i], p = ease((pos - w.start + 0.12) / 0.18)
                Text(w.text.uppercased()).font(.system(size: min(s, s * W * 0.8 / max(textWidth(w.text.uppercased(), s), 1)), weight: .black)).fixedSize()
                    .foregroundStyle(pos < w.end ? AnyShapeStyle(palette.a) : AnyShapeStyle(Color.white))
                    .scaleEffect(1 + (1 - p) * 1.4).opacity(p).blur(radius: (1 - p) * 14)
            }
        }.scaleEffect(1 + bass * 0.04).offset(y: H * 0.05)
    }

    func focus(_ l: Line) -> some View {
        let s = H * 0.075, rows = groups(l.words, max: 6, chars: 26)
        return VStack(spacing: s * 0.2) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: s * 0.26) {
                    ForEach(rows[r].indices, id: \.self) { i in
                        let p = ease((pos - rows[r][i].start + 0.2) / 0.35)
                        Text(rows[r][i].text).font(.system(size: s, weight: .semibold)).fixedSize()
                            .foregroundStyle(.white.opacity(0.18 + 0.82 * p)).blur(radius: (1 - p) * 9)
                            .shadow(color: palette.a.opacity(p * 0.8), radius: 14)
                    }
                }
            }
        }.scaleEffect(min(1, H * 0.46 / (CGFloat(rows.count) * s * 1.45)))
    }

    func wall(_ i: Int) -> some View {
        let s = H * 0.05, step = s * 1.45
        let shift = ease((pos - lines[i].start) / 0.45)
        return ZStack {
            ForEach(Array(max(0, i - 4)...min(lines.count - 1, i + 4)), id: \.self) { k in
                let d = Double(k - i) + 1 - shift
                words(lines[k].words, dim: 0.35).font(.system(size: s, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.4)
                    .frame(width: W * 0.8).offset(y: d * step).opacity(max(0, 1 - abs(d) * 0.27)).blur(radius: abs(d) * 1.2)
            }
        }.rotation3DEffect(.degrees(14), axis: (x: 1, y: 0, z: 0), perspective: 0.6).frame(height: H * 0.5)
    }

    func words(_ ws: [Word], dim: Double) -> Text {
        ws.enumerated().reduce(Text("")) { acc, e in
            let p = ease((pos - e.element.start + 0.08) / 0.16)
            return acc + Text((e.offset > 0 ? " " : "") + e.element.text).foregroundColor(.white.opacity(dim + (1 - dim) * p))
        }
    }
}

/// Light around the rim: bright patches travel along the edges and swell with the bass.
/// Built from straight gradients, which the GPU draws; a round (angular) gradient would be drawn by the CPU.
struct GlowView: View {
    var palette: Palette; var t: Double; var bass: Double; var loud: Double

    /// Colour at a point on the rim, where 0...1 goes once around clockwise from the top left.
    /// Soft patches drift around the screen with nearly dark gaps between them.
    func colour(_ x: Double) -> Color {
        let a = x * 2 * .pi                                                          // whole waves only, so there is no seam
        let flow = pow(0.5 + 0.5 * sin(a * 2 - t * 0.8 + 0.7 * sin(a + t * 0.25)), 2)
        let level = min(1, 0.05 + flow * (0.65 + loud * 0.2 + bass * 0.15))
        return palette.a.mix(with: palette.b, by: 0.5 + 0.5 * sin(a - t * 0.35)).opacity(level)
    }
    func edge(_ from: Double, _ to: Double, _ s: UnitPoint, _ e: UnitPoint) -> LinearGradient {
        LinearGradient(stops: (0...14).map { .init(color: colour(from + (to - from) * Double($0) / 14), location: Double($0) / 14) }, startPoint: s, endPoint: e)
    }
    var body: some View {
        GeometryReader { g in
            let top = 0.5 * g.size.width / (g.size.width + g.size.height)
            let edges = [edge(0, top, .leading, .trailing), edge(top, 0.5, .top, .bottom),
                         edge(0.5, 0.5 + top, .trailing, .leading), edge(0.5 + top, 1, .bottom, .top)]
            ZStack {
                ring(edges, 20 + bass * 10).blur(radius: 22)
                ring(edges, 8 + bass * 3).blur(radius: 7)
                ring(edges, 2)
            }
        }
    }
    func ring(_ e: [LinearGradient], _ w: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(e[0]).frame(height: w).frame(maxHeight: .infinity, alignment: .top)
            Rectangle().fill(e[1]).frame(width: w).frame(maxWidth: .infinity, alignment: .trailing)
            Rectangle().fill(e[2]).frame(height: w).frame(maxHeight: .infinity, alignment: .bottom)
            Rectangle().fill(e[3]).frame(width: w).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
