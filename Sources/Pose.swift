import Foundation
import simd

typealias V3 = SIMD3<Float>
typealias V2 = SIMD2<Float>

func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func clamp01(_ x: Float) -> Float { min(max(x, 0), 1) }
func smooth(_ x: Float) -> Float { let t = clamp01(x); return t * t * (3 - 2 * t) }
func frac(_ x: Float) -> Float { x - floor(x) }
func wrapAngle(_ a: Float) -> Float { var x = a.truncatingRemainder(dividingBy: 2 * .pi); if x > .pi { x -= 2 * .pi }; if x < -.pi { x += 2 * .pi }; return x }

enum Act: String, CaseIterable, Identifiable {
    case idle, walk, run, sit, loading, sleep, wake, leftPaw, rightPaw, bothPaws, drag, fall, purr, scratch, howl, dig, sniff, yawn, tantrum, stretch, meow, roll, play, paw, beg, flop
    var id: String { rawValue }
    var label: String {
        L("move.\(rawValue)")
    }
    /// Length of one play; nil = lasts as long as the situation does.
    var duration: Float? {
        switch self {
        case .leftPaw, .rightPaw: return 0.42
        case .bothPaws: return 0.5
        case .paw: return 2.6
        case .beg: return 3.8
        case .fall: return 2.6
        case .purr: return 2.0
        case .scratch: return 2.8
        case .howl: return 3.9
        case .dig: return 1.5
        case .yawn: return 2
        case .tantrum: return 3.8
        case .stretch: return 1.3
        case .wake: return 0.9
        case .meow: return 1.1
        default: return nil
        }
    }
}

/// Joint positions in cat space: x forward, y left, z up, in units where a standing cat is about 100 tall.
/// Plain floats only, so the springs can walk over the memory.
struct Pose {
    var hip = V3(-17, 0, 33), chest = V3(11, 0, 34), head = V3(23, 0, 58)
    var fl = V3(13, 7, 5), fr = V3(13, -7, 5), hl = V3(-20, 7.5, 5), hr = V3(-20, -7.5, 5)
    var tailBase = V3(-11, 0, 7)
    var headYaw: Float = 0, headPitch: Float = 0.24, headRoll: Float = 0, earBack: Float = 0
    var tailUp: Float = 0.98, tailCurl: Float = 0.135, tailSide: Float = 0, tailSideCurl: Float = 0
    var rollX: Float = 0, rollY: Float = 0, lift: Float = 0, hipR: Float = 14.5
    var chestR: Float = 13.5, eyeOpen: Float = 1, mouth: Float = 0, tuck: Float = 0
    var squash: Float = 0, tailWave: Float = 0.1      // squash > 0 is tall and thin, < 0 is short and wide

    /// How fast each joint follows its target, and how much it swings past (1 = not at all). Loose parts swing most.
    static let speed: Pose = {
        var p = Pose(); let feet = V3(repeating: 1.5), one = V3(repeating: 1)
        p.hip = one; p.chest = one; p.head = one * 0.82; p.fl = feet; p.fr = feet; p.hl = feet; p.hr = feet; p.tailBase = one
        p.headYaw = 0.8; p.headPitch = 0.8; p.headRoll = 0.7; p.earBack = 0.95; p.tailUp = 0.55; p.tailCurl = 0.42; p.tailSide = 0.5; p.tailSideCurl = 0.4
        p.rollX = 0.8; p.rollY = 0.8; p.lift = 1; p.hipR = 1; p.chestR = 1; p.eyeOpen = 2; p.mouth = 1.4; p.tuck = 1.2; p.squash = 0.9; p.tailWave = 0.6
        return p
    }()
    static let calm: Pose = {
        var p = Pose(); let feet = V3(repeating: 1), body = V3(repeating: 0.68)
        p.hip = body; p.chest = body; p.head = V3(repeating: 0.55); p.fl = feet; p.fr = feet; p.hl = feet; p.hr = feet; p.tailBase = V3(repeating: 1)
        p.headYaw = 0.6; p.headPitch = 0.5; p.headRoll = 0.5; p.earBack = 0.35; p.tailUp = 0.75; p.tailCurl = 0.7; p.tailSide = 0.5; p.tailSideCurl = 0.55
        p.rollX = 0.8; p.rollY = 1; p.lift = 0.8; p.hipR = 0.6; p.chestR = 0.6; p.eyeOpen = 1; p.mouth = 0.7; p.tuck = 1; p.squash = 0.34; p.tailWave = 1
        return p
    }()

    /// Moves `a` towards `goal` as if every joint hung on a spring.
    static func spring(_ a: inout Pose, _ v: inout Pose, _ goal: Pose, _ rate: Float, _ dt: Float) {
        let steps = max(1, Int((dt * 240).rounded(.up))), h = dt / Float(steps)
        withUnsafeMutableBytes(of: &a) { ap in withUnsafeMutableBytes(of: &v) { vp in withUnsafeBytes(of: goal) { gp in withUnsafeBytes(of: speed) { sp in withUnsafeBytes(of: calm) { cp in
            let x = ap.bindMemory(to: Float.self), u = vp.bindMemory(to: Float.self), g = gp.bindMemory(to: Float.self), s = sp.bindMemory(to: Float.self), c = cp.bindMemory(to: Float.self)
            for i in 0..<x.count {
                let w = rate * s[i]
                for _ in 0..<steps { u[i] = (u[i] + w * w * h * (g[i] - x[i])) / (1 + 2 * c[i] * w * h); x[i] += u[i] * h }
            }
        } } } } }
    }
    static var still: Pose { var p = Pose(); withUnsafeMutableBytes(of: &p) { for i in $0.indices { $0[i] = 0 } }; return p }
}

enum EyeMode: Float { case open = 0, happy = 1, closed = 2, dizzy = 3 }

/// Turns "what the cat is doing" into a pose, blending smoothly between moves.
final class Animator {
    private(set) var act = Act.idle
    private(set) var t: Float = 0
    private(set) var time: Float = 0
    private(set) var pose = Pose()
    private var motion = Pose.still  // how fast every joint is moving
    var turnRate: Float = 0          // set by the follower: turning speed, and speeding up (+) or braking (-)
    var push: Float = 0
    var heading: Float = -2.3        // ground angle; 0 = right, -pi/2 = towards the viewer
    var phase: Float = 0             // walk cycle
    var gait: Float = 1.3            // cycles per second, set by the follower
    var held = false                 // button still down: keep the paw on the ground
    var rollAngle: Float = 0
    var rollSpeed: Float = 5
    var loudness: Float = 0.7
    private(set) var wind: Float = 0 // lifts a cape: 0 hangs, 1 flies straight back
    private var blinkAt: Float = 2, twitchAt: Float = 3
    var toys = Plaything.yarn        // what it may play with
    private(set) var toy = Plaything.yarn, toyTime: Float = 0, toyShow: Float = 0      // the toy in use; it pops in, and shrinks away when play stops

    var lab = false                  // a labrador: a dog too, with a straight tail and tricks of its own
    var husky = false                // pants, barks twice and curls its tail
    var rollUntil: Float = 0         // a husky rolls until then and stays on its back, playing dead
    private var dead: Bool { husky && act == .roll && t > rollUntil + 0.15 }
    var headSize: Float = 1          // of the character, so that toys find the mouth
    private(set) var pant: Float = 0 // how far the tongue hangs out
    var reach = false, carry = false // fetching the ball: nose to the floor, and the ball between the teeth
    var ballSize: Float = 1          // of the ball it carries, so that it matches the one on the screen
    private var pants: Bool { husky && (act == .idle || act == .sit || act == .purr) && trick == .none && !reach && !carry }
    static let dreamsAfter: Float = 6     // seconds asleep until a husky tips over on its side and runs in its dreams
    /// The paws twitch in bursts, with quiet breathing in between.
    private var dream: Float {
        guard husky, act == .sleep else { return 0 }
        let s = t - Animator.dreamsAfter
        return smooth((s - 1.2) / 0.5) * smooth((sin(s * 1.5) + 0.25) / 0.4)
    }
    enum Trick { case none, tilt, scratch, shake, paw }
    /// What a husky does by itself inside the moves every animal has. Follows the clock of the move, so nothing else needs to know.
    var trick: Trick { husky ? trickAt.trick : .none }
    private var trickAt: (trick: Trick, at: Float, length: Float) {
        if reach || carry { return (.none, 0, 0) }
        if lab, act == .paw { return (.paw, t, 2.6) }
        let s = act == .sit ? t.truncatingRemainder(dividingBy: 10) : t
        func during(_ a: Act, _ from: Float, _ to: Float) -> Bool { act == a && s >= from && s < to }
        if during(.idle, 2.2, 4.6) { return (.tilt, s - 2.2, 2.4) }
        if lab, during(.sit, 1.2, 3.8) { return (.paw, s - 1.2, 2.6) }
        if during(.sit, 1.2, 3.6) { return (.tilt, s - 1.2, 2.4) }
        if during(.sit, 5, 7.2) { return (.scratch, s - 5, 2.2) }
        if during(.scratch, 0.15, 2.4) { return (.scratch, s - 0.15, 2.25) }
        if during(.sit, 7.4, 8.2) { return (.shake, s - 7.4, 0.8) }
        if during(.wake, 0.15, 0.9) { return (.shake, s - 0.15, 0.75) }
        return (.none, 0, 0)
    }

    var finished: Bool { act.duration.map { t >= $0 } ?? false }

    func play(_ a: Act, restart: Bool = false) {
        guard a != act || restart else { return }
        // A kick of squash and stretch sells the change of move.
        switch (act, a) {
        case (.run, .idle), (.run, .walk), (.roll, _): motion.squash -= 2.6
        case (_, .run): motion.squash -= 1.6
        case (_, .sit), (_, .sleep): motion.squash -= 1.4
        case (_, .meow), (_, .purr): motion.squash += 1.8
        case (_, .bothPaws), (_, .tantrum): motion.squash += 2.4
        case (_, .stretch), (_, .wake): motion.squash += 1
        default: break
        }
        act = a; t = 0
        if a == .play { toy = toys.pick(husky: husky) }
        if a == .roll { rollAngle = 0; rollUntil = 1.5 }
    }
    func dropToy() { toyShow = 0 }
    func snap() { pose = target(); motion = Pose.still }
    func seek(_ x: Float) { t = x; toyTime = x; toyShow = act == .play ? 1 : 0; time = x; phase = x * gait; rollAngle = x * rollSpeed; wind = act == .run ? 1 : act == .walk ? 0.45 : 0; snap(); pant = pants ? 1 : 0 }

    func step(_ dt: Float) {
        time += dt
        wind += ((act == .run ? 1 : act == .walk || act == .drag ? 0.45 : act == .fall ? 0.7 : 0) - wind) * (1 - exp(-7 * dt))
        let d = act.duration
        // While the button is held, freeze the tap at the moment of contact.
        if held, act == .leftPaw || act == .rightPaw || act == .bothPaws, t > 0.16 { t = 0.16 } else { t += dt }
        if held, act == .dig, t > 1.15 { t -= 2 / Animator.strokes }       // digs on while the wheel is held down
        if held, act == .paw, t > 1.8 { t -= 2 * .pi / 8 }       // keeps the paw up while the wheel is held
        if let d, t > d { t = d }
        if act == .play { toyTime = t }
        if carry { toy = .ball; toyTime = 4; toyShow = 1 }
        else { toyShow += ((act == .play ? 1 : 0) - toyShow) * (1 - exp(-(act == .play ? 9 : 16) * dt)) }
        pant += ((pants ? 1 : 0) - pant) * (1 - exp(-12 * dt))
        phase = frac(phase + gait * dt)
        if act == .roll, husky, t > rollUntil {     // settles on its back, by the shortest way
            let turns = ((rollAngle - .pi) / (2 * .pi)).rounded(), onBack: Float = 2 * .pi * turns + .pi
            rollAngle += (onBack - rollAngle) * (1 - exp(-9 * dt))
        } else if act == .roll { rollAngle += rollSpeed * dt }
        if time > blinkAt + 0.16 { blinkAt = time + .random(in: 1.8...4.5) }
        if time > twitchAt + 0.25 { twitchAt = time + .random(in: 2.5...6) }
        var rate: Float
        switch act {
        case .leftPaw, .rightPaw, .bothPaws: rate = 46
        case .walk, .run, .drag, .roll, .sniff, .tantrum, .flop: rate = 34
        case .dig: rate = 48
        case .sleep where husky && t > Animator.dreamsAfter + 1.2: rate = 28
        case .sleep, .sit, .loading: rate = 11
        case .play: rate = 24
        default: rate = 19
        }
        if trick == .scratch || trick == .shake || (husky && act == .purr) { rate = 32 } else if reach { rate = 26 }
        // Whole-body rotations wrap, so unwind them before blending back.
        if act != .roll, abs(pose.rollY) > .pi { pose.rollY = wrapAngle(pose.rollY); motion.rollY = 0 }
        if husky, act != .roll, act != .fall, abs(pose.rollX) > .pi { pose.rollX = wrapAngle(pose.rollX); motion.rollX = 0 }
        let goal = target()
        let keepRoll = act == .roll
        Pose.spring(&pose, &motion, goal, rate, min(dt, 0.05))
        if keepRoll { pose.rollY = goal.rollY; motion.rollY = 0; if husky { pose.rollX = goal.rollX; motion.rollX = 0 } }
        pose.squash = max(-0.22, min(0.2, pose.squash)); pose.eyeOpen = clamp01(pose.eyeOpen); pose.mouth = max(0, pose.mouth); pose.tuck = clamp01(pose.tuck)
        pose.earBack = max(-0.15, min(1, pose.earBack))
        if act != .roll { pose.tailUp = max(-0.35, pose.tailUp); pose.tailCurl = max(-0.12, pose.tailCurl) }
    }

    var eyes: EyeMode {
        if trick == .scratch { return .happy }
        if trick == .shake || dead { return .closed }
        switch act {
        case .beg: return .open
        case .flop: return t > 1 ? .happy : .open
        case .howl: return t > 0.25 && t < 3.55 ? .closed : .open
        case .yawn: return t > 0.35 && t < 1.6 ? .closed : .open
        case .tantrum: return Animator.talk(t) > 0.25 ? .closed : .open
        case .sleep: return t > 0.8 ? .closed : .open
        case .purr, .meow: return .happy
        case .play: return toy.happy(t) ? .happy : .open
        case .fall: return .dizzy
        case .wake: return t < 0.55 ? .closed : .open
        case .stretch: return t > 0.35 && t < 0.95 ? .closed : .open
        default: return .open
        }
    }
    /// Extra turn on top of the heading (spinning, turning while purring).
    var spin: Float {
        switch act {
        case .purr: return husky ? 0 : smooth(t / 2) * 2 * .pi
        case .fall: return smooth(t / 0.8) * 4 * .pi
        default: return 0
        }
    }

    private var viewSide: Float { cos(heading) <= 0 ? 1 : -1 }
    private func foot(_ p: Float, _ amp: Float, _ lift: Float) -> V3 {
        let p = frac(p)
        if p < 0.55 { return V3(amp * (1 - 2 * p / 0.55), 0, 0) }
        let q = (p - 0.55) / 0.45
        return V3(amp * (-1 + 2 * smooth(q)), 0, lift * sin(.pi * q))
    }

    private func target() -> Pose {
        var p = Pose()
        let breathe = sin(time * 2.4)
        switch act {
        case .idle, .purr, .meow, .leftPaw, .rightPaw, .bothPaws:
            p.head.z += breathe * 0.7; p.chest.z += breathe * 0.4
            p.tailUp += sin(time * 1.7) * 0.14; p.tailCurl += sin(time * 1.7 - 0.9) * 0.1; p.tailSide = sin(time * 1.1) * 0.3
        case .walk, .sniff: walk(&p)
        case .run: run(&p)
        case .sit, .scratch, .howl, .yawn, .tantrum, .paw, .beg: sit(&p)
        case .dig, .flop: break
        case .play: toy.pose(&p, t)
        case .loading:
            sit(&p)
            p.headRoll = sin(time * 2.6) * 0.2; p.head.y = -sin(time * 2.6) * 2.5
        case .sleep:
            if t < 0.45 { sit(&p) } else { loaf(&p) }
        case .wake:
            if t < 0.12 { loaf(&p) } else if t < 0.65 { bow(&p) }
        case .stretch: if t < 1.1 { bow(&p); p.tailUp += sin(time * 6) * 0.1 }
        case .drag:
            walk(&p)
            let hl = p.hl, hr = p.hr
            bow(&p)
            p.hl = hl; p.hr = hr
            p.hip = V3(-13, 0, 35); p.chest = V3(15, 0, 24); p.head = V3(25, 0, 41)
            p.fl = V3(32, 5, 7); p.fr = V3(32, -5, 7)
        case .roll:
            p.hip = V3(-6, 0, 21); p.chest = V3(6, 0, 23); p.head = V3(9, 0, 27); p.hipR = 18.5; p.chestR = 18
            p.fl = V3(12, 5, 11); p.fr = V3(12, -5, 11); p.hl = V3(3, 7, 7); p.hr = V3(3, -7, 7)
            p.headPitch = -0.7; p.earBack = 0.8; p.tuck = 1; p.tailBase = V3(-13, 0, -4); p.tailUp = -1.2; p.tailCurl = 0.62; p.tailWave = 0
            p.rollY = rollAngle
        case .fall:
            p.tailUp = 0.5
            if t < 0.8 {
                run(&p); p.head.z += 4
            } else if t < 2.15 {
                let k = sin(time * 9) * 1.5
                p.rollX = .pi * 0.9; p.lift = 2
                p.hip = V3(-16, 0, 33); p.chest = V3(12, 0, 34); p.head = V3(34, 0, 37); p.headPitch = -0.85; p.headYaw = 0.35 * viewSide
                p.fl = V3(14 + k, 8, 1); p.fr = V3(10 - k, -8, 1); p.hl = V3(-20 - k, 8, 1); p.hr = V3(-16 + k, -8, 1)
                p.tailUp = 0; p.tailCurl = 0.02
            } else { loaf(&p); p.head.z += 8 }
        }

        switch act {
        case .leftPaw, .rightPaw, .bothPaws:
            let both = act == .bothPaws, hit: Float = 0.07
            if t < hit {                                   // lift the paw
                let up = V3(25, 0, 32)
                p.squash = 0.07
                if both { p.lift = 9; p.fl = up + V3(4, 6, -6); p.fr = up + V3(4, -6, -6); p.chest.z += 6; p.head += V3(0, 0, 5) }
                else {
                    p.chest += V3(0, 0, 4); p.head += V3(-2, 0, 4)
                    if act == .leftPaw { p.fl = up + V3(0, 7, 0) } else { p.fr = up + V3(0, -7, 0) }
                }
            } else if t < 0.3 {                            // and slap it down on the pointer
                p.chest = V3(16, 0, 26); p.head = V3(28, 0, 45); p.headPitch = 0.05
                if both || act == .leftPaw { p.fl = V3(32, 4, 5) }
                if both || act == .rightPaw { p.fr = V3(32, -4, 5) }
                p.tailUp = 1.5; p.squash = both ? -0.12 : -0.07
            }
        case .meow:
            let k = smooth(t / 0.12) * (1 - smooth((t - 0.8) / 0.25))
            p.squash = 0.07 * k; p.headPitch = 0.24 + 0.3 * k; p.head.z += 3 * k; p.mouth = k; p.earBack = 0.35 * k
        case .purr:
            p.head.y = sin(time * 40) * 0.5; p.hip.y = -sin(time * 40) * 0.5; p.headPitch = 0.22
            let f = phase * 1
            p.fl += foot(f, 3, 4); p.hr += foot(f, 3, 4); p.fr += foot(f + 0.5, 3, 4); p.hl += foot(f + 0.5, 3, 4)
        default: break
        }

        // At rest, look towards the person at the screen, and keep the resting tail on the visible side.
        let look = wrapAngle(-.pi / 2 - heading)
        switch act {
        case .sit, .scratch, .howl, .yawn, .tantrum, .paw, .beg, .loading, .sleep: p.headYaw = max(-0.5, min(0.5, look)); p.tailSide *= viewSide; p.tailSideCurl *= viewSide
        case .idle: p.headYaw = max(-0.25, min(0.25, look))
        default: break
        }
        if act == .idle || act == .walk || act == .run || act == .sniff {
            let lean = push * 6, bend = max(-1, min(1, turnRate * 0.09))
            p.chest.x -= lean * 0.4; p.head.x -= lean; p.head.z -= abs(lean) * 0.3; p.hip.z -= max(0, -lean) * 0.6; p.earBack += max(0, push) * 0.5
            p.tailUp -= push * 0.12; p.tailSide -= bend * 0.8; p.tailSideCurl -= bend * 0.05
            p.headYaw += bend * 0.35; p.headRoll -= bend * 0.16; p.head.y += bend * 3; p.hip.y -= bend * 2
        }
        if [.idle, .sit, .walk, .loading, .play].contains(act) {
            if time > blinkAt { p.eyeOpen = 0 }
            if time > twitchAt { p.earBack += 0.3 }
        }
        if husky { dog(&p) }
        return p
    }

    /// How open a husky's mouth is: two barks, in time with voice-husky*.wav (0 and 0.36 s).
    static func bark(_ t: Float) -> Float {
        if t > 0, t < 0.24 { return sin(.pi * t / 0.24) }
        return t > 0.36 && t < 0.60 ? sin(.pi * (t - 0.36) / 0.24) : 0
    }
    /// The syllables of a husky's complaint, in time with tantrum.wav: when each starts, and how long it is.
    private static let words: [(at: Float, length: Float)] = [(0.35, 0.30), (0.70, 0.26), (1.0, 0.28), (1.35, 0.55), (2.0, 0.25), (2.3, 0.28), (2.65, 0.65)]
    static func talk(_ t: Float) -> Float { words.first { t > $0.at && t < $0.at + $0.length }.map { sin(.pi * (t - $0.at) / $0.length) } ?? 0 }
    /// Digging: strokes per second of each front paw, and when it stops.
    static let strokes: Float = 4.5, digFrom: Float = 0.12, digTo: Float = 1.3
    /// Everything a husky does its own way, on top of the pose every animal has.
    private func dog(_ p: inout Pose) {
        let glad = act == .meow || act == .purr || act == .play, q = viewSide, two: Float = 2 * .pi
        if act == .meow { let k = Animator.bark(t), more = k - p.mouth; p.head.z += 3 * more; p.headPitch += 0.3 * more; p.mouth = k }
        else if pants { let k = sin(time * 8); p.mouth = 0.30 + 0.10 * k; p.squash += 0.012 * k }
        let seated = [Act.sit, .scratch, .howl, .yawn, .paw, .beg].contains(act)
        if glad || seated || act == .idle || act == .wake || act == .walk {
            p.tailUp = 0.75; p.tailCurl = 0.42; p.tailSide = sin(time * (glad ? 9 : 4)) * (act == .walk ? 0.2 : 0.38); p.tailSideCurl = 0
        }
        if seated { p.tailUp = 0.45; p.tailCurl = 0.26; p.tailSide += 0.75 * q }      // beside the dog, not behind its back

        if lab {                // carries its tail straight out behind, and it is never quite still
            if glad || act == .idle || act == .wake || act == .walk { p.tailUp = glad ? 0.42 : 0.28; p.tailCurl = 0.05; p.tailSide = sin(time * (glad ? 13 : act == .walk ? 7 : 5)) * (glad ? 0.75 : 0.42); p.tailSideCurl = 0.10 * sin(time * (glad ? 13 : 5) - 0.9) }
            if act == .run { p.tailUp = 0.30 + 0.10 * cos(phase * two); p.tailCurl = 0.03 }
            if seated { p.tailUp = -0.05; p.tailCurl = 0.03; p.tailSide = 0.95 * q + 0.42 * sin(time * 8); p.tailSideCurl = 0.10 * sin(time * 8 - 0.9) }     // sweeps the floor
        }
        let rest = Pose()
        switch act {
        case .beg:   // sits up on its haunches and begs, paws dangling
            let k = smooth(t / 0.4) * (1 - smooth((t - 3.4) / 0.4)), b = sin(t * 9) * k, sway = sin(t * 3.1) * k
            p.hip = simd_mix(p.hip, V3(-6, 0, 18), V3(repeating: k)); p.chest = simd_mix(p.chest, V3(-3, 1.2 * sway, 46), V3(repeating: k)); p.head = simd_mix(p.head, V3(3, 2 * sway, 72), V3(repeating: k))
            p.fl = simd_mix(p.fl, V3(13, 7, 42 + 3 * b), V3(repeating: k)); p.fr = simd_mix(p.fr, V3(13, -7, 42 - 3 * b), V3(repeating: k))
            p.headPitch = 0.24 + 0.14 * k; p.headRoll = 0.20 * sway; p.earBack = 0.12 * k; p.mouth = 0.10 + 0.05 * b
        case .flop:        // flops down flat, hind legs straight out behind: the "sploot"
            let k = smooth(t / 0.45), b = sin(time * 2.2), on = V3(repeating: k)
            p = rest
            p.hip = simd_mix(rest.hip, V3(-16, 0, 12.5 + 0.4 * b), on); p.chest = simd_mix(rest.chest, V3(11, 0, 14 + 0.5 * b), on); p.head = simd_mix(rest.head, V3(27, 0, 25 + 0.7 * b), on)
            p.fl = simd_mix(rest.fl, V3(33, 9, 5), on); p.fr = simd_mix(rest.fr, V3(33, -9, 5), on); p.hl = simd_mix(rest.hl, V3(-37, 11, 5), on); p.hr = simd_mix(rest.hr, V3(-37, -11, 5), on)
            p.headPitch = 0.24 - 0.16 * k; p.headYaw = 0.25 * q * k; p.headRoll = 0.10 * q * k; p.mouth = 0.26 + 0.06 * sin(time * 8)
            p.tailBase = V3(-12, 0, mix(7, 0, k)); p.tailUp = 0.05; p.tailCurl = 0.03; p.tailSide = 0.55 * sin(time * 9); p.tailSideCurl = 0
        case .purr:             // petted: a dog does not purr or turn around, it stands still and wags its tail so hard that the hips go along
            let w = sin(time * 15), late = sin(time * 15 - 0.8)
            p.fl = rest.fl; p.fr = rest.fr; p.hl = rest.hl; p.hr = rest.hr
            p.hip.y = 5.5 * w; p.chest.y = -1.8 * w; p.head.y = -1.5 * w; p.headRoll = 0.07 * w; p.headPitch = 0.30; p.earBack = 0.35; p.tailSide = 0.95 * late; p.tailUp = lab ? 0.40 : 0.7; if lab { p.hip.y *= 1.35; p.chest.y *= 1.6 }
        case .howl:             // nose to the sky, ears laid back, and one long note
            let k = smooth(t / 0.4) * (1 - smooth((t - 3.4) / 0.4)), sing = k * sin(t * 24)
            p.head.x -= 6 * k; p.head.z += 1.5 * k + 0.3 * sing; p.chest.z += 1.5 * k; p.headPitch += 0.95 * k; p.headYaw *= 1 - 0.3 * k
            p.earBack = 0.75 * k; p.mouth = 0.62 * k + 0.05 * sing; p.squash += 0.03 * k; p.tailSideCurl = 0
        case .dig:              // front end down, one paw after the other, tail in the air
            let s = Animator.strokes, on = smooth((t - Animator.digFrom) / 0.1) * (1 - smooth((t - Animator.digTo) / 0.15)), beat = sin(t * s * 2 * two) * on
            p.hip = V3(-15, 0, 36 + 0.8 * beat); p.chest = V3(10, 0, 27 + beat); p.head = V3(21, 0, 47 + 1.6 * beat)
            p.headPitch = -0.22; p.headRoll = 0.06 * sin(t * s * two) * on; p.earBack = 0.25; p.mouth = 0.22
            func paw(_ x: Float, _ y: Float) -> V3 {
                let c = frac(x), back = smooth(c / 0.5), up: Float = c > 0.5 ? sin((c - 0.5) * two) : 0
                let forward: Float = c < 0.5 ? 42 - 20 * back : 22 + 20 * smooth((c - 0.5) * 2)
                return simd_mix(V3(30, y, 5), V3(forward, y, 5 + 17 * up), V3(repeating: on))
            }
            p.fl = paw(t * s, 6); p.fr = paw(t * s + 0.5, -6)
            p.tailUp = lab ? 0.75 : 1; p.tailCurl = lab ? 0.04 : 0.35; p.tailSide = 0.5 * sin(time * 14)
        case .sniff:            // follows a trail
            let nose = sin(time * 34), sway = sin(time * 2.1)
            p.hip.z += 1; p.chest.z -= 7; p.chest.x += 2; p.head = V3(p.head.x + 9, 5 * sway, 33 + 0.6 * nose)
            p.headPitch = -0.55 + 0.03 * nose; p.headYaw = 0.22 * sway; p.earBack = -0.08; p.mouth = 0
            p.tailUp = lab ? 0.42 : 0.8; p.tailCurl = lab ? 0.03 : 0.38; p.tailSide = 0.35 * sin(time * 6)
        case .yawn:             // leans back, opens wide, curls up at the end and licks its lips
            let k = smooth((t - 0.15) / 0.55) * (1 - smooth((t - 1.35) / 0.3)), lick: Float = t > 1.6 ? max(0, sin((t - 1.6) * 5 * .pi)) : 0
            p.head.x -= 3 * k; p.head.z += 2.5 * k; p.chest.z += 1.5 * k; p.headPitch += 0.42 * k; p.headRoll = 0.12 * k * q; p.headYaw *= 1 - 0.35 * k
            p.earBack = 0.9 * k; p.squash += 0.05 * k; p.mouth = 0.95 * k + 0.12 * lick; p.mouth += 0.03 * k * sin(t * 40)
        case .tantrum:          // sits up and tells you off, stamping its feet, then turns its nose away
            let say = Animator.talk(t), on = smooth((t - 0.2) / 0.2) * (1 - smooth((t - 3.3) / 0.2)), off = smooth((t - 3.3) / 0.25)
            let side = sin((t - 0.35) * two * 1.5) * on, w = sin((t - 0.2) * two * 2.9), left = max(0, w) * on, right = max(0, -w) * on
            p.mouth = 0.9 * say; p.head.x -= 4 * say; p.head.y += 4 * side; p.head.z += 3.5 * say - 2 * on
            p.headPitch = 0.12 + 0.62 * say * on + 0.3 * off; p.headRoll = 0.24 * side; p.headYaw += 0.22 * side - 0.75 * q * off; p.earBack = 0.8 * on + 0.3 * off
            p.fl.z += 15 * left; p.fr.z += 15 * right; p.fl.x += 5 * left; p.fr.x += 5 * right; p.chest.z += 1.6 * abs(w) * on; p.squash += 0.05 * say
            p.tailUp = 0.45; p.tailCurl = 0.26; p.tailSideCurl = 0; p.tailSide = (0.75 + 0.45 * on * sin(t * 17)) * q
        case .sleep where t > Animator.dreamsAfter:     // on its side, running after something
            let k = dream, b = sin(time * 1.6), w = time * 15
            let s0 = k * sin(w), c0 = k * cos(w), s1 = k * sin(w + 1), c1 = k * cos(w + 1)
            p = rest; p.rollX = 1.42 * q; p.lift = -16; p.hip = V3(-15, 0, 30); p.chest = V3(12, 0, 30); p.head = V3(34, 0, 33)
            p.hipR = 15 + 0.6 * b; p.chestR = 14.5 + 0.6 * b; p.headPitch = -0.62; p.headYaw = 0.12 * k * sin(w * 0.5)
            p.fl = V3(21 + 7 * s0, 7, 7 + 3 * c0); p.fr = V3(17 - 7 * s0, -7, 9 - 3 * c0)
            p.hl = V3(-22 - 6 * s1, 7, 7 + 3 * c1); p.hr = V3(-17 + 6 * s1, -7, 9 - 3 * c1)
            p.mouth = 0.14 * k * max(0, sin(w * 0.7)); p.earBack = 0.2 + 0.35 * k * max(0, sin(w * 0.6))
            p.tailUp = 0.05; p.tailCurl = 0.05; p.tailSide = 0.25 * q + 0.15 * k * sin(w * 0.8); p.tailWave = 0
        case .roll:             // over its back like a log, and then it plays dead with its paws in the air
            let up = max(0, -cos(rollAngle)), paw = 14 - 15 * up, limp = dead ? sin(time * 2.2) * 0.5 : sin(t * 14) * 1.5
            p = rest; p.rollX = rollAngle; p.lift = -8; p.hip = V3(-14, 0, 23); p.chest = V3(12, 0, 23); p.head = V3(32, 0, 25 + 5 * up)
            p.headPitch = -0.15 - 0.55 * up; p.headYaw = 0.35 * q * up; p.earBack = 0.3; p.mouth = dead ? 0.35 : 0.25
            p.fl = V3(17 + limp, 8, paw); p.fr = V3(14 - limp, -8, paw + 2 * up); p.hl = V3(-20 - limp, 8, paw); p.hr = V3(-16 + limp, -8, paw + 2 * up)
            p.tailBase = V3(-12, 0, 0); p.tailUp = 0; p.tailCurl = 0.05; p.tailSide = 0.3 * q; p.tailWave = 0
        default: break
        }
        if reach {              // the same as picking up its toy, see Toys
            p.hip = V3(-13, 0, 35); p.chest = V3(18, 0, 26); p.head = V3(40, 0, 36); p.headPitch = -0.62; p.headYaw = 0; p.headRoll = 0; p.mouth = carry ? 0.45 : 0.95
            p.fl = V3(24, 7, 5); p.fr = V3(19, -7, 5); p.hl = rest.hl; p.hr = rest.hr
        } else if carry { p.mouth = 0.45; p.headPitch = max(p.headPitch, 0.1); p.earBack = min(p.earBack, 0.2) }

        let now = trickAt
        switch now.trick {
        case .none: break
        case .tilt:             // "what is that?": first one way, then the other
            p.headRoll = (now.at < now.length * 0.5 ? 0.5 : -0.5) * q; p.head.y -= p.headRoll * 5; p.headPitch += 0.08; p.earBack = -0.12
        case .paw:              // "shake hands": lifts the paw nearest to you, holds it out, and lets you shake it
            let k = smooth(now.at / 0.35) * (1 - smooth((now.at - now.length + 0.35) / 0.35)), up = sin(now.at * 8) * k, to = V3(repeating: k)
            if q > 0 { p.fl = simd_mix(p.fl, V3(29, 13, 33 + 4 * up), to) } else { p.fr = simd_mix(p.fr, V3(29, -13, 33 + 4 * up), to) }
            p.chest.y -= 2.5 * q * k; p.head.y -= 2 * q * k; p.headRoll = 0.16 * q * k; p.headPitch += 0.05 * k; p.earBack = -0.05 * k; p.mouth = 0.22
        case .scratch:          // the hind leg nearest to you goes for the ear
            // Leans on the other haunch with both front paws planted wide, and brings the ear down to the paw. The knee sticks out, see leg() in the rig.
            let beat = sin(now.at * 30)
            p.hip = V3(-9, q * -4, 16); p.chest = V3(6, q * -5, 33 + 0.4 * beat); p.head = V3(13, -q, 54 + 0.6 * beat)
            p.headRoll = 0.03 * beat - 0.62 * q; p.headYaw += 0.10 * q; p.headPitch = 0.16; p.earBack = 0.30 + 0.18 * beat; p.mouth = 0.18
            p.fl = V3(17, q > 0 ? 4 : 10, 5); p.fr = V3(17, q > 0 ? -10 : -4, 5)
            let paw = p.head + V3(4.5 * beat - 8, q * 19, 6 * beat - 6)
            if q > 0 { p.hl = paw } else { p.hr = paw }
            p.tailUp = -0.05; p.tailCurl = 0.05; p.tailSide = 0.06 * beat - 1.25 * q
        case .shake:            // from the nose to the tail, each part a little later
            let k = sin(.pi * clamp01(now.at / now.length)), w = now.at * 30, first = k * sin(w)
            p.headRoll = 0.75 * first; p.head.y += 3 * first; p.chest.y += 3 * k * sin(w - 0.9); p.hip.y += 3 * k * sin(w - 1.8)
            p.earBack = 0.35 + 0.35 * first; p.tailSide = 0.8 * k * sin(w - 2.6)
        }
    }

    private func walk(_ p: inout Pose) {
        let a: Float = 11, w = phase * 2 * .pi
        p.fl += foot(phase, a, 8); p.hr += foot(phase + 0.08, a, 7); p.fr += foot(phase + 0.5, a, 8); p.hl += foot(phase + 0.58, a, 7)
        let bob = sin(w * 2) * 1.6
        p.hip.z += bob; p.chest.z -= bob * 0.6; p.head.z -= bob * 0.5; p.head.x += sin(w * 2 + 0.6) * 0.9
        p.hip.y = sin(w) * 1.2; p.chest.y = -sin(w) * 1
        p.tailUp = 0.95 + sin(w * 2) * 0.07; p.tailSide = sin(w) * 0.32; p.tailCurl = 0.15; p.tailWave = 0.14; p.squash = sin(w * 2 + 0.5) * 0.022; p.headRoll = sin(w) * 0.045
    }
    private func run(_ p: inout Pose) {
        let w = phase * 2 * .pi, s = sin(w), c = cos(w)
        p.hip = V3(-18 - s * 4, 0, 29 + c * 4); p.chest = V3(12 + s * 4, 0, 30 - c * 3); p.head = V3(27 + s * 3, 0, 50 - c * 2.5)
        p.lift = max(0, s) * 7
        p.fl = V3(14 + s * 20, 6, 5 + max(0, c) * 9); p.fr = V3(14 + sin(w - 0.5) * 20, -6, 5 + max(0, cos(w - 0.5)) * 9)
        p.hl = V3(-17 - s * 19, 6.5, 5 + max(0, -c) * 7); p.hr = V3(-17 - sin(w - 0.4) * 19, -6.5, 5 + max(0, -cos(w - 0.4)) * 7)
        p.squash = s * 0.05; p.tailUp = 0.6 + c * 0.2; p.tailCurl = 0.07 + s * 0.05; p.tailWave = 0.16; p.earBack = 0.35; p.hipR = 13.5; p.chestR = 12.5
    }
    private func sit(_ p: inout Pose) {
        let b = sin(time * 2.1)
        p.hip = V3(-8, 0, 17); p.chest = V3(4, 0, 38 + b * 0.5); p.head = V3(9, 0, 63 + b * 0.8); p.hipR = 18.5 + b * 0.2; p.chestR = 14.5
        p.fl = V3(12, 5, 5); p.fr = V3(12, -5, 5); p.hl = V3(5, 11, 5); p.hr = V3(5, -11, 5)
        p.tailBase = V3(-13, 0, -10); p.tailUp = -0.1; p.tailCurl = 0.07 + max(0, sin(time * 1.3)) * 0.09
        p.tailSide = 0.85 + sin(time * 0.9) * 0.12; p.tailSideCurl = 0.25 + sin(time * 0.9 - 0.8) * 0.07; p.tailWave = 0
    }
    private func loaf(_ p: inout Pose) {
        let b = sin(time * 1.6)
        p.hip = V3(-12, 0, 15 + b * 0.5); p.chest = V3(6, 0, 14); p.head = V3(17, 3, 20 + b * 0.5); p.hipR = 16 + b * 0.5; p.chestR = 14
        p.fl = V3(14, 7, 5); p.fr = V3(14, -7, 5); p.hl = V3(-6, 11, 5); p.hr = V3(-6, -11, 5)
        p.headPitch = 0.1; p.headRoll = 0.13; p.tailBase = V3(-13, 0, -9); p.tailUp = 0; p.tailCurl = 0; p.tailSide = 1; p.tailSideCurl = 0.42; p.tailWave = 0
    }
    private func bow(_ p: inout Pose) {
        p.hip = V3(-14, 0, 37); p.chest = V3(15, 0, 19); p.head = V3(24, 0, 34); p.headPitch = 0.2
        p.fl = V3(35, 6, 5); p.fr = V3(35, -6, 5); p.tailUp = 1.2; p.tailCurl = 0.1
    }
}
