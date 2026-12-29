import AppKit
import simd

/// What the character plays with when it is left alone.
enum Plaything: String, CaseIterable, Identifiable {
    case none, any, yarn, mouse, feather, fish, ball, bone      // the last two are the husky's
    var id: String { rawValue }
    var label: String { L("toy.\(rawValue)") }
    static let real: [Plaything] = [.yarn, .mouse, .feather, .fish]
    static let dogs: [Plaything] = [.ball, .bone]
    /// Each kind has its own toys: the ball and the bone are the husky's, all others are for the rest. A toy it does not have becomes a surprise.
    func fits(husky: Bool) -> Bool { self == .none || self == .any || husky == Self.dogs.contains(self) }
    func fitting(husky: Bool) -> Plaything { fits(husky: husky) ? self : .any }
    func pick(husky: Bool = false) -> Plaything { self == .any ? (husky ? Self.dogs : Self.real).randomElement()! : self == .none ? .yarn : self }
    private static let ballGrab: Float = 2.05       // when the jaws close on the ball

    /// Where the toy is after `t` seconds of play, in cat space (x forward, y left, z up). The cat's pose follows the same clock.
    struct Spot { var p = V3(42, 0, 8), turn: Float = 0, back = false, hold: Float = 0, slide: Float = 0 }      // hold: 1 = carried in the mouth, wherever that is
    func spot(_ t: Float) -> Spot {
        var s = Spot()
        switch self {
        case .mouse:
            let u = fmod(t, 5.6), g = 2 * Float.pi * smooth(u / 2.8)
            s.p = V3(48 + 7 * sin(2 * g), 22 * sin(g), 5); s.back = u < 2.8 && cos(g) < 0
            if u > 3.1, u < 4.6 { s.p.y = sin(t * 42) * 0.7; s.turn = sin(t * 31) * 0.05 }
        case .feather:
            s.p = V3(37 + 3 * sin(t * 2.3), 15 * sin(t * 1.9), 47 + 9 * sin(t * 3.1)); s.turn = 0.45 * sin(t * 1.9 + 1.2) + 0.12 * sin(t * 9)
        case .fish:
            let u = fmod(t, 6.4), floor = V3(42, 0, 6), held = V3(-1, 0, 53)
            if u < 2.1 { let q = frac(u / 0.7), hop = 4 * q * (1 - q); s.p = floor + V3(0, 0, 13 * hop); s.turn = sin(q * 2 * .pi) * 0.5 }
            else if u < 5.4 { let k = smooth((u - 2.1) / 0.4); s.p = floor + (held - floor) * k + V3(0, sin(t * 15) * 0.8 * k, sin(t * 15) * 1.2 * k + 10 * sin(k * .pi)); s.turn = k * (0.25 + sin(t * 15) * 0.09) }
            else { let k = smooth((u - 5.4) / 0.5); s.p = held + (floor - held) * k + V3(0, 0, 10 * sin(k * .pi)); s.turn = (1 - k) * 0.25 }
        case .ball:                 // falls out of the mouth, bounces until it lies still, and is picked up from the floor
            let u = fmod(t, 6), floor = V3(56, 0, 7), mouth = V3(50, 0, 48); s.turn = -min(u, 1.2) * 2.4
            if u < 0.35 { let q = u / 0.35; s.p = V3(50 + 6 * q, 0, 48 - 41 * q * q); s.hold = 1 - smooth(u / 0.12) }
            else if u < Self.ballGrab {
                let q = clamp01((u - 0.35) / 0.55), r = clamp01((u - 0.9) / 0.3), first = 36 * q * (1 - q), second = 10 * r * (1 - r)
                s.p = floor + V3(0, 0, first + second)
            } else { let k = smooth((u - Self.ballGrab - 0.15) / 0.4); s.p = simd_mix(floor, mouth, V3(repeating: k)); s.hold = smooth((u - Self.ballGrab) / 0.15) }
        case .bone:                 // always between the teeth: chewed over the paws at one end, then held up proudly
            let u = fmod(t, 6.4), k: Float = u < 4 ? 0 : u < 5.8 ? smooth((u - 4) / 0.4) : 1 - smooth((u - 5.8) / 0.5)
            s.p = simd_mix(V3(32, 0, 11), V3(38, 0, 32), V3(repeating: k)); s.hold = 1; s.slide = (1 - k) * 6 * max(-1, min(1, sin(t * 1.6) * 4))
        default:
            let (a, q, high) = Self.bat(t); let e = 1 - (1 - q) * (1 - q)
            s.p = V3(42, a * 12 * (1 - 2 * e), 8.5 + (high ? 34 : 4) * 4 * q * (1 - q)); s.turn = -s.p.y / 8.5
        }
        return s
    }
    /// One tap of the ball: from which side, how far along, and whether it flies up this time.
    static func bat(_ t: Float) -> (side: Float, along: Float, high: Bool) { let c = t / 0.75, n = Int(c); return (n % 2 == 0 ? 1 : -1, frac(c), n % 5 == 4) }

    /// The pose that goes with the toy.
    func pose(_ p: inout Pose, _ t: Float) {
        let y = spot(t).p.y, z = spot(t).p.z
        p.tailBase = V3(-13, 0, -4); p.tailUp = 0.35; p.tailCurl = 0.1; p.tailSide = sin(t * 5) * 0.6; p.tailSideCurl = sin(t * 5 - 0.9) * 0.12
        switch self {
        case .mouse:
            let u = fmod(t, 5.6)
            p.tailBase = V3(-11, 0, 5); p.tailUp = 1
            if u < 2.8 {                                        // low in front, back end wiggling
                let w: Float = u > 1.7 ? 1 : 0.3
                p.hip = V3(-15, sin(t * 17) * 2.6 * w, 33); p.chest = V3(9, 0, 20); p.head = V3(20, y * 0.22, 35); p.headPitch = -0.12; p.headYaw = y * 0.034
                p.fl = V3(25, 6, 5); p.fr = V3(25, -6, 5); p.tailSide = sin(t * 9) * 0.5
            } else if u < 3.1 {                                 // jump
                p.lift = 15 * sin((u - 2.8) / 0.3 * .pi); p.squash = 0.07
                p.hip = V3(-10, 0, 35); p.chest = V3(15, 0, 33); p.head = V3(28, 0, 49); p.headPitch = -0.25; p.fl = V3(36, 6, 20); p.fr = V3(36, -6, 20)
            } else if u < 4.6 {                                 // got it
                let b = sin(t * 12) * 1.3
                p.hip = V3(-13, 0, 36); p.chest = V3(15, 0, 21); p.head = V3(25, 0, 38 + b); p.headPitch = -0.3 + b * 0.04; p.headRoll = sin(t * 6) * 0.12
                p.fl = V3(42, 6, 7); p.fr = V3(42, -6, 7); p.squash = u < 3.25 ? -0.1 : 0; p.tailSide = sin(t * 11) * 0.5
            } else {                                            // let it go
                p.hip = V3(-14, 0, 28); p.chest = V3(6, 0, 29); p.head = V3(17, 0, 51); p.headRoll = 0.2; p.headPitch = -0.1; p.fl = V3(24, 7, 5); p.fr = V3(20, -7, 5)
            }
        case .feather:
            let c = t / 0.7, q = frac(c), jump = Int(c) % 4 == 3, left = y > 0
            p.hip = V3(-9, 0, 18); p.chest = V3(3, 0, 38); p.head = V3(9, y * 0.18, 63); p.hipR = 18; p.chestR = 14
            p.fl = V3(13, 6, 5); p.fr = V3(13, -6, 5); p.hl = V3(3, 11, 5); p.hr = V3(3, -11, 5); p.headYaw = y * 0.03; p.headPitch = 0.1 + (z - 47) * 0.02; p.headRoll = y * 0.01
            if jump, q < 0.6 {
                let k = sin(q / 0.6 * .pi); p.lift = 9 * k; p.hip.z += 8 * k; p.squash = 0.06 * k; p.fl = V3(31, y + 5, z - 8); p.fr = V3(31, y - 5, z - 8)
            } else if q < 0.45 { let to = V3(30, y, z - 6 + 6 * cos(q / 0.45 * .pi)); if left { p.fl = to } else { p.fr = to } }
            else { let up = V3(23, left ? 8 : -8, 27); if left { p.fl = up } else { p.fr = up } }
        case .fish:
            let u = fmod(t, 6.4)
            if u < 2.1 {
                let q = frac(u / 0.7), left = Int(u / 0.7) % 2 == 0
                crouch(&p); p.head.z += (z - 6) * 0.35; p.headPitch = -0.3 + (z - 6) * 0.025
                let paw = q < 0.25 ? V3(38, left ? 3 : -3, 9) : V3(28, left ? 7 : -7, 5 + 14 * smooth((q - 0.6) / 0.3)); if left { p.fl = paw } else { p.fr = paw }
            } else if u < 5.4 {                                 // on its back, hugging and kicking
                let k = sin(t * 15) * 6
                p.rollX = .pi * 0.92; p.lift = 2; p.hip = V3(-16, 0, 33); p.chest = V3(12, 0, 34); p.head = V3(31, 0, 33); p.headPitch = -0.6; p.headYaw = 0.3
                p.fl = V3(13, 9, -4); p.fr = V3(13, -9, -4); p.hl = V3(-15 + k, 7, -2); p.hr = V3(-15 - k, -7, -2); p.tailUp = 0; p.tailCurl = 0.03; p.tailBase = V3(-13, 0, 0)
            } else { crouch(&p) }
        case .ball:
            let u = fmod(t, 6)
            p.tailBase = V3(-11, 0, 7); p.tailUp = 0.9
            if u < 1.35 { let k = smooth(u / 0.3); p.head = V3(21, 0, 52 + (z - 7) * 0.15); p.headPitch = -0.28 + (z - 7) * 0.01; p.mouth = 0.3 + 0.1 * k }
            else if u < Self.ballGrab + 0.15 {                  // steps up to it, nose down and jaws wide, and only then bites
                p.hip = V3(-13, 0, 35); p.chest = V3(18, 0, 26); p.head = V3(40, 0, 36); p.headPitch = -0.62; p.mouth = u < Self.ballGrab - 0.05 ? 0.95 : 0.45
                p.fl = V3(24, 7, 5); p.fr = V3(19, -7, 5)
            } else {
                let w = sin(t * 11) * smooth((u - 2.7) / 0.3) * (1 - smooth((u - 5.5) / 0.3))
                p.head = V3(22, 0, 60); p.headPitch = 0.12; p.headYaw = 0.22 * w; p.headRoll = 0.10 * w; p.mouth = 0.45
            }
        case .bone:
            let u = fmod(t, 6.4), b = sin(t * 11)
            p.hip = V3(-13, 0, 15); p.chest = V3(5, 0, 19); p.hipR = 16; p.chestR = 14; p.tailBase = V3(-12, 0, -3)
            p.fl = V3(31, 9, 5); p.fr = V3(31, -9, 5); p.hl = V3(-6, 11, 5); p.hr = V3(-6, -11, 5)
            if u < 4 || u > 5.8 { let side: Float = sin(t * 1.6) > 0 ? 1 : -1; p.head = V3(14, side * 2, 36 + 0.9 * b); p.headPitch = -0.40; p.headRoll = 0.20 * side; p.mouth = 0.62 + 0.13 * b }
            else { p.head = V3(12, 0, 45); p.headPitch = 0.1; p.headRoll = 0.10 * sin(t * 5); p.mouth = 0.62 }
        default:
            let (a, q, high) = Self.bat(t)
            crouch(&p); p.head.y = y * 0.3; p.headYaw = y * 0.035; p.headRoll = -y * 0.008
            if high { p.head.z += (z - 8) * 0.3; p.headPitch += (z - 8) * 0.022 }
            let hit = V3(36, a * (12 - 10 * min(1, q / 0.25)), 11), wait = V3(30, -a * 13, 7 + 11 * smooth((q - 0.45) / 0.3))
            if q < 0.35 { if a > 0 { p.fl = hit } else { p.fr = hit } }
            if q > 0.45 { if a > 0 { p.fr = wait } else { p.fl = wait } }
        }
    }
    private func crouch(_ p: inout Pose) {
        p.hip = V3(-11, 0, 18); p.chest = V3(6, 0, 30); p.head = V3(17, 0, 50); p.hipR = 18; p.chestR = 14; p.headPitch = -0.22
        p.fl = V3(19, 7, 5); p.fr = V3(19, -7, 5); p.hl = V3(-1, 11, 5); p.hr = V3(-1, -11, 5)
    }
    func happy(_ t: Float) -> Bool { switch self { case .mouse: let u = fmod(t, 5.6); return u > 3.2 && u < 4.6; case .fish: let u = fmod(t, 6.4); return u > 2.6 && u < 5.3; case .ball: let u = fmod(t, 6); return u > 2.8 && u < 5.8; case .bone: let u = fmod(t, 6.4); return u > 4.2 && u < 5.8; default: return false } }

    // ---- the mouth of a husky
    /// A point on the head, from where the head really is right now: forward, left and up from its middle, in cat space.
    private static func head(_ a: Animator, _ f: Float, _ l: Float, _ u: Float) -> V3 {
        let p = a.pose, cy = cos(p.headYaw), sy = sin(p.headYaw), cp = cos(p.headPitch), sp = sin(p.headPitch), cr = cos(p.headRoll), sr = sin(p.headRoll)
        let F = V3(cy * cp, sy * cp, sp), L0 = V3(-sy, cy, 0), U0 = simd_cross(F, L0), L = L0 * cr + U0 * sr, U = U0 * cr - L0 * sr
        let away: V3 = F * f + L * l + U * u
        var q = p.head + away * a.headSize; q.z = q.z * (1 + p.squash) + p.lift; return q
    }
    private static func mouth(_ a: Animator, _ slide: Float, _ down: Float) -> V3 { head(a, a.husky ? 27 : 21, slide, a.husky ? -down : 4 - down) }
    /// From the feet to a point in cat space, as it is seen on the screen.
    private static func seen(_ v: V3, _ h: Float) -> V2 { let x = v.x * cos(h) - v.y * sin(h), y = v.x * sin(h) + v.y * cos(h); return V2(x, y * 0.42 + v.z * 0.9075) }
    /// The middle of a carried ball, from the feet.
    static func carried(_ a: Animator) -> V2 { seen(mouth(a, 0, 16), a.heading) }
    /// The edge of a husky's upper lip, from cheek to cheek. The same curves as in the shader.
    private static func lip(_ a: Animator, _ on: (V3) -> CGPoint) -> [CGPoint] {
        let R: Float = 20.9, h = a.heading
        func depth(_ v: V3) -> Float { v.z * 0.42 - (v.x * sin(h) + v.y * cos(h)) * 0.9075 }
        let z0 = depth(head(a, 0, 0, 0)), vF = (depth(head(a, 1, 0, 0)) - z0) / a.headSize, vL = (depth(head(a, 0, 1, 0)) - z0) / a.headSize
        var out: [CGPoint] = []
        for sd in [Float(1), -1] {
            let near = smooth((vF * 0.5 + sd * vL * 0.87 + 0.25) / 0.55), side = sd * 0.32 * near
            func at(_ f: Float, _ l: Float, _ u: Float) -> V3 { head(a, f * R + 1.3, l * R, u * R) }
            let F = at(1.42, 0, -0.50), B = at(1.42 - 0.20 * near, side * 1.05, -0.64), C = at(1.38 - 0.46 * near, side, -0.43)
            var part: [CGPoint] = []
            for i in 0...6 { let t = V3(repeating: Float(i) / 6); part.append(on(simd_mix(simd_mix(F, B, t), simd_mix(B, C, t), t))) }
            if sd > 0 { out += part.reversed() } else { out += part.dropFirst() }
        }
        return out
    }

    // ---- drawings
    static func draw(_ c: CGContext, _ a: Animator) {
        var s = a.toy.spot(a.toyTime), k = CGFloat(a.toyShow); let h = a.heading, bone = a.toy == .bone, grip: Float = bone ? 14 : 16
        if s.hold > 0 { s.p = simd_mix(s.p, mouth(a, s.slide, grip), V3(repeating: s.hold)) }
        func on(_ v: V3) -> CGPoint { let q = seen(v, h); return CGPoint(x: 120 + CGFloat(q.x), y: 58 + CGFloat(q.y)) }
        let p = on(s.p), low = on(V3(s.p.x, s.p.y, 0)), far = max(0.4, 1 - CGFloat(s.p.z) / 90)
        c.saveGState(); c.setFillColor(NSColor(white: 0, alpha: 0.15 * k * far * (a.lab && a.toy == .ball ? CGFloat(1 - s.hold) : 1)).cgColor); let w: CGFloat = a.toy == .fish || bone ? 26 : a.toy == .ball ? 15 : 19; c.fillEllipse(in: CGRect(x: low.x - w / 2 * far + 2, y: low.y - 4, width: w * far, height: 6.5 * far)); c.restoreGState()
        if a.toy == .feather {                                  // the string goes up and fades
            let top = CGPoint(x: 120 + (p.x - 120) * 0.45, y: CGFloat(canvasH) - 4)
            for i in 0..<14 { let f = CGFloat(i) / 14, g = CGFloat(i + 1) / 14; c.setStrokeColor(NSColor(hex: "8A6A5A").withAlphaComponent((1 - f) * 0.9 * k).cgColor); c.setLineWidth(1.3)
                func at(_ q: CGFloat) -> CGPoint { CGPoint(x: p.x + (top.x - p.x) * q * q, y: p.y + (top.y - p.y) * q) }; c.move(to: at(f)); c.addLine(to: at(g)); c.strokePath() }
        }
        if a.carry { k *= CGFloat(a.ballSize) }
        var edge = a.husky && s.hold > 0.5 ? lip(a, on) : []
        c.saveGState()
        func leaveOut(_ f: (CGMutablePath) -> Void) { let q = CGMutablePath(); q.addRect(CGRect(x: -400, y: -400, width: 1200, height: 1200)); f(q); c.addPath(q); c.clip(using: .evenOdd) }
        if a.carry, sin(h) > 0.15 {                             // walks away from you: the head hides it
            edge = []; let o = on(head(a, 0, 0, 0)), r = 21 * CGFloat(a.headSize)
            leaveOut { $0.addEllipse(in: CGRect(x: o.x - r, y: o.y - r, width: 2 * r, height: 2 * r)) }
        }
        if let first = edge.first, let last = edge.last {       // the snout is in front of what it bites
            let o = on(head(a, 24, 0, 0)), m = on(head(a, 24, 0, 14)), up = CGPoint(x: m.x - o.x, y: m.y - o.y)
            leaveOut { $0.addLines(between: edge + [CGPoint(x: last.x + up.x, y: last.y + up.y), CGPoint(x: first.x + up.x, y: first.y + up.y)]); $0.closeSubpath() }
        }
        c.translateBy(x: p.x, y: p.y); c.scaleBy(x: k * (s.back ? -1 : 1), y: k)
        if bone {                                               // lies across the mouth, so it turns with the head
            let l = on(mouth(a, 10, grip)), r = on(mouth(a, -10, grip)); var dx = l.x - r.x, dy = l.y - r.y; if dx < 0 { dx = -dx; dy = -dy }
            c.rotate(by: atan2(dy, max(dx, 1))); c.scaleBy(x: max(0.72, min(1, hypot(dx, dy) / 20)), y: 1)
        } else { c.rotate(by: CGFloat(s.turn) * (cos(h) <= 0 ? -1 : 1)) }
        a.toy.paint(c, CGFloat(a.toyTime), heldLab: a.lab && s.hold > 0.5); c.restoreGState()
        if !edge.isEmpty { c.setLineCap(.round); c.setLineJoin(.round); c.addLines(between: edge); c.setStrokeColor(NSColor(hex: "1F1417").cgColor); c.setLineWidth(0.75); c.strokePath() }
    }
    /// One toy around (0, 0), about 26 units wide.
    func paint(_ c: CGContext, _ t: CGFloat, heldLab: Bool = false) {
        c.setLineCap(.round); c.setLineJoin(.round)
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func path(_ f: (CGMutablePath) -> Void) -> CGPath { let p = CGMutablePath(); f(p); return p }
        func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry), transform: nil) }
        func edge(_ l: [CGPath]) { c.setStrokeColor(NSColor(hex: "FAFAF7").cgColor); c.setLineWidth(3.6); for p in l { c.addPath(p); c.strokePath() } }
        func fill(_ p: CGPath, _ k: String) { c.addPath(p); c.setFillColor(NSColor(hex: k).cgColor); c.fillPath(); c.addPath(p); c.setStrokeColor(NSColor(white: 0, alpha: 0.22).cgColor); c.setLineWidth(0.7); c.strokePath() }
        func line(_ p: CGPath, _ k: String, _ w: CGFloat, _ al: CGFloat = 1) { c.addPath(p); c.setStrokeColor(NSColor(hex: k).withAlphaComponent(al).cgColor); c.setLineWidth(w); c.strokePath() }
        switch self {
        case .mouse:
            let wag = sin(t * 14) * 3
            let tail = path { $0.move(to: pt(-10, -2)); $0.addCurve(to: pt(-23, 1 + wag), control1: pt(-15, -5), control2: pt(-18, 5 - wag)) }
            let body = path { $0.move(to: pt(13, -2)); $0.addCurve(to: pt(-11, -4), control1: pt(8, 11), control2: pt(-11, 12)); $0.addCurve(to: pt(13, -2), control1: pt(-9, -6), control2: pt(10, -6)); $0.closeSubpath() }
            let key = path { p in let w = 1.2 + abs(cos(t * 9)) * 3.4; p.move(to: pt(-3, 6)); p.addLine(to: pt(-3, 10)); p.addEllipse(in: CGRect(x: -3 - w, y: 10, width: w, height: 4.4)); p.addEllipse(in: CGRect(x: -3, y: 10, width: w, height: 4.4)) }
            edge([tail, body, oval(3.5, 6, 3.6, 3.8), key]); line(tail, "E58B98", 1.8); line(key, "D9A02B", 1.7); fill(body, "9AA6B5"); fill(oval(3.5, 6, 3.6, 3.8), "B9C3CF"); fill(oval(3.7, 5.8, 2, 2.2), "F0A9B4")
            c.setFillColor(NSColor(hex: "1D1D1F").cgColor); c.addPath(oval(8, 1.6, 1.2, 1.4)); c.fillPath(); fill(oval(13, -1.6, 1.4, 1.3), "E58B98")
        case .feather:
            func plume(_ g: CGFloat, _ l: CGFloat) -> CGPath { var m = CGAffineTransform(rotationAngle: g); return path { $0.move(to: pt(0, 0)); $0.addCurve(to: pt(0, -l), control1: pt(-6.5, -l * 0.35), control2: pt(-4, -l * 0.9)); $0.addCurve(to: pt(0, 0), control1: pt(4, -l * 0.9), control2: pt(6.5, -l * 0.35)); $0.closeSubpath() }.copy(using: &m)! }
            let f = sin(t * 11) * 0.06, l = [plume(-0.62 - f, 15), plume(0.62 + f, 15), plume(0, 19)]
            edge(l + [oval(0, 0, 2.8, 2.8)]); for (p, k) in zip(l, ["37A6A0", "F0A33A", "E0567A"]) { fill(p, k) }
            for g in [-0.62 - f, 0.62 + f, 0] { line(path { $0.move(to: pt(0, 0)); $0.addLine(to: pt(sin(g) * 11, -cos(g) * 11)) }, "FFFFFF", 0.9, 0.7) }
            fill(oval(0, 0, 2.8, 2.8), "7A4B2E")
        case .fish:
            let w = sin(t * 13) * 2, fin = path { $0.move(to: pt(-8, 0)); $0.addLine(to: pt(-16.5, 6.5 + w)); $0.addQuadCurve(to: pt(-16.5, -6.5 + w), control: pt(-12.5, w)); $0.closeSubpath() }
            let body = path { $0.move(to: pt(14, 0)); $0.addCurve(to: pt(-10, 0), control1: pt(8, 10.5), control2: pt(-4, 9)); $0.addCurve(to: pt(14, 0), control1: pt(-4, -9), control2: pt(8, -10.5)); $0.closeSubpath() }
            edge([fin, body]); fill(fin, "F08A4B"); fill(body, "4FA9D8")
            for x in [-4.5, -0.5, 3.5] as [CGFloat] { line(path { $0.move(to: pt(x, 4.6)); $0.addQuadCurve(to: pt(x, -4.6), control: pt(x + 2.6, 0)) }, "FFFFFF", 1.2, 0.75) }
            line(path { $0.move(to: pt(7.6, 3)); $0.addLine(to: pt(10, 0.6)); $0.move(to: pt(10, 3)); $0.addLine(to: pt(7.6, 0.6)) }, "1D1D1F", 1.1)
        case .ball:
            let o = oval(0, 0, 7, 7)
            if heldLab { c.addPath(oval(0, 0, 7.5, 7.5)); c.setFillColor(NSColor(hex: "8FA02A").cgColor); c.fillPath() } else { edge([o]) }; fill(o, "C9DE3C"); c.saveGState(); c.addPath(o); c.clip()
            line(path { $0.move(to: pt(-7, 5)); $0.addQuadCurve(to: pt(-5, -7), control: pt(0, 0.5)) }, "FFFFFF", 1.3)
            line(path { $0.move(to: pt(7, -5)); $0.addQuadCurve(to: pt(5, 7), control: pt(0, -0.5)) }, "FFFFFF", 1.3); c.restoreGState()
        case .bone:
            var parts = [CGPath(rect: CGRect(x: -9, y: -2.6, width: 18, height: 5.2), transform: nil)]
            for x in [-9.6, 9.6] as [CGFloat] { for y in [-3, 3] as [CGFloat] { parts.append(oval(x, y, 3.7, 3.7)) } }
            for p in parts { line(p, "C9AE86", 1.6) }
            c.setFillColor(NSColor(hex: "F6EAD2").cgColor); for p in parts { c.addPath(p); c.fillPath() }
            line(path { $0.move(to: pt(-6, 1.1)); $0.addQuadCurve(to: pt(6, 1.1), control: pt(0, 1.7)) }, "FFFFFF", 1.1, 0.8)
        default:
            let k = Look.now.accentHex, o = oval(0, 0, 8.5, 8.5), end = path { $0.move(to: pt(6, -6)); $0.addCurve(to: pt(17, -5), control1: pt(10, -11), control2: pt(12, -1)) }
            edge([o, end]); line(end, k, 1.5); fill(o, k); c.saveGState(); c.addPath(o); c.clip()
            for (a, b, d, w) in [(pt(-2, -8), pt(-6, -1), pt(-1, 8), false), (pt(2, -8), pt(-1, -1), pt(4, 7), false), (pt(-8, 3), pt(1, 8), pt(8, 1), true), (pt(-8, -1), pt(1, 4), pt(8, -2), true), (pt(-7, -5), pt(1, 0), pt(7, -5), true)] {
                line(path { $0.move(to: a); $0.addQuadCurve(to: d, control: b) }, w ? "FFFFFF" : "000000", 1, w ? 0.6 : 0.25)
            }
            c.restoreGState()
        }
    }
    /// For the tiles in the settings.
    static func picture(_ k: Plaything, _ side: CGFloat, husky: Bool = false) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let one = r.width / 38
            if k == .any, husky {
                for (x, y, t) in [(12, 26, Plaything.ball), (23, 12, .bone)] as [(CGFloat, CGFloat, Plaything)] { c.saveGState(); c.translateBy(x: x * one, y: y * one); c.scaleBy(x: one * 0.8, y: one * 0.8); t.paint(c, 0.1); c.restoreGState() }
            } else if k == .any {
                for (i, t) in real.enumerated() { c.saveGState(); c.translateBy(x: side * (i % 2 == 0 ? 0.27 : 0.73), y: side * (i < 2 ? 0.74 : 0.25)); c.scaleBy(x: one * 0.52, y: one * 0.52); if t == .feather { c.translateBy(x: 0, y: 9) }; t.paint(c, 0.1); c.restoreGState() }
            } else if k == .none { c.setStrokeColor(NSColor(white: 0, alpha: 0.35).cgColor); c.setLineWidth(2); let o = r.insetBy(dx: side * 0.26, dy: side * 0.26); c.strokeEllipse(in: o); c.move(to: CGPoint(x: side * 0.33, y: side * 0.33)); c.addLine(to: CGPoint(x: side * 0.67, y: side * 0.67)); c.strokePath() }
            else { c.translateBy(x: side / 2 + (k == .mouse ? 3 : 0) * one, y: side / 2 + (k == .feather ? 9 : k == .mouse ? -3 : 0) * one); c.scaleBy(x: one * 1.05, y: one * 1.05); k.paint(c, 0.1) }
            return true
        }
    }
}
