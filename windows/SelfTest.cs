using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Windows.Threading;

/// The Mac app's checks, plus a few that only make sense on Windows. A scripted mouse is used, so the real pointer never moves.
static class SelfTest
{
    static readonly StringBuilder log = new StringBuilder(); static bool ok = true;
    static void Check(string n, bool b, object note = null) { log.AppendLine((b ? "PASS " : "FAIL ") + n + "  " + note); ok &= b; }
    static MouseSample At(double x, double y) => new MouseSample { p = new P2(x, y) };
    static HashSet<Act> Go(double secs, Follower f, Func<double, int, MouseSample> g) { var s = new HashSet<Act>(); for (int i = 0; i < (int)(secs * 60); i++) { f.step(1 / 60.0, g(i / 60.0, i)); s.Add(f.anim.act); } return s; }
    static Follower Fresh() { var f = new Follower { size = 0.72 }; f.jump(new P2(500, 500)); Go(1.5, f, (t, i) => At(500, 500)); return f; }
    static List<Act> Cues(double secs, Func<double, int, MouseSample> g) { var f = Fresh(); var l = new List<Act>(); for (int i = 0; i < (int)(secs * 60); i++) { f.step(1 / 60.0, g(i / 60.0, i)); if (f.cue is Act a) l.Add(a); } return l; }

    public static bool Logic(string path)
    {
        var f = Fresh(); Check("settles to idle", f.anim.act == Act.idle, f.anim.act);
        var paw = Rig.ProjectGround(M.cos(f.anim.heading) * 33, M.sin(f.anim.heading) * 33);
        Check("paws rest on the pointer", M.hypot(f.pos.x + paw.x * 0.72 - 500, f.pos.y + paw.y * 0.72 - 501) < 2);
        foreach (var (n, x, y) in new[] { ("right", 900.0, 500.0), ("left", 100, 500), ("up", 500, 900), ("down", 500, 100) }) { f = Fresh(); var r = Go(0.6, f, (t, i) => At(x, y)); Check("runs " + n, r.Contains(Act.run)); Check("catches up " + n, M.hypot(f.pos.x - x, f.pos.y - y) < 45, f.gap); }
        foreach (var (n, a) in new[] { ("right", 0f), ("left", M.PI), ("up", M.PI / 2), ("down", -M.PI / 2) }) foreach (var v in new[] { 60.0, 150, 400 })
            { f = Fresh(); Go(1, f, (t, i) => At(500 + Math.Cos(a) * v * t, 500 + Math.Sin(a) * v * t)); Check($"faces {n} when going {n} at {v}", M.abs(M.wrapAngle(f.anim.heading - a)) < 0.3f, f.anim.heading); }
        f = Fresh(); float worst = 0; Go(20, f, (t, i) =>
        {
            var m = At(500 + 380 * Math.Sin(t * 3.1) * Math.Cos(t * 1.7), 500 + 300 * Math.Sin(t * 2.3)); m.leftClicks = i % 47 == 0 ? 1 : 0; m.scroll = i % 200 < 30 ? 6 : 0;
            var p = f.anim.pose; worst = new[] { worst, p.head.Length, p.hip.Length, p.chest.Length, p.fl.Length }.Max(); if (float.IsNaN(worst)) worst = 999; return m;
        }); Check("body holds together", worst < 95, worst);
        f = Fresh(); for (int i = 0; i < 40; i++) { var m = At(900, 500); m.leftClicks = 1; f.step(0.5, m); } Check("survives a slow computer", f.anim.pose.head.Length < 95);
        f = Fresh(); Check("slow move walks", Go(1, f, (t, i) => At(500 + 90 * t, 500)).Contains(Act.walk));
        MouseSample Still500(Action<int, Box> c, int i) { var b = new Box { m = At(500, 500) }; c(i, b); return b.m; }
        bool Does(double secs, Act a, Action<int, Box> c) { f = Fresh(); return Go(secs, f, (t, i) => Still500(c, i)).Contains(a); }
        Check("left click", Does(0.1, Act.leftPaw, (i, b) => b.m.leftClicks = i == 2 ? 1 : 0)); Check("right click", Does(0.1, Act.rightPaw, (i, b) => b.m.rightClicks = i == 2 ? 1 : 0)); Check("middle click", Does(0.1, Act.bothPaws, (i, b) => b.m.otherClicks = i == 2 ? 1 : 0));
        f = Fresh(); Check("drag", Go(0.5, f, (t, i) => { var m = At(500 + 100 * t, 500); m.left = true; m.leftClicks = i == 0 ? 1 : 0; return m; }).Contains(Act.drag));
        Go(1, f, (t, i) => At(550, 500)); Check("drag ends", f.anim.act == Act.idle, f.anim.act);
        Check("scroll rolls", Does(0.4, Act.roll, (i, b) => b.m.scroll = 4)); Go(1, f, (t, i) => At(500, 500)); Check("roll ends", f.anim.act == Act.idle, f.anim.act);
        Check("volume talks", Does(0.1, Act.meow, (i, b) => b.m.volume = i == 1 ? 0.5f : (float?)null)); Check("busy waits", Does(0.2, Act.loading, (i, b) => b.m.busy = true));
        f = Fresh(); var s = Go(1.6, f, (t, i) => At(500 + 35 * Math.Sin(t * 2 * Math.PI * 3), 500)); Check("gentle shake purrs", s.Contains(Act.purr) && !s.Contains(Act.fall));
        f = Fresh(); s = Go(1.6, f, (t, i) => At(500 + 150 * Math.Sin(t * 2 * Math.PI * 4), 500)); Check("hard shake falls", s.Contains(Act.fall) && !s.Contains(Act.purr));
        foreach (var (n, wide, fast, a) in new[] { ("spinning", 150.0, 4.0, Act.fall), ("purring", 35.0, 3.0, Act.purr) })
        {
            f = Fresh(); for (int i = 0; i < 200 && f.anim.act != a; i++) f.step(1 / 60.0, At(500 + wide * Math.Sin(i / 60.0 * 2 * Math.PI * fast), 500));
            int stalls = 0, busy = 0; double far = 0; for (int i = 0; i < 100; i++) { double q = i / 60.0 * 2.2; var p = f.pos; f.step(1 / 60.0, At(500 + 400 * Math.Sin(q), 900 - 400 * Math.Cos(q))); if (f.anim.act == a) busy++; if (i > 30) { far = Math.Max(far, f.gap); if (M.hypot(f.pos.x - p.x, f.pos.y - p.y) < 2) stalls++; } }
            Check("glides along while " + n, stalls == 0 && busy == 100 && far < 260, $"{stalls} stalls, {busy} frames, {far:0} away");
        }
        f = Fresh(); s = Go(60, f, (t, i) => At(500, 500)); Check("sits, then sleeps", s.Contains(Act.sit) && f.anim.act == Act.sleep); Check("wakes", Go(0.3, f, (t, i) => At(530, 500)).Contains(Act.wake));
        f = Fresh(); f.allowSleep = false; Check("no nap when off", !Go(60, f, (t, i) => At(500, 500)).Contains(Act.sleep));
        Follower Left(Plaything toy) { var q = Fresh(); q.toy = toy; return q; }
        f = Left(Plaything.yarn); Check("does not play too soon", !Go(8, f, (t, i) => At(500, 500)).Contains(Act.play)); s = Go(40, f, (t, i) => At(500, 500));
        Check("plays when left alone, with breaks", s.Contains(Act.play) && s.Contains(Act.sit) && !s.Contains(Act.sleep)); Go(40, f, (t, i) => At(500, 500)); Check("sleeps after playing", f.anim.act == Act.sleep);
        f = Left(Plaything.fish); Check("plays nothing while you type", !Go(60, f, (t, i) => { var m = At(500, 500); m.typed = i % 60 == 0; return m; }).Contains(Act.play));
        foreach (var toy in Toys.Real)
        {
            f = Left(toy); Go(18, f, (t, i) => At(500, 500)); Check("plays with " + toy, f.anim.act == Act.play && f.anim.toy == toy && f.anim.toyShow > 0.95f);
            float jump = 0, body = 0; var old = toy.At(0).p; for (int i = 1; i < 3000; i++) { var here = toy.At(i / 120f).p; jump = Math.Max(jump, (here - old).Length); old = here; }
            var a = new Animator { toys = toy }; a.play(Act.play); for (int i = 0; i < 1500; i++) { a.step(1 / 60f); body = new[] { body, a.pose.head.Length, a.pose.fl.Length, a.pose.hl.Length }.Max(); }
            Check(toy + " moves smoothly", jump < 5 && body < 95, jump + " " + body);
            Go(0.1, f, (t, i) => At(560, 500)); Check("drops the " + toy + " when the mouse moves", f.anim.act != Act.play); Go(0.4, f, (t, i) => At(560, 500)); Check("and it is gone", f.anim.toyShow < 0.02f);
        }
        f = Left(Plaything.none); Check("no toy, no play", !Go(39, f, (t, i) => At(500, 500)).Contains(Act.play)); f = Left(Plaything.any); Go(18, f, (t, i) => At(500, 500)); Check("surprise picks a real toy", Toys.Real.Contains(f.anim.toy) && f.anim.act == Act.play);
        Check("one sound per click", Cues(1, (t, i) => Still500((n, b) => b.m.leftClicks = n == 2 ? 1 : 0, i)).SequenceEqual(new[] { Act.leftPaw })); Check("one sound per scroll", Cues(1, (t, i) => Still500((n, b) => b.m.scroll = 4, i)).SequenceEqual(new[] { Act.roll }));
        Check("one sound per volume change", Cues(1, (t, i) => Still500((n, b) => b.m.volume = n == 1 ? 0.5f : (float?)null, i)).SequenceEqual(new[] { Act.meow }));
        Check("hard shake sounds once", Cues(1.6, (t, i) => At(500 + 150 * Math.Sin(t * 2 * Math.PI * 4), 500)).SequenceEqual(new[] { Act.fall })); Check("moving and resting are silent", Cues(60, (t, i) => At(500 + Math.Min(400, 300 * t), 500)).Count == 0);
        var broken = Sounds.Broken(); Check("every sound is there", broken.Length == 0, string.Join(" ", broken));
        f = Fresh(); Go(0.6, f, (t, i) => At(900, 500)); Go(1.5, f, (t, i) => At(900, 500)); Check("turns back to face you", M.abs(M.wrapAngle(f.anim.heading + 0.8f)) < 0.1f, f.anim.heading);
        var husky = Style.Builtins.Single(x => x.id == "husky");
        Check("husky uses dog voice and no outline", husky.animal == Animal.dog && husky.word == "WOOF!" && husky.outlineWidth == 0);
        var mine = husky.Copy(); mine.id = "X"; mine = Style.FromJson(mine.ToJson()); Check("a copy of the husky is still a husky", mine.IsHusky && !Style.Builtins.Single(x => x.id == "puppy").IsHusky);
        Animator Sitting(bool dog, Act a0, float at) { var a1 = new Animator { husky = dog }; a1.play(a0); a1.seek(at); return a1; }
        Check("husky tilts, scratches and shakes", Sitting(true, Act.idle, 3).trick == Animator.Trick.tilt && Sitting(true, Act.sit, 6).trick == Animator.Trick.scratch && Sitting(true, Act.sit, 16).trick == Animator.Trick.scratch && Sitting(true, Act.wake, .5f).trick == Animator.Trick.shake);
        Check("surprise gives the husky a ball or a bone", Enumerable.Range(0, 60).Select(i => Plaything.any.Pick(true)).Distinct().OrderBy(x => x).SequenceEqual(new[] { Plaything.ball, Plaything.bone }) && !Enumerable.Range(0, 60).Select(i => Plaything.any.Pick()).Any(x => x == Plaything.ball || x == Plaything.bone));
        Check("each kind has its own toys", Toys.Real.All(x => x.Fits(true) != x.Fits(false)) && Plaything.yarn.For(true) == Plaything.any && Plaything.bone.For(false) == Plaything.any && Plaything.bone.For(true) == Plaything.bone && Plaything.none.For(true) == Plaything.none);
        Check("a petted husky wags and does not turn", Sitting(true, Act.purr, 1).spin == 0 && Sitting(false, Act.purr, 1).spin > 1);
        var flop = new Animator { husky = true }; flop.play(Act.roll); for (int i = 0; i < 240; i++) flop.step(1 / 60f);
        Check("a husky ends on its back and plays dead", Math.Abs(Math.Cos(flop.pose.rollX) + 1) < 0.01 && flop.eyes == EyeMode.closed && flop.pose.rollY == 0, flop.pose.rollX); flop.play(Act.idle); for (int i = 0; i < 90; i++) flop.step(1 / 60f); Check("and gets up again", Math.Abs(flop.pose.rollX) < 0.05 && Math.Abs(flop.pose.lift) < 0.5, flop.pose.rollX + " " + flop.pose.lift);
        f = Fresh(); f.anim.husky = true; Check("full volume makes a husky howl", Go(0.3, f, (t, i) => { var m = At(500, 500); if (i == 2) m.volume = 1; return m; }).Contains(Act.howl)); f = Fresh(); Check("but not a cat", !Go(0.3, f, (t, i) => { var m = At(500, 500); if (i == 2) m.volume = 1; return m; }).Contains(Act.howl));
        f = Fresh(); f.anim.husky = true; s = Go(1.5, f, (t, i) => { var m = At(500, 500); if (i < 20) m.scroll = 4; return m; }); Check("a husky lies there after the wheel stops", f.anim.act == Act.roll); Go(1.5, f, (t, i) => At(500, 500)); Check("but not for ever", f.anim.act != Act.roll);
        Follower Dog() { var q = Fresh(); q.anim.husky = true; return q; }
        {
            Follower Lab() { var q = Dog(); q.anim.lab = true; return q; }
            MouseSample Wheel(double t, int i) { var m = At(500, 500); m.otherClicks = i == 2 ? 1 : 0; return m; }
            MouseSample Loud(double t, int i) { var m = At(500, 500); if (i == 2) m.volume = 1; return m; }
            MouseSample Still(double t, int i) => At(500, 500);
            var labStyle = Style.LabStyle; var savedLab = new System.Web.Script.Serialization.JavaScriptSerializer(); var labCopy = Style.FromJson(savedLab.Deserialize<Dictionary<string, object>>(savedLab.Serialize(labStyle.Copy().ToJson())));
            Check("one labrador builtin, separate from the husky", Style.Builtins.Count(x => x.IsLab) == 1 && !labStyle.IsHusky && labStyle.IsRealDog && Array.IndexOf(Style.Builtins, labStyle) == Array.IndexOf(Style.Builtins, husky) + 1);
            Check("a saved labrador stays a labrador", labCopy.IsLab && !labCopy.IsHusky && labCopy.Key == labStyle.Key);
            Check("older styles still open", !Style.FromJson(new Dictionary<string, object> { ["animal"] = "dog" }).IsRealDog);
            Check("new moves keep the old numbers", (int)Act.play == 22 && (int)Act.paw == 23 && (int)Act.beg == 24 && (int)Act.flop == 25 && Act.paw.Duration() == 2.6f && Act.beg.Duration() == 3.8f && Act.flop.Duration() == null);
            var pawMoves = Go(0.3, Lab(), Wheel); var barkMoves = Go(0.3, Lab(), Loud);
            Check("a labrador gives paw at a wheel click", pawMoves.Contains(Act.paw) && !pawMoves.Contains(Act.dig));
            Check("a labrador barks at full volume", barkMoves.Contains(Act.meow) && !barkMoves.Contains(Act.howl));
            var l = Lab(); l.ballOut = true; l.ball = new P2(1500, 200); var fetched = Go(12, l, Wheel);
            Check("a labrador fetches the ball", fetched.Contains(Act.purr) && !fetched.Contains(Act.paw) && !fetched.Contains(Act.dig) && l.hunt == Follower.Hunt.none && M.hypot(l.ball.x - 500, l.ball.y - 500) < 60);
            l = Lab(); var scrolled = Go(1.5, l, (t, i) => { var m = At(500, 500); m.scroll = i < 20 ? 4 : 0; return m; });
            Check("a labrador stays flat after scrolling", scrolled.Contains(Act.flop) && !scrolled.Contains(Act.roll) && l.anim.act == Act.flop && l.anim.t > 1.4f);
            Go(1.5, l, Still); Check("a labrador gets up again", l.anim.act != Act.flop && l.anim.pose.hip.z > 25);
            l = Lab(); Go(4, l, (t, i) => { var m = Wheel(t, i); m.other = true; return m; });
            Check("a labrador holds its paw up", l.anim.act == Act.paw && l.anim.trick == Animator.Trick.paw && l.anim.t < 1.82f);
            Go(1.5, l, Still); Check("a labrador lowers its paw", l.anim.act == Act.idle, l.anim.act);
            l = Lab(); int begs = 0; var labBefore = Act.idle; var labMoves = new HashSet<Act>();
            for (int i = 0; i < 60 * 460; i++) { l.step(1 / 60.0, At(500, 500)); var a = l.anim.act; labMoves.Add(a); if (a == Act.beg && labBefore != a) begs++; labBefore = a; }
            Check("a labrador begs once and sleeps on", begs == 1 && !labMoves.Contains(Act.tantrum) && l.anim.act == Act.sleep);
            var huskyMoves = Go(110, Dog(), Still); huskyMoves.UnionWith(Go(0.3, Dog(), Wheel)); huskyMoves.UnionWith(Go(0.3, Dog(), Loud));
            Check("a husky never uses labrador moves", !huskyMoves.Overlaps(new[] { Act.paw, Act.beg, Act.flop }));
            foreach (var toy in new[] { Plaything.ball, Plaything.bone }) { l = Lab(); l.toy = toy; Go(18, l, Still); Check("a labrador plays with " + toy, l.anim.act == Act.play && l.anim.toy == toy); }
        }
        f = Dog(); Check("a husky digs at a wheel click", Go(0.3, f, (t, i) => Still500((n, b) => b.m.otherClicks = n == 2 ? 1 : 0, i)).Contains(Act.dig) && !Does(0.3, Act.dig, (i, b) => b.m.otherClicks = i == 2 ? 1 : 0));
        f = Dog(); Go(4, f, (t, i) => { var m = At(500, 500); m.other = true; m.otherClicks = i == 2 ? 1 : 0; return m; }); Check("and digs on while it is held", f.anim.act == Act.dig); Go(1, f, (t, i) => At(500, 500)); Check("until you let go", f.anim.act == Act.idle, f.anim.act);
        f = Dog(); s = Go(3, f, (t, i) => At(500 + 60 * t, 500)); Check("sniffs along when you move slowly", s.Contains(Act.sniff) && f.anim.act == Act.sniff, f.anim.act); s = Go(1, f, (t, i) => At(680 + 700 * t, 500)); Check("and runs again when you are quick", f.anim.act == Act.run, f.anim.act);
        f = Dog(); s = Go(1, f, (t, i) => At(500 + 700 * t, 500)); Check("does not sniff in a hurry", !s.Contains(Act.sniff)); f = Fresh(); Check("a cat never sniffs", !Go(3, f, (t, i) => At(500 + 60 * t, 500)).Contains(Act.sniff));
        f = Dog(); f.toy = Plaything.ball; double[] first = { 0, 0, 0 }; var talk = new List<Act>(); int cycles = 0; Act before = Act.idle; bool flopped = false; double started = f.idle;
        for (int i = 0; i < 60 * 460; i++) { f.step(1 / 60.0, At(500, 500)); var now = f.anim.act; if (now != before) { int w = now == Act.yawn ? 0 : now == Act.sleep ? 1 : now == Act.tantrum ? 2 : -1; if (w >= 0 && first[w] == 0) first[w] = started + i / 60.0; if (now == Act.tantrum) cycles++; } if (f.cue is Act say) talk.Add(say); if (now == Act.sleep && f.anim.t > 10) flopped |= Math.Abs(Math.Abs(f.anim.pose.rollX) - 1.42) < 0.1; before = now; }
        Check("yawns at 80 seconds, sleeps, and complains at 100", first[0] > 79.5 && first[0] < 81.8 && Math.Abs(first[1] - first[0] - 2) < 0.2 && Math.Abs(first[2] - first[1] - 18) < 0.2, string.Join(" ", first)); Check("dreams on its side", flopped); Check("complains once and sleeps on", cycles == 1 && f.anim.act == Act.sleep && talk.SequenceEqual(new[] { Act.yawn, Act.tantrum }), cycles + " " + string.Join(" ", talk));
        Go(1, f, (t, i) => At(530, 500)); Check("until the mouse moves", f.anim.act != Act.sleep, f.anim.act); s = Go(110, f, (t, i) => At(530, 500)); Check("and then all of it can happen again", s.Contains(Act.yawn) && s.Contains(Act.tantrum) && f.anim.act == Act.sleep);
        f = Dog(); f.ballOut = true; f.ball = new P2(1500, 200); s = Go(12, f, (t, i) => Still500((n, b) => b.m.otherClicks = n == 2 ? 1 : 0, i)); Check("a wheel click fetches a ball that is out, however far", !s.Contains(Act.dig) && s.Contains(Act.run) && s.Contains(Act.purr) && f.hunt == Follower.Hunt.none && M.hypot(f.ball.x - 500, f.ball.y - 500) < 60, $"{f.ball.x:0},{f.ball.y:0}");
        f = Dog(); f.toy = Plaything.ball; Go(95, f, (t, i) => At(500, 500)); f.ballOut = true; f.ball = new P2(800, 300); s = Go(9, f, (t, i) => Still500((n, b) => b.m.otherClicks = n == 2 ? 1 : 0, i)); Check("even when it was asleep", s.Contains(Act.purr) && Math.Abs(f.anim.pose.rollX) < 0.05 && M.hypot(f.ball.x - 500, f.ball.y - 500) < 60);
        f = Fresh(); f.ballOut = true; Check("a cat still taps with both paws", Go(0.3, f, (t, i) => Still500((n, b) => b.m.otherClicks = n == 2 ? 1 : 0, i)).Contains(Act.bothPaws) && f.hunt == Follower.Hunt.none);
        f = Dog(); s = Go(100, f, (t, i) => { var m = At(500, 500); m.typed = i % 60 == 0; return m; }); Check("no tantrum while you type", !s.Contains(Act.tantrum) && s.Contains(Act.sleep)); f = Fresh(); s = Go(100, f, (t, i) => At(500, 500)); Check("a cat just sleeps", !s.Contains(Act.yawn) && !s.Contains(Act.tantrum) && f.anim.act == Act.sleep && Math.Abs(f.anim.pose.rollX) < 0.01);
        foreach (var (n, bx, by) in new[] { ("right", 950.0, 480.0), ("left", 60, 470), ("above", 520, 900), ("below", 480, 90), ("at its feet", 500, 495) })
        {
            f = Dog(); f.size = 0.72; f.ball = new P2(500, 500); f.Fetch(); s = new HashSet<Act>(); double held = 0, away = 0, jumped = 0, took = 0; P2 old = f.pos;
            for (int i = 0; i < 60 * 14 && f.hunt != Follower.Hunt.none; i++)
            {
                double q = 1 - Math.Exp(-1.5 * i / 60.0); if (f.hunt == Follower.Hunt.chase) { f.ball = new P2(500 + (bx - 500) * q, 500 + (by - 500) * q); f.ballSpeed = M.hypot(bx - 500, by - 500) * 1.5 * (1 - q); }
                f.step(1 / 60.0, At(500, 500)); s.Add(f.anim.act); if (f.anim.carry) held += 1 / 60.0; away = Math.Max(away, M.hypot(f.pos.x - 500, f.pos.y - 500)); jumped = Math.Max(jumped, M.hypot(f.pos.x - old.x, f.pos.y - old.y)); old = f.pos; took = i / 60.0;
            }
            Check("fetches the ball: " + n, f.hunt == Follower.Hunt.none && held > 0.3 && !f.anim.carry && f.anim.act == Act.purr && M.hypot(f.ball.x - 500, f.ball.y - 500) < 60 && jumped < 18, $"{f.hunt} held {held:0.0} ball {f.ball.x:0},{f.ball.y:0} step {jumped:0} away {away:0} {took:0.0} s");
            Go(3, f, (t, i) => At(500, 500)); Check("and is back with you: " + n, f.anim.act != Act.purr && M.hypot(f.pos.x - 500, f.pos.y - 500) < 40 && !f.anim.reach, f.anim.act + " " + f.gap);
        }
        f = Dog(); f.ball = new P2(900, 500); f.Fetch(); Go(1, f, (t, i) => At(500, 500)); f.StopFetch(); Go(1.5, f, (t, i) => At(500, 500)); Check("comes back when the ball is put away", M.hypot(f.pos.x - 500, f.pos.y - 500) < 45 && !f.anim.reach && !f.anim.carry && f.anim.toyShow < 0.02f, f.gap);
        Check("only the husky does", new[] { 1.5f, 3, 6, 7.8f }.All(x => Sitting(false, Act.sit, x).trick == Animator.Trick.none));
        Check("husky barks twice and rests", Animator.Bark(0) == 0 && Animator.Bark(.12f) > .95f && Animator.Bark(.30f) == 0 && Animator.Bark(.48f) > .95f && Animator.Bark(.7f) == 0);
        var js = new System.Web.Script.Serialization.JavaScriptSerializer(); int lost = 0;
        for (int i = 0; i < 200; i++) { var r = Style.Surprise(); if (Style.FromJson(js.Deserialize<Dictionary<string, object>>(js.Serialize(r.ToJson()))).Key != r.Key) lost++; } Check("styles survive saving", lost == 0, lost);
        var mac = Style.FromJson(js.Deserialize<Dictionary<string, object>>("{\"id\":\"X\",\"name\":\"From a Mac\",\"animal\":\"fox\",\"pattern\":2,\"accessory\":\"bow\",\"fluff\":2.4000000953674316,\"nose\":true,\"emoji\":\"\U0001F438\"}")); Check("opens a style made on a Mac", mac.animal == Animal.fox && mac.pattern == Pattern.tuxedo && mac.accessory == Accessory.bow && mac.nose);
        var a1 = new Model(); a1.set.sounds = false; a1.set.soundVolume = 0.3; a1.Select("marmalade"); a1.Edit(x => x.fur = "3366FF"); a1.Edit(x => x.name = "Blue"); Check("editing a built-in makes one copy", a1.custom.Count == 1 && a1.Current.name == "Blue" && Style.Builtins[1].fur == "F08C2E");
        a1.Save(); var b1 = new Model(); Check("settings and styles survive a restart", b1.custom.Count == 1 && b1.Current.Key == a1.Current.Key && !b1.set.sounds && b1.set.soundVolume == 0.3); b1.Remove(b1.Current); Check("delete falls back to Midnight", b1.custom.Count == 0 && b1.Current.id == "midnight"); b1.Save();
        var en = Lang.English.texts; var ids = Lang.All.Where(l => l.file == null).Select(l => l.id).ToArray(); Check("ships five languages", new[] { "en", "zh-Hans", "fr", "ja", "es" }.All(ids.Contains), string.Join(" ", ids));
        foreach (var l in Lang.All.Where(l => l.file == null && l.id != "en")) { var gone = en.Keys.Where(k => Language.Base(k) == k && !l.texts.ContainsKey(k)).ToArray(); Check(l.code + " is complete", gone.Length == 0, string.Join(" ", gone)); }
        var need = Enum.GetNames(typeof(Act)).Select(x => "move." + x).Concat(Enum.GetNames(typeof(Plaything)).Select(x => "toy." + x)).Concat(Enum.GetNames(typeof(Animal)).Select(x => "animal." + x)).Concat(Enum.GetNames(typeof(Pattern)).Select(x => "pattern." + x)).Concat(Enum.GetNames(typeof(Accessory)).Select(x => "wear." + x)).Concat(Style.Builtins.Select(x => "style." + x.id)).Where(k => !en.ContainsKey(k)).ToArray(); Check("every move and style has a text", need.Length == 0, string.Join(" ", need));
        Lang.Use("en"); Check("English stays as it was", Style.Builtins.All(x => x.Title == x.name && x.Says == x.word) && Lang.L("menu.off") == "Turn off" && Lang.L("cursor.login") == "Open when I sign in");
        string Finds(params string[] w) => Lang.Match(w)?.id;
        Check("follows the computer", Finds("fr-CA") == "fr" && Finds("zh-CN") == "zh-Hans" && Finds("es-MX") == "es" && Finds("ja") == "ja" && Finds("xx", "ja-JP") == "ja" && Finds("en-GB", "fr") == "en" && Finds("") == null); Check("Traditional Chinese readers don't get Simplified", Finds("zh-Hant-TW") == null && Finds("zh-HK") == null);
        Lang.Use("fr"); var own = Style.Builtins[8].Copy(); string was = own.Title; own.id = "X"; own.word = "Hello"; Check("built-in styles are translated, own names and words are not", was == "Ours" && own.Title == "Bear" && own.Says == "Hello" && Style.Builtins[8].Says == "GROAR !");
        Check("a copy of a copy keeps its name", Model.CopyName("Ours") == "Ours à moi" && Model.CopyName("Ours à moi") == "Ours à moi"); Check("fills in words", Lang.L("delete.ask", "name", "{name} $1") == "Supprimer « {name} $1 » ?");
        Language Read(string t) { try { return new Language(t, "t", null, en); } catch (Language.Problem) { return null; } }
        var bits = Read("{\"language\":\"Test\",\"code\":\"xx\",\"texts\":{\"tab.style\":\"Look\",\"delete.ask\":\"Gone?\",\"nonsense\":\"x\",\"tab.cursor\":5,\"edit.nose\":\" \"}}"); Check("keeps only the good lines of a file", bits != null && bits.texts.Count == 1 && bits.texts["tab.style"] == "Look");
        Check("refuses broken files", Read("{") == null && Read("[]") == null && Read("{\"texts\":{\"tab.style\":\"x\"}}") == null && Read("{\"language\":\"A\",\"texts\":{}}") == null); Check("the file to translate opens again", Read(Lang.Template())?.texts.Count == en.Count && Lang.Template().Contains("My language"));
        string mineFile = Path.Combine(Store.Folder, "in.txt"); File.WriteAllText(mineFile, "{\"language\":\"Nederlands\",\"code\":\"nl\",\"author\":\"../../An na\",\"texts\":{\"tab.style\":\"Stijl\"}}"); var nl = Lang.Add(mineFile); int had = Lang.All.Count; Lang.Add(mineFile);
        b1.Speak(nl.id); Check("somebody's own language works", Lang.L("tab.style") == "Stijl" && Lang.L("tab.cursor") == "Cursor" && Finds("nl-BE") == nl.id, nl.id); Check("its file stays in its folder", Path.GetFullPath(Path.GetDirectoryName(nl.file)) == Path.GetFullPath(Lang.Folder)); Check("adding it again replaces it", Lang.All.Count == had);
        b1.Save(); Lang.Use("en"); var again = new Model(); Check("the language is remembered", again.set.language == nl.id && Lang.Now.id == nl.id); Lang.Remove(nl); again.Speak(""); Check("a language can be removed", Lang.All.Count == had - 1 && Lang.Now.file == null); again.Speak("en"); again.Save();
        b1.AtLogin = true; bool on = b1.AtLogin; b1.AtLogin = false; Check("opens at sign-in, and can be turned off", on && !b1.AtLogin);
        File.WriteAllText(path, log.ToString()); return ok;
    }
    sealed class Box { public MouseSample m; }

    static void Shot(string path) { var b = System.Windows.Forms.Screen.PrimaryScreen.Bounds; using (var i = new Bitmap(b.Width, b.Height)) { using (var g = Graphics.FromImage(i)) g.CopyFromScreen(b.X, b.Y, 0, 0, b.Size); i.Save(path, ImageFormat.Png); } }

    /// Puts the real overlay on the real screen, first with a scripted pointer, then with simulated mouse input.
    public static bool Screen(string dir)
    {
        var area = System.Windows.Forms.Screen.PrimaryScreen.Bounds; double cx = area.Width / 2.0, cy = -area.Height / 2.0; var seen = new HashSet<Act>(); int n = 0, frames = 0; double next = 0; var end = new ManualResetEvent(false);
        var model = new Model(); model.set.sounds = false; model.Select("marmalade");
        var o = new Overlay(model) { done = () => end.Set() };
        o.script = t =>
        {
            var m = At(cx, cy);
            if (t < 1.5) m.p = new P2(cx + 300 * Math.Cos(t * 3), cy + 160 * Math.Sin(t * 3));
            else if (t < 3) m.leftClicks = t > 2.2 && !seen.Contains(Act.leftPaw) ? 1 : 0;
            else if (t < 4) m.scroll = 5;
            else if (t < 5.5) m.volume = t > 4.4 && !seen.Contains(Act.meow) ? 0.8f : (float?)null;
            else if (t < 7) m.p = new P2(cx + 160 * Math.Sin(t * 25), cy);
            else if (t > 10) return null;
            return m;
        };
        o.watch = (t, s, f) => { frames++; seen.Add(f.anim.act); if (t > next) { next = t + 0.5; s.bmp.Save(Path.Combine(dir, $"frame{++n:00}.png"), ImageFormat.Png); } };
        var w = System.Diagnostics.Stopwatch.StartNew(); o.Start(); Thread.Sleep(4800); Shot(Path.Combine(dir, "screen.png")); end.WaitOne(20000); double secs = w.Elapsed.TotalSeconds; o.Stop();
        Check("the cat runs on screen", o.failed == null && frames > 50, $"{frames} frames in {secs:0.0} s, software drawing: {Renderer.Shared.Software} {o.failed}");
        foreach (var a in new[] { Act.run, Act.leftPaw, Act.roll, Act.meow, Act.fall }) Check("shows " + a, seen.Contains(a));

        // Real input, sent through Windows itself
        long arrow = SystemPointer.Fingerprint(); seen.Clear(); o = new Overlay(model); o.watch = (t, s, f) => { lock (seen) seen.Add(f.anim.act); };
        o.Start(); Thread.Sleep(1500); long dot = SystemPointer.Fingerprint(); Check("the arrow turns into a dot", dot != arrow);
        void Send(int x, int y, int data, int flags) => Native.SendInput(1, new[] { new Native.MOUSEINPUT { dx = x, dy = y, data = data, flags = flags } }, System.Runtime.InteropServices.Marshal.SizeOf(typeof(Native.MOUSEINPUT)));
        void Move(double x, double y) => Send((int)(x * 65535), (int)(y * 65535), 0, 0x8001);
        bool Saw(Act a) { lock (seen) return seen.Contains(a); }
        for (int i = 0; i < 40; i++) { Move(0.3 + i * 0.01, 0.5); Thread.Sleep(15); } Thread.Sleep(900); Native.GetCursorPos(out var at); Check("simulated mouse moves the pointer", Math.Abs(at.x - 0.69 * area.Width) < 5, at.x); Check("follows the real pointer", Saw(Act.run) || Saw(Act.walk)); double S = Native.Scale(at);
        Check("stands at the real pointer", M.hypot(o.follower.pos.x - at.x / S, o.follower.pos.y + at.y / S) < 45, $"{o.follower.pos.x:0},{o.follower.pos.y:0} pointer {at.x},{at.y}"); Shot(Path.Combine(dir, "live.png"));
        Send(0, 0, 0, 0x8); Send(0, 0, 0, 0x10); Thread.Sleep(600); Check("hears a right click", Saw(Act.rightPaw));
        for (int i = 0; i < 6; i++) { Send(0, 0, -120, 0x800); Thread.Sleep(60); } Thread.Sleep(300); Check("hears scrolling", Saw(Act.roll));
        o.ToggleYarn(); Thread.Sleep(500); Check("throws the yarn", o.HasYarn && o.failed == null); Shot(Path.Combine(dir, "yarn.png")); o.ToggleYarn(); Thread.Sleep(300); Check("puts the yarn away", !o.HasYarn);
        model.Select("husky"); Thread.Sleep(300); o.TossYarn(); bool carried = SpinWait.SpinUntil(() => { Thread.Sleep(15); return o.follower.anim.carry; }, 12000); Shot(Path.Combine(dir, "fetch.png")); bool back = SpinWait.SpinUntil(() => { Thread.Sleep(15); return o.follower.hunt == Follower.Hunt.none; }, 12000);
        Check("the husky brings the ball back", carried && back && o.HasYarn && o.failed == null, $"{carried} {back} {o.failed}"); Thread.Sleep(100); Shot(Path.Combine(dir, "fetched.png")); Thread.Sleep(2500); Send(0, 0, 0, 0x20); Send(0, 0, 0, 0x40); Check("a wheel click sends it again", SpinWait.SpinUntil(() => { Thread.Sleep(5); return o.follower.hunt != Follower.Hunt.none; }, 3000)); o.ToggleYarn(); model.Select("marmalade"); Thread.Sleep(2500);
        model.set.hidePointer = false; Thread.Sleep(500); Check("shows the arrow when asked", SystemPointer.Fingerprint() == arrow); model.set.hidePointer = true; Thread.Sleep(500);
        // Typing hides everything, but clicks in an administrator program must not be mistaken for typing.
        void Key() { foreach (int up in new[] { 0, 2 }) Native.SendInput(1, new[] { new Native.MOUSEINPUT { type = (IntPtr)1, dx = 0x10, dy = up } }, System.Runtime.InteropServices.Marshal.SizeOf(typeof(Native.MOUSEINPUT))); }
        bool Soon(Func<bool> f) => SpinWait.SpinUntil(() => { Thread.Sleep(30); return f(); }, 3000);
        Check("asks Windows what it may hear", Reach.Now() == Hearing.all, Reach.Now());
        Key(); Check("typing hides the dot", Soon(() => SystemPointer.Fingerprint() != dot && SystemPointer.Fingerprint() != arrow));
        o.hearing = () => Hearing.administrator; Check("the dot is back in an administrator program", Soon(() => SystemPointer.Fingerprint() == dot));
        Key(); Thread.Sleep(700); Check("and stays there", SystemPointer.Fingerprint() == dot);
        o.hearing = () => Hearing.elsewhere; Check("the permission screen gets the normal arrow", Soon(() => SystemPointer.Fingerprint() == arrow));
        o.hearing = () => Hearing.all; Check("and the dot returns after it", Soon(() => SystemPointer.Fingerprint() == dot));
        o.Stop(); Check("gives the arrow back", SystemPointer.Fingerprint() == arrow); Check("no errors", o.failed == null, o.failed);
        File.WriteAllText(Path.Combine(dir, "screen.txt"), log.ToString()); return ok;
    }

    /// If a test gets stuck, writes down what every step was doing instead of just timing out.
    static string step = "start";
    static void Watch(string file, int seconds)
    {
        var main = Thread.CurrentThread;
        new Thread(() =>
        {
            Thread.Sleep(seconds * 1000);
#pragma warning disable 618
            string where; try { main.Suspend(); where = new System.Diagnostics.StackTrace(main, false).ToString(); } catch (Exception e) { where = e.Message; } finally { try { main.Resume(); } catch (ThreadStateException) { } }
#pragma warning restore 618
            File.WriteAllText(file, log + "FAIL stuck at " + step + "\n" + where); Environment.Exit(4);
        }) { IsBackground = true }.Start();
    }

    public static bool StudioTest(string dir)
    {
        Directory.CreateDirectory(dir); Watch(Path.Combine(dir, "studio.txt"), 240);
        var app = new System.Windows.Application { ShutdownMode = System.Windows.ShutdownMode.OnExplicitShutdown }; var model = new Model(); model.set.sounds = false; model.Select("tuxedo");
        var s = new Studio(model); s.Show(); Exception bad = null; app.DispatcherUnhandledException += (o, e) => { bad = e.Exception; e.Handled = true; };
        void Wait(double secs) { var f = new DispatcherFrame(); var t = new DispatcherTimer { Interval = TimeSpan.FromSeconds(secs) }; t.Tick += (o, e) => { t.Stop(); f.Continue = false; }; t.Start(); Dispatcher.PushFrame(f); }
        string Row() => $"{s.RowOffset:0} of {s.RowEnd:0} {s.RowBefore} {s.RowAfter}";
        // A busy machine is slow: waits for the row to come to rest instead of looking at a fixed moment.
        void Settle(string n, Func<bool> f) { var w = System.Diagnostics.Stopwatch.StartNew(); while (!f() && w.Elapsed.TotalSeconds < 5) Wait(0.05); Check(n, f(), Row() + $" after {w.Elapsed.TotalSeconds:0.0} s"); }
        step = "gallery arrows"; Wait(1.5); model.Select("midnight"); Wait(0.5);
        Check("the row stops at its ends", Studio.ClampRow(-5, 100) == 0 && Studio.ClampRow(150, 100) == 100 && Studio.ClampRow(5, -20) == 0);
        Settle("a row starts with more on the right only", () => !s.RowBefore && s.RowAfter && s.RowEnd > 0);
        s.ClickArrow(1); Settle("an arrow moves the row", () => s.RowOffset > 2 && s.RowBefore);
        var since = System.Diagnostics.Stopwatch.StartNew(); for (int i = 0; i < 5; i++) s.ClickArrow(1); Wait(0.5); bool late = since.Elapsed.TotalSeconds > 0.9; Check("the arrow stays a moment at the end", s.RowAfter || late, late ? "too slow to tell" : Row());
        Settle("quick clicks reach the end", () => Math.Abs(s.RowOffset - s.RowEnd) < 2 && s.RowBefore && !s.RowAfter);
        s.ChooseStyle("midnight"); Settle("choosing the first shows the start", () => s.RowOffset < 2 && !s.RowBefore && s.RowAfter);
        s.ClickArrow(1); Settle("the arrows still work after choosing", () => s.RowOffset > 2 && s.RowBefore);
        s.ChooseStyle("labrador"); Settle("choosing the last shows the end", () => Math.Abs(s.RowOffset - s.RowEnd) < 2 && s.RowBefore && !s.RowAfter);
        s.ClickArrow(-1); Settle("the back arrow works after choosing", () => s.RowOffset < s.RowEnd - 2 && s.RowAfter);
        s.WheelRow(9999); Settle("the wheel brings it to the start", () => s.RowOffset < 2 && !s.RowBefore && s.RowAfter);
        s.ClickArrow(1); Wait(0.06); s.WheelRow(9999); Wait(0.5); Check("the wheel cancels a slide", s.RowOffset < 2, Row());
        model.Select("labrador"); Wait(0.5);
        Check("the labrador has its own move buttons", new[] { Act.paw, Act.beg, Act.flop, Act.play }.All(s.HasMove) && !new[] { Act.dig, Act.howl, Act.tantrum, Act.roll, Act.purr, Act.bothPaws }.Any(s.HasMove) && !s.HasPlayDead && s.HasBall);
        model.Select("husky"); Check("the husky keeps its own buttons", !new[] { Act.paw, Act.beg, Act.flop }.Any(s.HasMove) && s.HasMove(Act.dig) && s.HasMove(Act.howl) && s.HasPlayDead && s.HasBall);
        model.Select("tuxedo");
        Wait(1.5); s.Snap(Path.Combine(dir, "studio-style.png")); Shot(Path.Combine(dir, "studio-screen.png")); int steps = 0;
        foreach (var now in s.ClickEverything()) { step = now; Wait(0.06); steps++; if (now == "cursor tab") { Wait(0.4); s.Snap(Path.Combine(dir, "studio-cursor.png")); } if (now == "style Emoji") { Wait(0.4); s.Snap(Path.Combine(dir, "studio-emoji.png")); } if (bad != null) { Check(now, false, bad); break; } }
        Check("every button works", bad == null, steps + " presses");
        foreach (var l in Lang.All)
        {
            step = "language " + l.id; model.Speak(l.id); Check("the arrows speak " + l.id, s.RowWords); var on = new[] { "bear", "fox", "marmalade", "santa", "midnight", "smoke" };
            foreach (var look in new[] { "yarn", "parts" })
            {
                s.Dress(look); for (int i = 0; i < 6; i++) { if (l.id != "en" && i != 5 && (look == "yarn") != (i % 2 == 0)) continue; model.Select(on[i]); s.OpenTab(i); Wait(0.2); s.Snap(Path.Combine(dir, l.id + "-" + look + "-" + i + ".png")); }
                Studio.Snap(s.Languages(), Path.Combine(dir, l.id + "-picker-" + look + ".png"));
            }
            s.Dress("yarn"); model.Select("frog"); s.OpenTab(0); Wait(0.2); s.Snap(Path.Combine(dir, l.id + "-emoji.png"));
            foreach (var id in new[] { "midnight", "bunny" }) using (var i = Still.Image(Style.Builtins.First(x => x.id == id), Act.meow, 0.5f)) i.Save(Path.Combine(dir, l.id + "-says-" + id + ".png"), ImageFormat.Png);
        }
        Check("switches languages while open", bad == null && model.custom.Count == 0, bad); step = "language menu"; var menu = s.Languages(); Check("the picker lists every language", Studio.Count(menu, "language") == Lang.All.Count + 1, Studio.Count(menu, "language")); s.OpenLanguages(true); Wait(0.3); Check("the picker opens", s.LanguagesOpen); Shot(Path.Combine(dir, "picker-screen.png")); s.OpenLanguages(false); Wait(0.3); Check("the picker closes", !s.LanguagesOpen && bad == null, bad); model.Speak("en");
        step = "own styles"; model.Select("fox"); model.Edit(x => x.fur = "3366FF"); model.Add(Style.Surprise()); Wait(0.6); s.Snap(Path.Combine(dir, "studio-own.png"));
        foreach (bool red in new[] { true, false }) { Model.Red = red; Still.AppIcon(Style.Builtins[1], 256).Save(Path.Combine(dir, red ? "icon-yarn.png" : "icon-parts.png")); }
        step = "every setting"; int pressed = 0; foreach (var look in new[] { "parts", "yarn" }) { s.Dress(look); for (int i = 0; i < 6; i++) { pressed += s.ClickForm(i); Wait(0.05); } } Check("every setting moves", pressed > 100 && bad == null, pressed + " " + bad); Check("the design is remembered", model.set.look == "yarn"); s.Snap(Path.Combine(dir, "studio-after.png")); Check("own styles appear", model.custom.Count == 2 && bad == null, bad);
        step = "closing"; s.Close(); Wait(0.2); Check("closes", bad == null, bad); File.WriteAllText(Path.Combine(dir, "studio.txt"), log.ToString()); return ok;
    }
}
