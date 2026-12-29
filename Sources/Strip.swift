import SwiftUI

/// Moves a sideways row for people without a trackpad: arrows at its ends, and the wheel of a mouse while the pointer is over it.
final class Slider: ObservableObject {
    @Published private(set) var before = false      // is there more to see on that side?
    @Published private(set) var after = false
    fileprivate weak var row: NSScrollView? { didSet { if row !== oldValue { watch() } } }
    private var eyes: [NSObjectProtocol] = [], wheel: Any?
    private var clock: Timer?, held = 0.0                          // an arrow just clicked stays a moment, so one click too many does not choose what is under it
    private var goal: CGFloat?                                     // where a running slide ends, so quick clicks add up
    private var end: CGFloat { guard let r = row, let d = r.documentView else { return 0 }; return max(0, d.frame.width - r.contentView.bounds.width) }

    static func clamp(_ x: CGFloat, _ end: CGFloat) -> CGFloat { min(max(x, 0), max(0, end)) }
    /// How far a turn of the wheel moves the row. Nothing when it already goes sideways, as on a trackpad: the row does that by itself.
    static func shift(dx: CGFloat, dy: CGFloat, precise: Bool) -> CGFloat { abs(dy) > abs(dx) ? -dy * (precise ? 1 : 24) : 0 }

    /// Goes on by most of what is visible, so the last one seen stays in sight.
    func page(_ way: CGFloat) {
        guard let c = row?.contentView else { return }
        held = CACurrentMediaTime() + 0.8; slide(to: (goal ?? c.bounds.minX) + way * c.bounds.width * 0.75)
    }
    /// Brings one of the row to the middle. `pitch` is the distance from one to the next.
    func show(_ i: Int, of n: Int, pitch: CGFloat) {
        guard let r = row, let d = r.documentView else { return }
        slide(to: d.frame.width / 2 + (CGFloat(i) - CGFloat(n - 1) / 2) * pitch - r.contentView.bounds.width / 2)
    }
    /// Moves the row in small steps, as a finger would. SwiftUI's own animated scrolling keeps hold of the row afterwards, so nothing else may use it here.
    private func slide(to x: CGFloat) {
        guard let c = row?.contentView else { return }
        let from = c.bounds.minX, to = Slider.clamp(x, end), t0 = CACurrentMediaTime(); halt(); goal = to
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
            guard let self, self.row != nil else { t.invalidate(); return }
            let p = min(1, (CACurrentMediaTime() - t0) / 0.28), q = 1 - pow(1 - p, 3)
            self.put(from + (to - from) * q); if p >= 1 { self.halt(); self.look() }
        }
        clock = t; RunLoop.main.add(t, forMode: .common)
    }
    private func halt() { clock?.invalidate(); clock = nil; goal = nil }
    private func put(_ x: CGFloat) { guard let r = row else { return }; let c = r.contentView; c.setBoundsOrigin(CGPoint(x: Slider.clamp(x, end), y: c.bounds.minY)); r.reflectScrolledClipView(c) }
    /// A turn of the wheel over the row. False when the row should handle it itself.
    func turn(dx: CGFloat, dy: CGFloat, precise: Bool) -> Bool {
        let d = Slider.shift(dx: dx, dy: dy, precise: precise); guard d != 0, let r = row else { return false }
        halt(); put(r.contentView.bounds.minX + d); return true
    }
    private func look() {
        guard let r = row else { return }
        let x = r.contentView.bounds.minX, b = x > 2, a = x < end - 2
        let wait = held - CACurrentMediaTime()
        if wait > 0, (before && !b) || (after && !a) { DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.02) { [weak self] in self?.look() } }
        if b != before, b || wait <= 0 { before = b }; if a != after, a || wait <= 0 { after = a }
    }
    private func watch() {
        stop(); guard let r = row else { return }
        r.contentView.postsBoundsChangedNotifications = true; r.contentView.postsFrameChangedNotifications = true; r.documentView?.postsFrameChangedNotifications = true
        for (n, o) in [(NSView.boundsDidChangeNotification, r.contentView as NSView?), (NSView.frameDidChangeNotification, r.contentView), (NSView.frameDidChangeNotification, r.documentView)] {
            if let o { eyes.append(NotificationCenter.default.addObserver(forName: n, object: o, queue: .main) { [weak self] _ in DispatchQueue.main.async { self?.look() } }) }
        }
        wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, let r = self.row, e.window === r.window, r.bounds.contains(r.convert(e.locationInWindow, from: nil)) else { return e }
            return self.turn(dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas) ? nil : e
        }
        DispatchQueue.main.async { [weak self] in self?.look() }
    }
    private func stop() { halt(); eyes.forEach(NotificationCenter.default.removeObserver); eyes = []; if let w = wheel { NSEvent.removeMonitor(w) }; wheel = nil }
    deinit { stop() }
}

/// Sits inside the row and tells the slider which scroll view it is in.
private struct Finder: NSViewRepresentable {
    let slider: Slider
    final class Probe: NSView {
        weak var slider: Slider?
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); DispatchQueue.main.async { [weak self] in guard let self else { return }; self.slider?.row = self.window == nil ? nil : self.enclosingScrollView } }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Probe { let p = Probe(); p.slider = slider; return p }
    func updateNSView(_ p: Probe, context: Context) { p.slider = slider }
}
extension View { func slides(_ s: Slider) -> some View { background(Finder(slider: s)) } }

/// The arrows on top of a row. Each is only there while there is more on its side.
struct Arrows: View {
    @ObservedObject var slider: Slider
    let look: Look, side: CGFloat
    var body: some View {
        HStack { if slider.before { arrow("chevron.left", "gallery.back", -1) }; Spacer(minLength: 0); if slider.after { arrow("chevron.right", "gallery.more", 1) } }
            .padding(.horizontal, 6).animation(.easeOut(duration: 0.15), value: slider.before).animation(.easeOut(duration: 0.15), value: slider.after)
    }
    private func arrow(_ icon: String, _ name: String, _ way: CGFloat) -> some View {
        Button { slider.page(way) } label: { Image(systemName: icon).font(.system(size: side * 0.42, weight: .bold)).frame(width: side, height: side).background(Circle().fill(look.accent).shadow(color: .black.opacity(0.3), radius: 3, y: 1)).foregroundStyle(look.ink).contentShape(Circle()) }
            .buttonStyle(.plain).help(L(name)).accessibilityLabel(L(name))
    }
}
