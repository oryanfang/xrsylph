// xrsylph 图标：一页被掀起右下角，露出底下另一页的一角（「不离开当前画面，另一边也在」）。
//   在项目根目录运行 swift docs/make_icon.swift
//   → docs/xrsylph-icon.png（1024）和 Prefs/Resources/icon*.png（29 / 58 / 87）
import AppKit

let side: CGFloat = 1024
let space = CGColorSpaceCreateDeviceRGB()

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}
func mix(_ a: UInt32, _ b: UInt32, _ t: CGFloat) -> UInt32 {
    var out: UInt32 = 0
    for k in [16, 8, 0] as [UInt32] {
        let x = CGFloat((a >> k) & 255), y = CGFloat((b >> k) & 255)
        out |= UInt32(x + (y - x) * t) << k
    }
    return out
}
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func ease(_ x: CGFloat) -> CGFloat { let t = max(0, min(1, x)); return t * t * (3 - 2 * t) }
/// 两头渐弱：前 a、后 b 的长度内从 0 过渡到 1
func ends(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { min(ease(t / a), ease((1 - t) / b)) }

func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

// 页的外框是一根连续的线，用三次贝塞尔表示：起点之后每三个点一段
func straight(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
    [P(a.x + (b.x - a.x) / 3, a.y + (b.y - a.y) / 3), P(a.x + (b.x - a.x) * 2 / 3, a.y + (b.y - a.y) * 2 / 3), b]
}
func page(end: CGFloat) -> [CGPoint] {
    var p = [P(540, 806)]                                                   // 从折角的下端起笔
    p += [P(546, 706), P(560, 640), P(600, 600)]                            // 翘起的弧
    p += [P(640, 560), P(700, 552), P(738, 544)]
    p += [P(776, 536), P(788, 512), P(788, 470)]
    p += straight(P(788, 470), P(788, 396)) + [P(788, 303), P(721, 236), P(628, 236)]
    p += straight(P(628, 236), P(396, 236)) + [P(303, 236), P(236, 303), P(236, 396)]
    p += straight(P(236, 396), P(236, 628)) + [P(236, 721), P(303, 788), P(396, 788)]
    p += straight(P(396, 788), P(end, 788))                                 // 收笔，和起笔之间留一个口
    return p
}
/// 露出的那个角：e 是右边和底边的位置，leg 是直角边长，big 是外侧大圆角，r 是两个尖角的圆角
func corner(_ e: CGFloat, _ leg: CGFloat, _ big: CGFloat, _ r: CGFloat) -> CGPath {
    let m = CGMutablePath()
    m.move(to: P(e, e - big))
    m.addArc(tangent1End: P(e, e), tangent2End: P(e - big, e), radius: big)
    m.addArc(tangent1End: P(e - leg, e), tangent2End: P(e - leg / 2, e - leg / 2), radius: r)
    m.addArc(tangent1End: P(e, e - leg), tangent2End: P(e, e - big), radius: r)
    m.closeSubpath()
    return m
}
func samples(_ p: [CGPoint]) -> [CGPoint] {
    var out = [p[0]]
    for i in stride(from: 0, to: p.count - 3, by: 3) {
        for j in 1...160 {
            let t = CGFloat(j) / 160, u = 1 - t
            let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
            out.append(P(a * p[i].x + b * p[i + 1].x + c * p[i + 2].x + d * p[i + 3].x,
                         a * p[i].y + b * p[i + 1].y + c * p[i + 2].y + d * p[i + 3].y))
        }
    }
    return out
}

/// small 用来缩成设置页小图：线加粗、淡出的部分提亮，不然缩小后看不见
func icon(small: Bool) -> CGImage {
    let c = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: side); c.scaleBy(x: 1, y: -1)
    c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerWidth: 230, cornerHeight: 230, transform: nil))
    c.clip()
    c.drawLinearGradient(gradient([rgb(0x1D2935), rgb(0x0A1119), rgb(0x04060A)], [0, 0.6, 1]), start: .zero, end: P(side, side), options: [])
    c.drawRadialGradient(gradient([rgb(0x2EE6C8, 0.14), rgb(0x2EE6C8, 0)], [0, 1]),
                         startCenter: P(690, 690), startRadius: 0, endCenter: P(690, 690), endRadius: 420, options: [])
    c.setLineCap(.round); c.setLineJoin(.round)

    // 页的线：粗细和明暗都沿长度变化；整体往左上让一点，给露出的角留空隙
    let q = samples(page(end: small ? 404 : 432)), width: CGFloat = small ? 38 : 26, shift: CGFloat = small ? -34 : -26
    let thin: CGFloat = small ? 0.42 : 0.20, dim: CGFloat = small ? 0.5 : 0.30
    var length: [CGFloat] = [0]
    for i in 1..<q.count { length.append(length[i - 1] + hypot(q[i].x - q[i - 1].x, q[i].y - q[i - 1].y)) }
    c.saveGState(); c.translateBy(x: shift, y: shift)
    for i in 1..<q.count {
        let t = length[i] / length.last!
        c.addLines(between: [q[i - 1], q[i]])
        c.setLineWidth(max(3, width * (thin + (1 - thin) * ends(t, 0.11, 0.36))))
        c.setStrokeColor(rgb(mix(0x17222C, 0xE4E8EC, dim + (1 - dim) * ends(t, 0.04, 0.38))))
        c.strokePath()
    }
    c.restoreGState()

    // 露出的角：只描边，青绿到蓝，带一点光
    let edge = (small ? corner(822, 292, 120, 20) : corner(814, 272, 124, 22))
        .copy(strokingWithWidth: small ? 32 : 22, lineCap: .round, lineJoin: .round, miterLimit: 1)
    c.saveGState(); c.setShadow(offset: .zero, blur: 30, color: rgb(0x30E6CC, small ? 0.4 : 0.55))
    c.addPath(edge); c.setFillColor(rgb(0x3CEFC2)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(edge); c.clip()
    c.drawLinearGradient(gradient([rgb(0x3CEFC2), rgb(0x12C6F6)], [0, 1]), start: P(640, 640), end: P(790, 790),
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
    return c.makeImage()!
}

func save(_ image: CGImage, _ path: String) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, image, nil)
    guard CGImageDestinationFinalize(d) else { fatalError("写不了 \(path)") }
    print("写好 \(path)")
}

save(icon(small: false), "docs/xrsylph-icon.png")
let bold = icon(small: true)
for (name, px) in [("icon", 29), ("icon@2x", 58), ("icon@3x", 87)] {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.draw(bold, in: CGRect(x: 0, y: 0, width: px, height: px))
    save(c.makeImage()!, "Prefs/Resources/\(name).png")
}
