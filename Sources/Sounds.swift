import AVFoundation
import QuartzCore

/// Short sounds for what the cat does. The files are made by promo/sound.py.
final class Sounds {
    static let shared = Sounds()
    static let names: [String] = {
        let voices = Animal.allCases.map { "voice-\($0.rawValue)" } + ["voice-cat2"]
        return ["tap", "tap2", "roll", "purr", "fall"] + voices + (husky + lab) + ["howl", "dig", "yawn", "tantrum"]
    }()
    private static let husky = ["voice-husky1", "voice-husky2", "voice-husky3"]     // real dogs, see Sounds/CREDITS.md

    private static let lab = ["voice-lab1", "voice-lab2", "voice-lab3"]

    static func name(_ a: Act, _ animal: Animal) -> String? {
        switch a {
        case .leftPaw, .bothPaws: return "tap"
        case .rightPaw: return "tap2"
        case .roll, .purr, .fall, .howl, .dig, .yawn, .tantrum: return a.rawValue
        case .meow: return "voice-\(animal.rawValue)"
        default: return nil
        }
    }

    private let queue = DispatchQueue(label: "sounds", qos: .userInteractive)   // waking the speakers must never stall the cat
    private var players: [String: [AVAudioPlayer]] = [:]
    private var lastBark = 0, lastLab = 0, spoke: CFTimeInterval = 0

    func play(_ a: Act, _ animal: Animal, volume: Double, husky: Bool = false, lab: Bool = false) {
        guard let n = Self.name(a, animal), !(husky && a == .purr) else { return }
        queue.async {
            var file = n
            if a == .meow {        // several voices, so holding a volume key is watched here
                let now = CACurrentMediaTime(); if now - self.spoke < (husky ? 0.75 : 0.45) { return }
                self.spoke = now
                if lab { self.lastLab = (self.lastLab + Int.random(in: 1..<Self.lab.count)) % Self.lab.count; file = Self.lab[self.lastLab] }
                else if husky { self.lastBark = (self.lastBark + Int.random(in: 1..<Self.husky.count)) % Self.husky.count; file = Self.husky[self.lastBark] }      // at random, but never the same bark twice in a row
                else if animal == .cat, Bool.random() { file = "voice-cat2" }       // two meows, at random
            }
            _ = self.start(file, Float(volume))
        }
    }
    /// For the tests: loads and plays every sound silently, and returns the ones that failed.
    func broken() -> [String] { queue.sync { Self.names.filter { !start($0, 0) } } }

    private func start(_ n: String, _ volume: Float) -> Bool {
        if players[n] == nil {
            guard let u = Bundle.main.url(forResource: n, withExtension: "wav", subdirectory: "Sounds") else { return false }
            players[n] = (0..<(n.hasPrefix("tap") ? 4 : 1)).compactMap { _ in try? AVAudioPlayer(contentsOf: u) }
        }
        guard let l = players[n], let p = l.first(where: { !$0.isPlaying }) ?? l.first else { return false }
        if p.isPlaying { if l.count == 1, p.currentTime < 0.45 { return true }; p.currentTime = 0 }   // holding a volume key must not stutter
        p.volume = volume
        return p.play()
    }
}
