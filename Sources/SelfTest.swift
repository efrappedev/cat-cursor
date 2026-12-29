import AppKit
import QuartzCore
import SwiftUI
import simd

/// Tests that use a scripted mouse, so the real pointer is never moved.
enum SelfTest {
    /// Runs the follower without any window and checks each reaction.
    static func logic() -> Bool {
        _ = NSApplication.shared; setvbuf(stdout, nil, _IOLBF, 0)        // if a check crashes, the ones before it are still printed
        var ok = true
        func check(_ n: String, _ b: Bool, _ note: String = "") { print(b ? "PASS" : "FAIL", n, note); ok = ok && b }
        func run(_ secs: Double, _ f: Follower, _ g: (Double, Int) -> MouseSample) -> Set<Act> { var s = Set<Act>(); for i in 0..<Int(secs * 60) { f.step(1 / 60, g(Double(i) / 60, i)); s.insert(f.anim.act) }; return s }
        func at(_ x: CGFloat, _ y: CGFloat) -> MouseSample { var m = MouseSample(); m.p = CGPoint(x: x, y: y); return m }
        func fresh() -> Follower { let f = Follower(); f.size = 0.72; f.jump(to: CGPoint(x: 500, y: 500)); _ = run(1.5, f) { _, _ in at(500, 500) }; return f }

        var f = fresh(); check("settles to idle", f.anim.act == .idle, f.anim.act.rawValue)
        let paw = projectGround(cos(f.anim.heading) * 33, sin(f.anim.heading) * 33)
        check("paws rest on the pointer", hypot(f.pos.x + CGFloat(paw.x) * 0.72 - 500, f.pos.y + CGFloat(paw.y) * 0.72 - 501) < 2)
        for (n, x, y) in [("right", 900.0, 500.0), ("left", 100, 500), ("up", 500, 900), ("down", 500, 100)] {
            f = fresh(); let s = run(0.6, f) { _, _ in at(x, y) }
            check("runs \(n)", s.contains(.run)); check("catches up \(n)", hypot(f.pos.x - x, f.pos.y - y) < 45, "gap \(Int(f.gap))")
        }
        for (n, a) in [("right", Float(0)), ("left", .pi), ("up", .pi / 2), ("down", -.pi / 2)] { for v in [60.0, 150, 400] {
            f = fresh(); _ = run(1, f) { t, _ in at(500 + CGFloat(cos(a)) * v * t, 500 + CGFloat(sin(a)) * v * t) }
            check("faces \(n) when going \(n) at \(Int(v))", abs(wrapAngle(f.anim.heading - a)) < 0.3, "\(f.anim.heading)")
        } }
        f = fresh(); var worst: Float = 0; _ = run(20, f) { t, i in   // frantic use: the springs must never fly apart
            var m = at(500 + 380 * CGFloat(sin(t * 3.1) * cos(t * 1.7)), 500 + 300 * CGFloat(sin(t * 2.3))); m.leftClicks = i % 47 == 0 ? 1 : 0; m.scroll = i % 200 < 30 ? 6 : 0
            let p = f.anim.pose; worst = max(worst, simd_length(p.head), simd_length(p.hip), simd_length(p.chest), simd_length(p.fl)); if worst.isNaN { worst = 999 }; return m }
        check("body holds together", worst < 95, "\(worst)")
        f = fresh(); for _ in 0..<40 { var m = at(900, 500); m.leftClicks = 1; f.step(0.5, m) }
        check("survives a slow computer", simd_length(f.anim.pose.head) < 95)
        f = fresh(); check("slow move walks", run(1, f) { t, _ in at(500 + 90 * t, 500) }.contains(.walk))
        f = fresh(); check("left click", run(0.1, f) { _, i in var m = at(500, 500); m.leftClicks = i == 2 ? 1 : 0; return m }.contains(.leftPaw))
        f = fresh(); check("right click", run(0.1, f) { _, i in var m = at(500, 500); m.rightClicks = i == 2 ? 1 : 0; return m }.contains(.rightPaw))
        f = fresh(); check("middle click", run(0.1, f) { _, i in var m = at(500, 500); m.otherClicks = i == 2 ? 1 : 0; return m }.contains(.bothPaws))
        f = fresh(); check("drag", run(0.5, f) { t, i in var m = at(500 + 100 * t, 500); m.left = true; m.leftClicks = i == 0 ? 1 : 0; return m }.contains(.drag))
        _ = run(1, f) { _, _ in at(550, 500) }; check("drag ends", f.anim.act == .idle, f.anim.act.rawValue)
        f = fresh(); check("scroll rolls", run(0.4, f) { _, _ in var m = at(500, 500); m.scroll = 4; return m }.contains(.roll))
        _ = run(1, f) { _, _ in at(500, 500) }; check("roll ends", f.anim.act == .idle, f.anim.act.rawValue)
        f = fresh(); check("volume talks", run(0.1, f) { _, i in var m = at(500, 500); m.volume = i == 1 ? 0.5 : nil; return m }.contains(.meow))
        f = fresh(); check("busy waits", run(0.2, f) { _, _ in var m = at(500, 500); m.busy = true; return m }.contains(.loading))
        f = fresh(); var s = run(1.6, f) { t, _ in at(500 + 35 * CGFloat(sin(t * 2 * .pi * 3)), 500) }; check("gentle shake purrs", s.contains(.purr) && !s.contains(.fall))
        f = fresh(); s = run(1.6, f) { t, _ in at(500 + 150 * CGFloat(sin(t * 2 * .pi * 4)), 500) }; check("hard shake falls", s.contains(.fall) && !s.contains(.purr))
        for (n, wide, fast, a) in [("spinning", 150.0, 4.0, Act.fall), ("purring", 35.0, 3.0, Act.purr)] {
            f = fresh()
            for i in 0..<200 where f.anim.act != a { f.step(1 / 60.0, at(500 + CGFloat(wide * sin(Double(i) / 60 * 2 * .pi * fast)), 500)) }
            var stalls = 0, busy = 0, far: CGFloat = 0
            for i in 0..<100 {
                let q = Double(i) / 60 * 2.2, p = f.pos
                f.step(1 / 60.0, at(500 + CGFloat(400 * sin(q)), 900 - CGFloat(400 * cos(q))))
                if f.anim.act == a { busy += 1 }
                if i > 30 { far = max(far, f.gap); if hypot(f.pos.x - p.x, f.pos.y - p.y) < 2 { stalls += 1 } }
            }
            check("glides along while \(n)", stalls == 0 && busy == 100 && far < 260)
        }
        f = fresh(); s = run(60, f) { _, _ in at(500, 500) }; check("sits, then sleeps", s.contains(.sit) && f.anim.act == .sleep)
        check("wakes", run(0.3, f) { _, _ in at(530, 500) }.contains(.wake))
        f = fresh(); f.allowSleep = false; check("no nap when off", !run(60, f) { _, _ in at(500, 500) }.contains(.sleep))
        func left(_ toy: Plaything) -> Follower { let f = fresh(); f.toy = toy; return f }
        f = left(.yarn); check("does not play too soon", !run(8, f) { _, _ in at(500, 500) }.contains(.play)); s = run(40, f) { _, _ in at(500, 500) }
        check("plays when left alone, with breaks", s.contains(.play) && s.contains(.sit) && !s.contains(.sleep)); _ = run(40, f) { _, _ in at(500, 500) }; check("sleeps after playing", f.anim.act == .sleep)
        f = left(.fish); check("plays nothing while you type", !run(60, f) { _, i in var m = at(500, 500); m.typed = i % 60 == 0; return m }.contains(.play))
        for toy in Plaything.real + Plaything.dogs {
            f = left(toy); f.anim.husky = Plaything.dogs.contains(toy); _ = run(18, f) { _, _ in at(500, 500) }; check("plays with \(toy.rawValue)", f.anim.act == .play && f.anim.toy == toy && f.anim.toyShow > 0.95)
            var jump: Float = 0, body: Float = 0, was = toy.spot(0).p; for i in 1..<3000 { let p = toy.spot(Float(i) / 120).p; jump = max(jump, simd_length(p - was)); was = p }
            let a = Animator(); a.husky = Plaything.dogs.contains(toy); a.toys = toy; a.play(.play); for _ in 0..<1500 { a.step(1 / 60); body = max(body, simd_length(a.pose.head), simd_length(a.pose.fl), simd_length(a.pose.hl)) }
            check("\(toy.rawValue) moves smoothly", jump < 5 && body < 95, "\(jump) \(body)")
            _ = run(0.1, f) { _, _ in at(560, 500) }; check("drops the \(toy.rawValue) when the mouse moves", f.anim.act != .play); _ = run(0.4, f) { _, _ in at(560, 500) }; check("and it is gone", f.anim.toyShow < 0.02)
        }
        f = left(.none); check("no toy, no play", !run(39, f) { _, _ in at(500, 500) }.contains(.play)); f = left(.any); _ = run(18, f) { _, _ in at(500, 500) }; check("surprise picks a real toy", Plaything.real.contains(f.anim.toy) && f.anim.act == .play)
        func cues(_ secs: Double, _ g: (Double, Int) -> MouseSample) -> [Act] { let f = fresh(); var l: [Act] = []; for i in 0..<Int(secs * 60) { f.step(1 / 60, g(Double(i) / 60, i)); if let c = f.cue { l.append(c) } }; return l }
        check("one sound per click", cues(1) { _, i in var m = at(500, 500); m.leftClicks = i == 2 ? 1 : 0; return m } == [.leftPaw])
        check("one sound per scroll", cues(1) { _, _ in var m = at(500, 500); m.scroll = 4; return m } == [.roll])
        check("one sound per volume change", cues(1) { _, i in var m = at(500, 500); m.volume = i == 1 ? 0.5 : nil; return m } == [.meow])
        check("hard shake sounds once", cues(1.6) { t, _ in at(500 + 150 * CGFloat(sin(t * 2 * .pi * 4)), 500) } == [.fall])
        check("moving and resting are silent", cues(60) { t, _ in at(500 + min(400, 300 * t), 500) }.isEmpty)
        let broken = Sounds.shared.broken(); check("every sound file plays", broken.isEmpty, broken.joined(separator: " "))
        for _ in 0..<200 { let r = Style.random(); if (try? JSONDecoder().decode(Style.self, from: JSONEncoder().encode(r))) != r { check("style round trip", false) } }
        f = fresh(); _ = run(0.6, f) { _, _ in at(900, 500) }; _ = run(1.5, f) { _, _ in at(900, 500) }
        check("turns back to face you", abs(wrapAngle(f.anim.heading + 0.8)) < 0.1, "\(f.anim.heading)")
        if ProcessInfo.processInfo.environment["CATCURSOR_DIR"] != nil {
            let q = Model(), was = (q.sounds, q.soundVolume); q.sounds = false; q.soundVolume = 0.3
            check("sound settings are remembered", { let r = Model(); return !r.sounds && r.soundVolume == 0.3 }()); (q.sounds, q.soundVolume) = was
            let a = Model(); a.selected = "marmalade"; a.edit { $0.fur = "3366FF" }; a.edit { $0.name = "Blue" }
            check("editing a built-in makes one copy", a.custom.count == 1 && a.current.name == "Blue" && Style.builtins[1].fur == "F08C2E")
            a.save(); let b = Model(); check("custom style survives a restart", b.custom == a.custom && b.current == a.current)
            b.remove(b.current); check("delete falls back to Midnight", b.custom.isEmpty && b.current.id == "midnight")
        }
        if let en = Lang.english {     // only inside the finished app, where the language files are
            let ids = Lang.all.filter { $0.file == nil }.map(\.id); check("ships five languages", Set(ids).isSuperset(of: ["en", "zh-Hans", "fr", "ja", "es"]), "\(ids)")
            for l in Lang.all where l.file == nil && l.id != "en" { let gone = en.texts.keys.filter { Language.base($0) == $0 && l.texts[$0] == nil }; check("\(l.name) is complete", gone.isEmpty, gone.joined(separator: " ")) }
            var missing: [String] = []; func need(_ k: String) { if en.texts[k] == nil { missing.append(k) } }
            Act.allCases.forEach { need("move.\($0.rawValue)") }; Plaything.allCases.forEach { need("toy.\($0.rawValue)") }; Animal.allCases.forEach { need("animal.\($0.rawValue)") }; Pattern.allCases.forEach { need("pattern.\($0)") }; Accessory.allCases.forEach { need("wear.\($0.rawValue)") }; Power.allCases.forEach { need("power.\($0.rawValue)") }; Style.builtins.forEach { need("style.\($0.id)") }
            check("every move and style has a text", missing.isEmpty, missing.joined(separator: " "))
            Lang.use("en"); check("English stays as it was", Style.builtins.allSatisfy { $0.title == $0.name && $0.says == $0.word } && Animal.cat.label == "Cat" && L("menu.off") == "Turn Off" && L("cursor.login") == "Open when I log in")
            func finds(_ w: [String]) -> String? { Lang.match(w)?.id }
            check("follows the computer", finds(["fr-CA"]) == "fr" && finds(["zh-CN"]) == "zh-Hans" && finds(["zh-Hans-SG"]) == "zh-Hans" && finds(["es_MX"]) == "es" && finds(["ja"]) == "ja" && finds(["xx", "ja-JP"]) == "ja" && finds(["en-GB", "fr"]) == "en")
            check("Traditional Chinese readers don't get Simplified", finds(["zh-Hant-TW"]) == nil && finds(["zh-HK"]) == nil)
            Lang.use("fr"); var mine = Style.builtins[8]; let shown = mine.title; mine.id = "X"; mine.name = "Bear"; mine.word = "Hello"
            check("built-in styles are translated, own names and words are not", shown == "Ours" && mine.title == "Bear" && mine.says == "Hello" && Style.builtins[8].says == "GROAR !")
            check("a copy of a copy keeps its name", Model.copyName("Ours") == "Ours à moi" && Model.copyName("Ours à moi") == "Ours à moi")
            check("fills in words", L("delete.ask", ["name": "{name} $1"]) == "Supprimer « {name} $1 » ?")
            func read(_ s: String) -> Language? { try? Language(Data(s.utf8), id: "t", english: en.texts) }
            let bits = read(#"{"language":"Test","code":"xx","texts":{"tab.style":"Look","delete.ask":"Gone?","nonsense":"x","tab.cursor":5,"edit.nose":" ","menu.off.mac":"Uit"}}"#)
            check("keeps only the good lines of a file", bits?.texts == ["tab.style": "Look", "menu.off.mac": "Uit"], "\(bits?.texts ?? [:])")
            check("refuses broken files", read("{") == nil && read("[]") == nil && read(#"{"texts":{"tab.style":"x"}}"#) == nil && read(#"{"language":"A","texts":{}}"#) == nil)
            check("the file to translate opens again", read(Lang.template())?.texts.count == en.texts.count && Lang.template().contains("My language"))
            if ProcessInfo.processInfo.environment["CATCURSOR_DIR"] != nil {
                let u = Store.folder.appendingPathComponent("in.json"); try? #"{"language":"Nederlands","code":"nl","author":"../../An na","texts":{"tab.style":"Stijl"}}"#.write(to: u, atomically: true, encoding: .utf8)
                let l = try? Lang.add(u), m = Model(); m.language = l?.id ?? ""
                check("somebody's own language works", L("tab.style") == "Stijl" && L("tab.cursor") == "Cursor" && finds(["nl-BE"]) == l?.id, l?.id ?? "")
                check("its file stays in its folder", l?.file?.deletingLastPathComponent().resolvingSymlinksInPath().path == Lang.folder.resolvingSymlinksInPath().path)
                check("the language is remembered", { _ = Model(); return Lang.now?.id == l?.id }()); let had = Lang.all.count; _ = try? Lang.add(u); check("adding it again replaces it", Lang.all.count == had)
                try? FileManager.default.removeItem(at: Lang.folder); m.language = ""
                check("yarn is the first design", m.look == .yarn); m.look = .parts; check("the chosen design is remembered", Model().look == .parts); m.look = .yarn
                check("a mouse wheel moves the row sideways", Slider.shift(dx: 0, dy: -2, precise: false) == 48 && Slider.shift(dx: 0, dy: 5, precise: true) == -5 && Slider.shift(dx: 9, dy: 2, precise: true) == 0)
                check("the row stops at its ends", Slider.clamp(-5, 100) == 0 && Slider.clamp(150, 100) == 100 && Slider.clamp(5, -20) == 0)
                do {       // a real row in a window nobody sees
                    let sl = Slider(), w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 60), styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false
                    w.contentView = NSHostingView(rootView: ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 0) { ForEach(0..<20) { _ in Color.red.frame(width: 50, height: 50) } }.slides(sl) }.frame(width: 300))
                    func wait(_ s: Double) { RunLoop.main.run(until: Date() + s) }
                    wait(0.3); check("a row starts with more on the right only", !sl.before && sl.after)
                    sl.page(1); wait(0.5); check("an arrow moves the row", sl.before && sl.after)
                    for _ in 0..<5 { sl.page(1) }; wait(0.5); check("the arrow stays a moment at the end", sl.after); wait(0.6); check("quick clicks reach the end", sl.before && !sl.after)
                    sl.show(0, of: 20, pitch: 50); wait(0.5); check("choosing the first shows the start", !sl.before && sl.after)
                    sl.page(1); wait(0.5); check("the arrows still work after choosing", sl.before); sl.show(19, of: 20, pitch: 50); wait(1); check("choosing the last shows the end", sl.before && !sl.after)
                    check("the wheel is used by the row", sl.turn(dx: 0, dy: 3, precise: false)); wait(0.1); check("the wheel brings it back", sl.before && sl.after)
                    _ = sl.turn(dx: 0, dy: 999, precise: false); wait(0.1); check("and to the start", !sl.before && sl.after); w.contentView = nil
                }
                var gone = 0; let bar = NSStatusBar.system.statusItem(withLength: 24); var p: MenuPanel? = bar.button.map { MenuPanel(CatMenu(model: m, yarnOut: false, throwYarn: {}, customize: {}, quit: {}), under: $0) { gone += 1 } }
                let z = p?.frame.size ?? .zero; check("the menu has a size and can take keys", z.width == 336 && z.height > 400 && z.height < 620 && p?.canBecomeKey == true, "\(z)")
                check("the menu keeps its size wherever the icon is", [100, 100.25, 100.5, 100.75].allSatisfy { NSPanel(contentRect: MenuPanel.whole(CGRect(x: $0, y: $0, width: 336, height: 476)), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false).frame.size == CGSize(width: 336, height: 476) })
                p?.close(); p?.close(); check("the menu closes once", gone == 1, "\(gone)"); p = nil; NSStatusBar.system.removeStatusItem(bar)
            }
            Lang.use("en")
        }
        dogs({ check($0, $1, $2) }, run, at, fresh)
        // Heroes
        check("six heroes", Style.builtins.filter { $0.power != .none }.count == 6)
        let old = #"{"pattern":1,"name":"Old","accent":"E5B437","accessory":"collar","fluff":1,"outline":"FAFAF7","ears":1,"word":"MEOW!","head":1,"emoji":"🐸","pupil":"15181C","eye":"F2D24B","accessoryColor":"D8392F","animal":"cat","eyeSize":1,"outlineWidth":1,"fur2":"59626F","pupilSize":0.8,"inner":"C8A3A6","nose":true,"chub":1,"tail":1,"id":"OLD","fur":"8E97A3"}"#
        check("styles saved before heroes still open", (try? JSONDecoder().decode(Style.self, from: Data(old.utf8)))?.power == Power.none)
        for s in Style.builtins {
            let p = Powers(), hero = s.power != .none; f = fresh(); var most = 0, slow = 0.0
            func go(_ secs: Double, _ g: (Double, Int) -> MouseSample) { for i in 0..<Int(secs * 60) { f.step(1 / 60, g(Double(i) / 60, i)); let t = CACurrentMediaTime(); p.step(1 / 60, s.power, style: s, feet: f.pos, k: 0.72, act: f.anim.act, cue: f.cue, paw: f.pos); most = max(most, p.sparks(s, k: 0.72).count); slow = max(slow, CACurrentMediaTime() - t) } }
            go(3) { t, _ in at(500 + 700 * sin(t * 4), 500 + 300 * cos(t * 5)) }; let trail = most
            most = 0; go(3) { _, _ in at(500, 500) }; most = 0; go(0.4) { _, i in var m = at(500, 500); m.leftClicks = i == 2 ? 1 : 0; return m }
            check("\(s.name): trail and tap", hero ? trail > 15 && most > 3 : trail == 0 && most == 0, "trail \(trail), tap \(most), slowest \(String(format: "%.2f", slow * 1000)) ms")
            go(45) { _, _ in at(500, 500) }; check("\(s.name): nothing left while asleep", p.empty)
            _ = trail
        }
        return ok
    }

    /// Everything only a husky does, and that nobody else does it.
    private static func dogs(_ report: @escaping (String, Bool, String) -> Void, _ run: @escaping (Double, Follower, (Double, Int) -> MouseSample) -> Set<Act>, _ at: @escaping (CGFloat, CGFloat) -> MouseSample, _ fresh: @escaping () -> Follower) {
        func check(_ n: String, _ b: Bool, _ note: String = "") { report(n, b, note) }
        let husky = Style.husky, still: (Double, Int) -> MouseSample = { _, _ in at(500, 500) }
        let wheel: (Double, Int) -> MouseSample = { _, i in var m = at(500, 500); m.otherClicks = i == 2 ? 1 : 0; return m }
        let loud: (Double, Int) -> MouseSample = { _, i in var m = at(500, 500); m.volume = i == 2 ? 1 : nil; return m }
        let creep: (Double, Int) -> MouseSample = { t, _ in at(500 + 60 * t, 500) }
        func dog() -> Follower { let f = fresh(); f.anim.husky = true; return f }
        func shown(_ dog: Bool, _ a: Act, _ t: Float) -> Animator { let x = Animator(); x.husky = dog; x.play(a); x.seek(t); return x }
        func away(_ p: CGPoint) -> CGFloat { hypot(p.x - 500, p.y - 500) }

        func lab() -> Follower { let f = dog(); f.anim.lab = true; return f }
        let labStyle = Style.labStyle, labCopy = try? JSONDecoder().decode(Style.self, from: JSONEncoder().encode(labStyle))
        check("one labrador builtin, separate from the husky", Style.builtins.filter(\.isLab).count == 1 && !labStyle.isHusky && labStyle.isRealDog)
        check("a saved labrador stays a labrador", labCopy?.isLab == true && labCopy?.isHusky == false)
        let pawMoves = run(0.3, lab(), wheel), barkMoves = run(0.3, lab(), loud)
        check("a labrador gives paw at a wheel click", pawMoves.contains(.paw) && !pawMoves.contains(.dig))
        check("a labrador barks at full volume", barkMoves.contains(.meow) && !barkMoves.contains(.howl))
        var l = lab(); l.ballOut = true; l.ball = CGPoint(x: 1500, y: 200)
        let fetched = run(12, l, wheel)
        check("a labrador fetches the ball", fetched.contains(.purr) && !fetched.contains(.paw) && !fetched.contains(.dig) && l.hunt == .none && away(l.ball) < 60)
        l = lab(); let scrolled = run(1.5, l) { _, i in var m = at(500, 500); m.scroll = i < 20 ? 4 : 0; return m }
        check("a labrador stays flat after scrolling", scrolled.contains(.flop) && !scrolled.contains(.roll) && l.anim.act == .flop && l.anim.t > 1.4)
        _ = run(1.5, l, still); check("a labrador gets up again", l.anim.act != .flop && l.anim.pose.hip.z > 25)
        l = lab(); _ = run(4, l) { _, i in var m = at(500, 500); m.other = true; m.otherClicks = i == 2 ? 1 : 0; return m }
        check("a labrador holds its paw up", l.anim.act == .paw && l.anim.trick == .paw && l.anim.t < 1.82)
        _ = run(1.5, l, still); check("a labrador lowers its paw", l.anim.act == .idle, l.anim.act.rawValue)
        l = lab(); var begs = 0, labBefore = Act.idle, labMoves = Set<Act>()
        for _ in 0..<60 * 460 { l.step(1 / 60, at(500, 500)); let a = l.anim.act; labMoves.insert(a); if a == .beg && labBefore != a { begs += 1 }; labBefore = a }
        check("a labrador begs once and sleeps on", begs == 1 && !labMoves.contains(.tantrum) && l.anim.act == .sleep)
        let huskyMoves = run(110, dog(), still).union(run(0.3, dog(), wheel)).union(run(0.3, dog(), loud))
        check("a husky never uses labrador moves", huskyMoves.isDisjoint(with: [.paw, .beg, .flop]))
        for toy in Plaything.dogs { l = lab(); l.toy = toy; _ = run(18, l, still); check("a labrador plays with \(toy.rawValue)", l.anim.act == .play && l.anim.toy == toy) }

        check("husky uses dog voice and no outline", husky.animal == .dog && husky.word == "WOOF!" && husky.outlineWidth == 0 && husky.id == "husky")
        var mine = husky; mine.id = "X"; let copy = try? JSONDecoder().decode(Style.self, from: JSONEncoder().encode(mine))
        check("a copy of the husky is still a husky", copy?.isHusky == true && Style.builtins.filter(\.isHusky).count == 1)
        check("husky tilts", shown(true, .idle, 3).trick == .tilt); check("husky scratches", shown(true, .sit, 6).trick == .scratch && shown(true, .sit, 16).trick == .scratch); check("husky shakes", shown(true, .wake, 0.5).trick == .shake)
        check("only the husky does", [1.5, 3, 6, 7.8].allSatisfy { shown(false, .sit, $0).trick == .none })
        let dogToys = Set((0..<60).map { _ in Plaything.any.pick(husky: true) }), catToys = Set((0..<60).map { _ in Plaything.any.pick() })
        check("surprise gives the husky a ball or a bone", dogToys == [.ball, .bone] && catToys.isDisjoint(with: dogToys))
        check("each kind has its own toys", Plaything.yarn.fitting(husky: true) == .any && Plaything.bone.fitting(husky: false) == .any && Plaything.bone.fitting(husky: true) == .bone && Plaything.none.fitting(husky: true) == .none)
        check("a petted husky wags and does not turn", shown(true, .purr, 1).spin == 0 && shown(false, .purr, 1).spin > 1)
        let b = [Float(0), 0.12, 0.30, 0.48, 0.7].map(Animator.bark); check("husky barks twice and rests", b[0] == 0 && b[1] > 0.95 && b[2] == 0 && b[3] > 0.95 && b[4] == 0)

        let flop = Animator(); flop.husky = true; flop.play(.roll); for _ in 0..<240 { flop.step(1 / 60) }
        check("a husky ends on its back and plays dead", abs(cos(flop.pose.rollX) + 1) < 0.01 && flop.eyes == .closed && flop.pose.rollY == 0, "\(flop.pose.rollX)")
        flop.play(.idle); for _ in 0..<90 { flop.step(1 / 60) }; check("and gets up again", abs(flop.pose.rollX) < 0.05 && abs(flop.pose.lift) < 0.5, "\(flop.pose.rollX) \(flop.pose.lift)")
        check("full volume makes a husky howl", run(0.3, dog(), loud).contains(.howl)); check("but not a cat", !run(0.3, fresh(), loud).contains(.howl))
        var f = dog(); _ = run(1.5, f) { _, i in var m = at(500, 500); m.scroll = i < 20 ? 4 : 0; return m }; check("a husky lies there after the wheel stops", f.anim.act == .roll)
        _ = run(1.5, f, still); check("but not for ever", f.anim.act != .roll)
        check("a husky digs at a wheel click", run(0.3, dog(), wheel).contains(.dig)); check("a cat taps with both paws", { let c = fresh(); c.ballOut = true; return run(0.3, c, wheel).contains(.bothPaws) && c.hunt == .none }())
        f = dog(); _ = run(4, f) { _, i in var m = at(500, 500); m.other = true; m.otherClicks = i == 2 ? 1 : 0; return m }; check("and digs on while it is held", f.anim.act == .dig)
        _ = run(1, f, still); check("until you let go", f.anim.act == .idle, f.anim.act.rawValue)
        f = dog(); var s = run(3, f, creep); check("sniffs along when you move slowly", s.contains(.sniff) && f.anim.act == .sniff, f.anim.act.rawValue)
        _ = run(1, f) { t, _ in at(680 + 700 * t, 500) }; check("and runs again when you are quick", f.anim.act == .run, f.anim.act.rawValue)
        check("does not sniff in a hurry", !run(1, dog()) { t, _ in at(500 + 700 * t, 500) }.contains(.sniff)); check("a cat never sniffs", !run(3, fresh(), creep).contains(.sniff))

        f = dog(); f.toy = .ball; var first: [Act: Double] = [:], talk: [Act] = [], tantrums = 0, before = Act.idle, flopped = false; let started = f.idle
        for i in 0..<60 * 460 {
            f.step(1 / 60, at(500, 500)); let now = f.anim.act
            if now != before { if first[now] == nil { first[now] = started + Double(i) / 60 }; if now == .tantrum { tantrums += 1 } }
            if let c = f.cue { talk.append(c) }
            if now == .sleep, f.anim.t > 10, abs(abs(f.anim.pose.rollX) - 1.42) < 0.1 { flopped = true }
            before = now
        }
        let y = first[.yawn] ?? 0, z = first[.sleep] ?? 0, w = first[.tantrum] ?? 0
        check("yawns at 80 seconds, sleeps, and complains at 100", y > 79.5 && y < 81.8 && abs(z - y - 2) < 0.2 && abs(w - z - 18) < 0.2, "\(y) \(z) \(w)"); check("dreams on its side", flopped)
        check("complains once and sleeps on", tantrums == 1 && f.anim.act == .sleep && talk == [.yawn, .tantrum], "\(tantrums) \(talk)")
        _ = run(1, f) { _, _ in at(530, 500) }; check("until the mouse moves", f.anim.act != .sleep, f.anim.act.rawValue)
        s = run(110, f) { _, _ in at(530, 500) }; check("and then all of it can happen again", s.contains(.yawn) && s.contains(.tantrum) && f.anim.act == .sleep)
        s = run(100, dog()) { _, i in var m = at(500, 500); m.typed = i % 60 == 0; return m }; check("no tantrum while you type", !s.contains(.tantrum) && s.contains(.sleep))
        f = fresh(); s = run(100, f, still); check("a cat just sleeps", !s.contains(.yawn) && !s.contains(.tantrum) && f.anim.act == .sleep && abs(f.anim.pose.rollX) < 0.01)

        f = dog(); f.ballOut = true; f.ball = CGPoint(x: 1500, y: 200); s = run(12, f, wheel)
        check("a wheel click fetches a ball that is out, however far", !s.contains(.dig) && s.contains(.run) && s.contains(.purr) && f.hunt == .none && away(f.ball) < 60, "\(f.ball)")
        f = dog(); f.toy = .ball; _ = run(95, f, still); f.ballOut = true; f.ball = CGPoint(x: 800, y: 300); s = run(9, f, wheel)
        check("even when it was asleep", s.contains(.purr) && abs(f.anim.pose.rollX) < 0.05 && away(f.ball) < 60, "\(f.ball)")
        for (n, bx, by) in [("right", 950, 480), ("left", 60, 470), ("above", 520, 900), ("below", 480, 90), ("at its feet", 500, 495)] as [(String, CGFloat, CGFloat)] {
            f = dog(); f.ball = CGPoint(x: 500, y: 500); f.fetch(); var held = 0.0, jumped: CGFloat = 0, old = f.pos, i = 0
            while i < 60 * 14, f.hunt != .none {
                let left = CGFloat(exp(-1.5 * Double(i) / 60))
                if f.hunt == .chase { f.ball = CGPoint(x: bx + (500 - bx) * left, y: by + (500 - by) * left); f.ballSpeed = hypot(bx - 500, by - 500) * 1.5 * left }
                f.step(1 / 60, at(500, 500)); if f.anim.carry { held += 1 / 60 }
                jumped = max(jumped, hypot(f.pos.x - old.x, f.pos.y - old.y)); old = f.pos; i += 1
            }
            check("fetches the ball: \(n)", f.hunt == .none && held > 0.3 && !f.anim.carry && f.anim.act == .purr && away(f.ball) < 60 && jumped < 18, "held \(held) ball \(f.ball) step \(jumped) after \(i / 60) s")
            _ = run(3, f, still); check("and is back with you: \(n)", f.anim.act != .purr && away(f.pos) < 40 && !f.anim.reach, "\(f.anim.act) \(f.gap)")
        }
        f = dog(); f.ball = CGPoint(x: 900, y: 500); f.fetch(); _ = run(1, f, still); f.stopFetch(); _ = run(1.5, f, still)
        check("comes back when the ball is put away", away(f.pos) < 45 && !f.anim.reach && !f.anim.carry && f.anim.toyShow < 0.02, "\(f.gap)")
        let ball = Yarn(); ball.toss(from: CGPoint(x: 300, y: 300)); ball.become(tennis: true, r: 7); ball.carry(true, CGPoint(x: 400, y: 350)); let hidden = !ball.moving
        ball.carry(false, CGPoint(x: 450, y: 360)); check("the ball is put down where the mouth is", hidden && ball.present && ball.position == CGPoint(x: 450, y: 360) && ball.speed == 0); ball.remove()
    }

    /// Plays every reaction on screen with a scripted pointer, saving pictures of the overlay window only.
    static func run(_ o: Overlay, _ m: Model) {
        let s = NSScreen.main!.frame, c = CGPoint(x: s.midX, y: s.midY)
        o.script = { t in
            var x = MouseSample(); x.p = c
            switch t {
            case ..<1.5: x.p = CGPoint(x: c.x + 300 * cos(t * 3), y: c.y + 160 * sin(t * 3))
            case ..<3: x.leftClicks = 0; if abs(t - 2.2) < 0.009 { x.leftClicks = 1 }
            case ..<4: x.scroll = 5
            case ..<5.5: if abs(t - 4.4) < 0.009 { x.volume = 0.8 }
            case ..<7: x.p = CGPoint(x: c.x + 160 * sin(t * 25), y: c.y)
            case ..<(CommandLine.arguments.contains("--long") ? 25 : 10): break       // "--long" also waits for the toy
            default: return nil
            }
            return x
        }
        o.start()
        guard let i = CommandLine.arguments.firstIndex(of: "--selftest"), CommandLine.arguments.count > i + 1 else { return }
        let dir = CommandLine.arguments[i + 1]; var n = 0
        Timer.scheduledTimer(withTimeInterval: 0.31, repeats: true) { _ in n += 1; snap(o.windowNumber, "\(dir)/f\(n).png"); if o.power.showing { snap(o.power.windowNumber, "\(dir)/p\(n).png") } }
    }

    /// Films the real window for the promo while styles are picked in it: 30 pictures a second, 8 seconds.
    static func film(_ a: App, _ dir: String) {
        a.model.selected = "midnight"; a.model.sounds = false
        var todo: [(Double, () -> Void)] = [(1.55, { a.model.selected = "voltpaw" }), (2.4, { Stage.shown?.play(.run) }), (4.4, { a.model.selected = "emberfox" }), (4.95, { a.model.selected = "frostbun" }), (5.5, { a.model.selected = "bouldor" }), (6.05, { a.model.selected = "duskclaw" }), (6.6, { a.model.selected = "novahound" })]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            let f = unsafeBitCast(dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage"), to: Fn.self), id = UInt32(a.window!.windowNumber), t0 = CACurrentMediaTime(); var shots: [CGImage] = []
            Timer.scheduledTimer(withTimeInterval: 1 / 120, repeats: true) { tm in
                let t = CACurrentMediaTime() - t0
                while let n = todo.first, t >= n.0 { n.1(); todo.removeFirst() }
                while Double(shots.count) / 30 <= t, shots.count < 240 { if let i = f(.null, CGWindowListOption.optionIncludingWindow.rawValue, id, CGWindowImageOption.boundsIgnoreFraming.rawValue)?.takeRetainedValue() { shots.append(i) } else { break } }
                if shots.count >= 240 { tm.invalidate(); a.window?.orderOut(nil); DispatchQueue.concurrentPerform(iterations: shots.count) { n in autoreleasepool { try? NSBitmapImageRep(cgImage: shots[n]).representation(using: .png, properties: [.compressionFactor: 0.2])?.write(to: URL(fileURLWithPath: String(format: "%@/ui%03d.png", dir, n))) } }; NSApp.terminate(nil) }
            }
        }
    }

    /// Pictures of the settings, the language picker and the menu in every language, drawn without showing a window. "--quick" does English only.
    static func langSheet(_ dir: String) {
        let m = Model(), was = (m.language, m.selected, m.look), quick = CommandLine.arguments.contains("--quick")
        func shot<V: View>(_ v: V, _ name: String, _ size: CGSize? = nil, then: () -> Void = {}) {
            let h = NSHostingView(rootView: v), z = size ?? h.fittingSize, w = NSWindow(contentRect: CGRect(origin: .zero, size: z), styleMask: size == nil ? [.borderless] : [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = h; h.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date() + 0.12); then(); RunLoop.main.run(until: Date() + 0.3)
            if let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png")) }
            w.contentView = nil
        }
        for l in Lang.all where !quick || l.id == "en" {
            for k in Look.allCases { for tab in 0..<6 where l.id == "en" || (k == .yarn) == (tab % 2 == 0) || tab == 5 {
                m.look = k; m.selected = ["bear", "fox", "marmalade", "voltpaw", "midnight", "smoke"][tab]; m.language = l.id == "en" ? "fr" : "en"
                shot(Studio(model: m, tab: tab), "\(l.id)-\(k.rawValue)-\(tab)", CGSize(width: 940, height: 730)) { m.language = l.id }       // switched while open
            } }
            m.look = .yarn; m.selected = "husky"; for tab in [0, 5] { shot(Studio(model: m, tab: tab), "\(l.id)-husky-\(tab)", CGSize(width: 940, height: 730)) }
            shot(CatMenu(model: m, yarnOut: false, throwYarn: {}, customize: {}, quit: {}), "\(l.id)-menu-husky")
            m.selected = "frog"; shot(Studio(model: m, tab: 2), "\(l.id)-emoji", CGSize(width: 940, height: 730))
            for (k, id) in [(Look.yarn, "marmalade"), (.parts, "midnight")] { m.look = k; m.selected = id; shot(LanguagePicker(model: m) {}, "\(l.id)-picker-\(k.rawValue)"); shot(CatMenu(model: m, yarnOut: false, throwYarn: {}, customize: {}, quit: {}), "\(l.id)-menu-\(k.rawValue)") }
            for s in [Style.builtins[0], Style.builtins[12], Style.builtins[17]] { if let i = Still.image(s, act: .meow, t: 0.5, scale: 2) { Still.png(i, "\(dir)/\(l.id)-says-\(s.id).png") } }
        }
        (m.language, m.selected, m.look) = was
    }

    /// Picture of one of this app's own windows (needs no Screen Recording permission).
    static func snap(_ id: Int, _ path: String) {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage") else { return }
        if let i = unsafeBitCast(f, to: Fn.self)(.null, CGWindowListOption.optionIncludingWindow.rawValue, UInt32(id), CGWindowImageOption.boundsIgnoreFraming.rawValue)?.takeRetainedValue() { Still.png(i, path) }
    }
}
