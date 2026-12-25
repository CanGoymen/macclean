import QuartzCore

/// Çentiğin aşağı inip büyüyen hali. Üstü hep çentik genişliğinde kalır, böylece menü çubuğundaki
/// komşu ikonları örtmez; gövde menü çubuğunun altında genişler. Ölçüler: y aşağı doğru.
struct Drop: Equatable {
    var half: CGFloat   // gövdenin yarı genişliği
    var bottom: CGFloat // ekranın üstünden alt kenara

    /// Her zaman aynı sayıda eğri üretir; kareler arası geçiş bu sayede akıcıdır.
    func path(notch: CGSize, in size: CGSize) -> CGPath {
        let cx = size.width / 2, n = notch.width / 2
        let grow = max(0, bottom - notch.height)
        let top = notch.height + min(6, grow * 0.3), neck = notch.height - min(6, grow * 0.3)
        let body = max(0, bottom - top)
        let e = max(0, half - n)
        let r = min(26, half, max(9, body * 0.7)), rt = min(20, half, body * 0.3)
        let flare = min(12, e * 0.4)
        let shoulder = n + flare + max(0, e - flare - rt)
        let k: CGFloat = 0.5523

        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: cx + x, y: size.height - y) }
        let path = CGMutablePath()
        path.move(to: p(-n, 0))
        path.addLine(to: p(n, 0))
        path.addLine(to: p(n, neck))
        path.addQuadCurve(to: p(n + flare, top), control: p(n, top))
        path.addLine(to: p(shoulder, top))
        path.addQuadCurve(to: p(half, top + rt), control: p(half, top))
        path.addLine(to: p(half, bottom - r))
        path.addCurve(to: p(half - r, bottom), control1: p(half, bottom - r * (1 - k)), control2: p(half - r * (1 - k), bottom))
        path.addLine(to: p(-half + r, bottom))
        path.addCurve(to: p(-half, bottom - r), control1: p(-half + r * (1 - k), bottom), control2: p(-half, bottom - r * (1 - k)))
        path.addLine(to: p(-half, top + rt))
        path.addQuadCurve(to: p(-shoulder, top), control: p(-half, top))
        path.addLine(to: p(-n - flare, top))
        path.addQuadCurve(to: p(-n, neck), control: p(-n, top))
        path.closeSubpath()
        return path
    }

    /// Hafif taşıp yerine oturan yay. Taşma en çok ~12 nokta: pencere payının içinde kalır.
    private static func spring(_ t: CGFloat, distance: CGFloat) -> CGFloat {
        guard t > 0 else { return 0 }
        guard t < 1 else { return 1 }
        let damping = max(7, log(max(1, abs(distance) / 12)) / 0.37)
        return 1 - exp(-damping * t) * cos(8.5 * t)
    }

    static func frames(from a: Drop, to b: Drop, opening: Bool, fromNotch: Bool, count: Int = 48) -> [Drop] {
        (0...count).map { i in
            let t = CGFloat(i) / CGFloat(count)
            let bottom, half: CGFloat
            if opening {
                // Çentik önce olduğu genişlikte aşağı iner, inerken yana yayılır.
                bottom = spring(t, distance: b.bottom - a.bottom)
                half = spring(fromNotch ? (t - 0.16) / 0.84 : t, distance: b.half - a.half)
            } else {
                bottom = t * t * (3 - 2 * t)
                half = 1 - (1 - t) * (1 - t)
            }
            return Drop(half: a.half + (b.half - a.half) * half, bottom: a.bottom + (b.bottom - a.bottom) * bottom)
        }
    }
}
