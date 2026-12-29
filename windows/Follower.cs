using System;
using System.Collections.Generic;
using System.Linq;
using static M;

struct P2 { public double x, y; public P2(double x, double y) { this.x = x; this.y = y; } }

/// One frame of mouse state. The live app reads it from Windows; the self-test feeds a script. y points up.
struct MouseSample
{
    public P2 p;
    public bool left, right, other;                     // currently held
    public int leftClicks, rightClicks, otherClicks;    // new presses since last frame
    public double scroll;
    public float? volume;                               // set when the volume just changed
    public bool busy, small, typed;
}

/// Decides what the cat does and where it stands. Position is the cat's feet.
sealed class Follower
{
    public readonly Animator anim = new Animator();
    public P2 pos = new P2(400, 400);
    public double size = 1;             // points per rig unit
    public bool allowSleep = true;
    public Plaything toy = Plaything.none;      // what it plays with when nothing happens
    public double calm; double playFrom = 12, playFor = 15;   // calm: no mouse and no keyboard
    public double shrink = 1, idle, gap;
    public Act? cue;                    // set for the one frame where a move with a sound begins
    /// Fetching: a husky runs after the ball on the screen, bites it, and brings it to the pointer.
    public enum Hunt { none, chase, grab, bring, drop }
    public Hunt hunt { get; private set; }
    public P2 ball; public double ballSpeed, ballR = 8; public bool ballHeld, ballOut;      // the ball on the screen, told by whoever draws it: its middle, whether the user has it, and whether it is out at all
    double huntFor, slowFor; bool yawned, sulked;       // what it did since the mouse last moved
    P2? last, trail, downAt;            // trail: dragged behind the pointer like a leash, so the cat faces where it is going
    double velocity, scrollIdle = 9, dirX, runX, runStart, clock, cooldown, nextStretch = 14;
    float wanted = -2.3f; bool dragging;
    readonly List<(double at, double speed)> reversals = new List<(double, double)>();

    public void Fetch() { hunt = Hunt.chase; huntFor = 0; anim.reach = anim.carry = false; }
    public void StopFetch() { if (hunt == Hunt.none) return; hunt = Hunt.none; anim.reach = anim.carry = false; anim.toyShow = 0; idle = calm = 0; trail = null; }

    const double Reach = 52;            // from the feet to the mouth, when the nose is on the floor
    void Chase(double dt, P2 mouse)
    {
        double k = size * shrink; huntFor += dt; calm = 0; velocity = slowFor = 0; trail = null; downAt = null; dragging = false; reversals.Clear(); anim.held = false; anim.push = 0;
        void Next(Hunt h) { hunt = h; huntFor = 0; }
        bool home = hunt == Hunt.bring || hunt == Hunt.drop; var to = home ? mouse : new P2(ball.x, ball.y - ballR);
        // Up and down is shorter on the screen than on the floor.
        double dx = to.x - pos.x, dy = (to.y - pos.y) / 0.42, reach = home ? Reach + 16 / k : Reach;     // the ball ends up beside the pointer, not under it
        float way = hypot(dx, dy) < 20 * k ? anim.heading : (float)Math.Atan2(dy, dx); if (hunt != Hunt.drop) wanted = way; Turn(dt);
        var g = Rig.ProjectGround(cos(way) * (float)reach, sin(way) * (float)reach); double ex = to.x - g.x * k - pos.x, ey = to.y - g.y * k - pos.y, err = hypot(ex, ey);
        double go = hunt == Hunt.drop ? 0 : Math.Min(err * (1 - Math.Exp(-10 * dt)), Math.Min(950, 250 + 700 * huntFor) * dt), unit = go / dt / k; gap = err;
        if (err > 0.01) { pos.x += ex / err * go; pos.y += ey / err * go; }
        bool there = err < 8 * k && abs(wrapAngle(wanted - anim.heading)) < 0.35f;
        switch (hunt)
        {
            case Hunt.chase: if (there && !ballHeld && (ballSpeed < 150 || huntFor > 8)) Next(Hunt.grab); break;
            case Hunt.grab:
                if (ballHeld && !anim.carry) { Next(Hunt.chase); break; }       // snatched away at the last moment
                if (huntFor > 0.34) anim.carry = true; if (huntFor > 0.55) Next(Hunt.bring); break;
            case Hunt.bring: if (there && idle > 0.12 || huntFor > 20) Next(Hunt.drop); break;
            case Hunt.drop:
                if (huntFor > 0.36 && anim.carry)
                {
                    var f = Toys.Carried(anim); ball = new P2(pos.x + f.x * k, pos.y + f.y * k); anim.carry = false; anim.toyShow = 0;
                }
                if (huntFor > 0.62) { StopFetch(); anim.play(Act.purr, true); cue = Act.purr; anim.step((float)dt); return; }       // well done!
                break;
        }
        anim.reach = hunt == Hunt.grab || hunt == Hunt.drop;
        anim.play(unit > (anim.act == Act.run ? 170 : 230) ? Act.run : unit > 18 ? Act.walk : Act.idle);
        anim.gait = anim.act == Act.run ? (float)Math.Min(3.4, Math.Max(2, unit / 120)) : (float)Math.Min(2.6, Math.Max(1.1, unit / 55));
        anim.step((float)dt);
    }
    void Turn(double dt)
    {
        float turn = wrapAngle(wanted - anim.heading);
        // Turn around through the front, so the face stays in view.
        if (abs(turn) > 2.2f && sin(wanted) < 0.4f && sin(anim.heading + turn / 2) > 0.1f) turn -= turn > 0 ? 2 * PI : -2 * PI;
        float maxTurn = (float)dt * 15, now = clamp(turn * (float)(1 - Math.Exp(-18 * dt)), -maxTurn, maxTurn);
        anim.heading = wrapAngle(anim.heading + now);
        anim.turnRate += (now / (float)dt - anim.turnRate) * (float)(1 - Math.Exp(-20 * dt));
    }

    public void step(double dt, MouseSample m)
    {
        clock += dt; cooldown -= dt; cue = null;
        var from = last ?? m.p; last = m.p;
        double dx = m.p.x - from.x, moved = hypot(dx, m.p.y - from.y), wasIdle = idle;
        if (moved > 0.5 || m.leftClicks + m.rightClicks + m.otherClicks > 0 || m.scroll != 0) idle = 0; else idle += dt;
        if (idle < wasIdle) nextStretch = random(12, 17);
        if (idle == 0) yawned = sulked = false;
        if (idle == 0 || m.typed) { if (calm > 0) { playFrom = random(11, 14); playFor = random(14, 20); } calm = 0; } else calm += dt;
        shrink += ((m.small ? 0.62 : 1) - shrink) * (1 - Math.Exp(-12 * dt));
        if (hunt != Hunt.none) { Chase(dt, m.p); return; }
        double k = size * shrink; var act = anim.act;

        // Shake: several quick left-right reversals. Speed tells petting from shaking.
        if (dx != 0)
        {
            if (dx * dirX < 0)
            {
                if (Math.Abs(runX) > 14 && clock - runStart < 0.6) reversals.Add((clock, Math.Abs(runX) / Math.Max(0.01, clock - runStart)));
                runX = 0; runStart = clock;
            }
            if (runX == 0) runStart = clock - dt;
            runX += dx; dirX = dx;
        }
        reversals.RemoveAll(r => clock - r.at > 1.3);
        Act? shake = null;
        if (reversals.Count >= 5 && cooldown <= 0 && !m.left) { shake = reversals.Average(r => r.speed) > 1100 ? Act.fall : Act.purr; reversals.Clear(); cooldown = 3; }

        // Where to look and stand: paws just behind the pointer.
        P2 to = new P2(m.p.x - pos.x, m.p.y - pos.y); double dist = hypot(to.x, to.y);
        var tail = trail ?? m.p; double px = m.p.x - tail.x, py = m.p.y - tail.y, leash = hypot(px, py), reachLeash = 12 * k;
        trail = tail;
        if (leash > reachLeash)
        {
            trail = new P2(m.p.x - px / leash * reachLeash, m.p.y - py / leash * reachLeash);
            wanted = (float)Math.Atan2(py / 0.62, px);
        }
        // Settle facing the viewer, so the body never hides what the pointer is on for long.
        else if (idle > 0.35 && !m.left && act != Act.fall && act != Act.purr) wanted = cos(wanted) <= 0 ? -2.35f : -0.8f;
        bool locked = (act == Act.fall || act == Act.purr) && !anim.finished;
        if (!locked) Turn(dt);
        else anim.turnRate = 0;
        var g = Rig.ProjectGround(cos(anim.heading) * 33, sin(anim.heading) * 33);
        double ex = m.p.x - g.x * k - pos.x, ey = m.p.y - (g.y * k - 1) - pos.y, err = hypot(ex, ey), speed = 0;
        gap = dist;
        // Busy spinning or purring: stay put, but glide along if the pointer leaves.
        double pullIn = locked ? Math.Max(0, 1 - 90 / Math.Max(err, 1)) : 1;
        if (pullIn > 0)
        {
            double f = (1 - Math.Exp(-(m.left ? 22.0 : 11.0) * dt)) * pullIn;
            pos.x += ex * f; pos.y += ey * f; speed = err * f / dt;
        }
        double unit = speed / k;        // rig units per second
        double push = (unit - velocity) * (1 - Math.Exp(-9 * dt)); velocity += push;
        anim.push = clamp((float)(push / dt) / 2200, -1, 1);

        // Pick the move, most urgent first.
        anim.held = m.left || m.right || m.other;
        if (m.leftClicks > 0) downAt = m.p;
        if (!m.left) { downAt = null; dragging = false; } else if (downAt is P2 d && hypot(m.p.x - d.x, m.p.y - d.y) > 6) dragging = true;
        scrollIdle = m.scroll != 0 ? 0 : scrollIdle + dt;
        bool moving = unit > 26 || err > 9 * k || act == Act.sniff && idle < 0.25;
        slowFor = moving && idle < 0.25 && velocity < (act == Act.sniff ? 160 : 105) ? slowFor + dt : 0;        // a husky puts its nose down when you creep along
        void Hit(Act a) { anim.play(a, true); cue = a; }
        if (shake is Act s)
        {
            if (s == Act.fall) { anim.heading = cos(anim.heading) <= 0 ? -2.75f : -0.4f; wanted = anim.heading; }
            Hit(s);
        }
        else if (m.leftClicks > 0) Hit(Act.leftPaw);
        else if (m.rightClicks > 0) Hit(Act.rightPaw);
        else if (m.otherClicks > 0) { if (anim.husky && ballOut) Fetch(); else Hit(anim.lab ? Act.paw : anim.husky ? Act.dig : Act.bothPaws); }        // a husky fetches the ball, wherever it lies, and digs when there is none
        else if (dragging) anim.play(Act.drag);
        else if (m.volume is float v)
        {
            if (anim.husky && !anim.lab && v > 0.995f) Hit(Act.howl);        // all the way up: that calls for a howl
            else
            {
            anim.loudness = v; bool again = act == Act.meow; Hit(Act.meow);
            if (again) anim.step(0.13f);        // already talking: skip the pop-in
            }
        }
        else if (act.Duration() != null && !anim.finished && !(moving && (act == Act.stretch || act == Act.wake || act == Act.howl || act == Act.dig || act == Act.yawn || act == Act.tantrum || act == Act.paw || act == Act.beg) && dist > 70 * k)) { }
        else if (scrollIdle < (anim.husky && !moving ? 1.8 : 0.32) && (Math.Abs(m.scroll) > 0 || act == Act.roll || act == Act.flop))
        {
            if (!anim.lab && act != Act.roll) cue = Act.roll; anim.play(anim.lab ? Act.flop : Act.roll);
            if (m.scroll != 0) anim.rollUntil = anim.t + 0.32f;     // a husky stays on its back for a moment when the wheel stops
        }
        else if (moving)
        {
            if (act == Act.sleep && anim.t > 3 && dist < 90 * k) anim.play(Act.wake);
            else anim.play(unit > (act == Act.run ? 190 : 260) ? Act.run : anim.husky && slowFor > 0.3 ? Act.sniff : Act.walk);
        }
        else if (m.busy) anim.play(Act.loading);
        else if (act == Act.sleep && idle < 0.1) anim.play(Act.wake);
        else if (idle > (toy == Plaything.none ? 40 : 80) && allowSleep)
        {
            if (!anim.husky) anim.play(Act.sleep);
            else if (!yawned && act != Act.sleep) { yawned = true; Hit(Act.yawn); }
            else if (act == Act.sleep && !sulked && anim.t > 18 && calm > 20) { sulked = true; Hit(anim.lab ? Act.beg : Act.tantrum); }     // enough of being ignored! Once, and then it sleeps until the mouse moves
            else anim.play(Act.sleep);
        }
        else if (toy != Plaything.none && calm > playFrom)
        {
            anim.toys = toy;
            if (calm < playFrom + playFor) anim.play(Act.play); else { playFrom = calm + random(8, 14); playFor = random(14, 20); anim.play(Act.sit); }
        }
        else if (idle > 6) { if (idle > nextStretch) { nextStretch = idle + random(14, 24); anim.play(Act.stretch, true); } else anim.play(Act.sit); }
        else anim.play(Act.idle);

        anim.gait = anim.act == Act.run ? (float)Math.Min(3.4, Math.Max(2, unit / 120)) : (float)Math.Min(2.6, Math.Max(1.1, unit / 55));
        if (m.scroll != 0) anim.rollSpeed = clamp((float)Math.Abs(m.scroll) * 1.1f + 4, 4, 16) * (m.scroll > 0 ? -1 : 1);
        anim.step((float)dt);
    }
    public void jump(P2 p) { pos = p; last = p; trail = null; }
}
