using System;
using System.Runtime.InteropServices;
using static M;

enum Act { idle, walk, run, sit, loading, sleep, wake, leftPaw, rightPaw, bothPaws, drag, fall, purr, scratch, howl, dig, sniff, yawn, tantrum, stretch, meow, roll, play, paw, beg, flop }
enum EyeMode { open = 0, happy = 1, closed = 2, dizzy = 3 }

static class Acts
{
    public static string Label(this Act a) => Lang.L("move." + a);
    /// Length of one play; null = lasts as long as the situation does.
    public static float? Duration(this Act a)
    {
        switch (a)
        {
            case Act.leftPaw: case Act.rightPaw: return 0.42f;
            case Act.bothPaws: return 0.5f;
            case Act.paw: return 2.6f;
            case Act.beg: return 3.8f;
            case Act.fall: return 2.6f;
            case Act.purr: return 2;
            case Act.scratch: return 2.8f;
            case Act.howl: return 3.9f;
            case Act.dig: return 1.5f;
            case Act.yawn: return 2;
            case Act.tantrum: return 3.8f;
            case Act.stretch: return 1.3f;
            case Act.wake: return 0.9f;
            case Act.meow: return 1.1f;
            default: return null;
        }
    }
}

/// Joint positions in cat space: x forward, y left, z up. Plain floats only, so the springs can walk over the memory.
[StructLayout(LayoutKind.Sequential)]
struct Pose
{
    public V3 hip, chest, head, fl, fr, hl, hr, tailBase;
    public float headYaw, headPitch, headRoll, earBack, tailUp, tailCurl, tailSide, tailSideCurl, rollX, rollY, lift, hipR, chestR, eyeOpen, mouth, tuck, squash, tailWave;

    public static readonly Pose Rest = new Pose {
        hip = new V3(-17, 0, 33), chest = new V3(11, 0, 34), head = new V3(23, 0, 58), fl = new V3(13, 7, 5), fr = new V3(13, -7, 5), hl = new V3(-20, 7.5f, 5), hr = new V3(-20, -7.5f, 5), tailBase = new V3(-11, 0, 7),
        headPitch = 0.24f, tailUp = 0.98f, tailCurl = 0.135f, hipR = 14.5f, chestR = 13.5f, eyeOpen = 1, tailWave = 0.1f };
    static V3 All(float x) => new V3(x, x, x);
    /// How fast each joint follows its target, and how much it swings past (1 = not at all). Loose parts swing most.
    static readonly Pose Speed = new Pose {
        hip = All(1), chest = All(1), head = All(0.82f), fl = All(1.5f), fr = All(1.5f), hl = All(1.5f), hr = All(1.5f), tailBase = All(1),
        headYaw = 0.8f, headPitch = 0.8f, headRoll = 0.7f, earBack = 0.95f, tailUp = 0.55f, tailCurl = 0.42f, tailSide = 0.5f, tailSideCurl = 0.4f,
        rollX = 0.8f, rollY = 0.8f, lift = 1, hipR = 1, chestR = 1, eyeOpen = 2, mouth = 1.4f, tuck = 1.2f, squash = 0.9f, tailWave = 0.6f };
    static readonly Pose Calm = new Pose {
        hip = All(0.68f), chest = All(0.68f), head = All(0.55f), fl = All(1), fr = All(1), hl = All(1), hr = All(1), tailBase = All(1),
        headYaw = 0.6f, headPitch = 0.5f, headRoll = 0.5f, earBack = 0.35f, tailUp = 0.75f, tailCurl = 0.7f, tailSide = 0.5f, tailSideCurl = 0.55f,
        rollX = 0.8f, rollY = 1, lift = 0.8f, hipR = 0.6f, chestR = 0.6f, eyeOpen = 1, mouth = 0.7f, tuck = 1, squash = 0.34f, tailWave = 1 };

    /// Moves `a` towards `goal` as if every joint hung on a spring.
    public static unsafe void Spring(ref Pose a, ref Pose v, Pose goal, float rate, float dt)
    {
        int steps = Math.Max(1, (int)Math.Ceiling(dt * 240)); float h = dt / steps;
        Pose speed = Speed, calm = Calm;
        fixed (Pose* pa = &a, pv = &v)
        {
            float* x = (float*)pa, u = (float*)pv, g = (float*)&goal, s = (float*)&speed, c = (float*)&calm;
            for (int i = 0; i < sizeof(Pose) / 4; i++)
            {
                float w = rate * s[i];
                for (int n = 0; n < steps; n++) { u[i] = (u[i] + w * w * h * (g[i] - x[i])) / (1 + 2 * c[i] * w * h); x[i] += u[i] * h; }
            }
        }
    }
}

/// Turns "what the cat is doing" into a pose, blending smoothly between moves.
sealed class Animator
{
    public Act act = Act.idle;
    public float t, time;
    public Pose pose = Pose.Rest;
    Pose motion;                    // how fast every joint is moving
    public float turnRate, push;    // set by the follower: turning speed, and speeding up (+) or braking (-)
    public float heading = -2.3f;   // ground angle; 0 = right, -pi/2 = towards the viewer
    public float phase;             // walk cycle
    public float gait = 1.3f;       // cycles per second, set by the follower
    public bool held;               // button still down: keep the paw on the ground
    public float rollAngle, rollSpeed = 5, loudness = 0.7f;
    float blinkAt = 2, twitchAt = 3;
    public bool lab;                // a labrador: a dog too, with a straight tail and tricks of its own
    public bool husky;              // pants, barks twice and curls its tail
    public float rollUntil;         // a husky rolls until then and stays on its back, playing dead
    bool Dead => husky && act == Act.roll && t > rollUntil + 0.15f;
    public float headSize = 1;      // of the character, so that toys find the mouth
    public float pant;              // how far the tongue hangs out
    public bool reach, carry;       // fetching the ball: nose to the floor, and the ball between the teeth
    public float ballSize = 1;      // of the ball it carries, so that it matches the one on the screen
    bool Pants => husky && (act == Act.idle || act == Act.sit || act == Act.purr) && trick == Trick.none && !reach && !carry;
    const float DreamsAfter = 6;    // seconds asleep until a husky tips over on its side and runs in its dreams
    /// The paws twitch in bursts, with quiet breathing in between.
    float Dream => husky && act == Act.sleep ? smooth((t - DreamsAfter - 1.2f) / 0.5f) * smooth((sin((t - DreamsAfter) * 1.5f) + 0.25f) / 0.4f) : 0;
    public enum Trick { none, tilt, scratch, shake, paw }
    /// What a husky does by itself inside the moves every animal has. Follows the clock of the move, so nothing else needs to know.
    public Trick trick => !husky ? Trick.none : TrickAt(out _, out _);
    Trick TrickAt(out float at, out float length)
    {
        float s = act == Act.sit ? t % 10 : t; at = length = 0; if (reach || carry) return Trick.none;
        if (lab && act == Act.paw) { at = t; length = 2.6f; return Trick.paw; }
        bool In(float from, float to, out float a, out float l) { a = s - from; l = to - from; return a >= 0 && a < l; }
        if (act == Act.idle && In(2.2f, 4.6f, out at, out length)) return Trick.tilt;
        if (lab && act == Act.sit && In(1.2f, 3.8f, out at, out length)) { length = 2.6f; return Trick.paw; }
        if (act == Act.sit && In(1.2f, 3.6f, out at, out length)) return Trick.tilt;
        if (act == Act.sit && In(5, 7.2f, out at, out length) || act == Act.scratch && In(0.15f, 2.4f, out at, out length)) return Trick.scratch;
        if (act == Act.sit && In(7.4f, 8.2f, out at, out length) || act == Act.wake && In(0.15f, 0.9f, out at, out length)) return Trick.shake;
        return Trick.none;
    }
    public Plaything toys = Plaything.yarn, toy = Plaything.yarn;     // what it may play with, and the toy in use
    public float toyTime, toyShow;      // it pops in, and shrinks away when play stops

    public bool finished => act.Duration() is float d && t >= d;

    public void play(Act a, bool restart = false)
    {
        if (a == act && !restart) return;
        // A kick of squash and stretch sells the change of move.
        if (act == Act.run && (a == Act.idle || a == Act.walk) || act == Act.roll) motion.squash -= 2.6f;
        else if (a == Act.run) motion.squash -= 1.6f;
        else if (a == Act.sit || a == Act.sleep) motion.squash -= 1.4f;
        else if (a == Act.meow || a == Act.purr) motion.squash += 1.8f;
        else if (a == Act.bothPaws) motion.squash += 2.4f;
        else if (a == Act.stretch || a == Act.wake) motion.squash += 1;
        else if (a == Act.tantrum) motion.squash += 2.4f;
        act = a; t = 0;
        if (a == Act.roll) { rollAngle = 0; rollUntil = 1.5f; }
        if (a == Act.play) toy = toys.Pick(husky);
    }
    public void seek(float x) { t = x; toyTime = x; toyShow = act == Act.play ? 1 : 0; time = x; phase = x * gait; rollAngle = x * rollSpeed; pose = target(); motion = default; pant = Pants ? 1 : 0; }

    public void step(float dt)
    {
        time += dt;
        // While the button is held, freeze the tap at the moment of contact.
        if (held && (act == Act.leftPaw || act == Act.rightPaw || act == Act.bothPaws) && t > 0.16f) t = 0.16f; else t += dt;
        if (held && act == Act.dig && t > 1.15f) t -= 2 / Strokes;       // digs on while the wheel is held down
        if (held && act == Act.paw && t > 1.8f) t -= 2 * PI / 8;       // keeps the paw up while the wheel is held
        if (act.Duration() is float d && t > d) t = d;
        if (act == Act.play) toyTime = t;
        if (carry) { toy = Plaything.ball; toyTime = 4; toyShow = 1; } else toyShow += ((act == Act.play ? 1 : 0) - toyShow) * (1 - (float)Math.Exp(-(act == Act.play ? 9 : 16) * dt));
        phase = frac(phase + gait * dt);
        pant += ((Pants ? 1 : 0) - pant) * (1 - (float)Math.Exp(-12 * dt));
        if (act == Act.roll && husky && t > rollUntil) rollAngle += (2 * PI * (float)Math.Round((rollAngle - PI) / (2 * PI)) + PI - rollAngle) * (1 - (float)Math.Exp(-9 * dt));
        else if (act == Act.roll) rollAngle += rollSpeed * dt;
        if (time > blinkAt + 0.16f) blinkAt = time + (float)random(1.8, 4.5);
        if (time > twitchAt + 0.25f) twitchAt = time + (float)random(2.5, 6);
        float rate = 19;
        switch (act)
        {
            case Act.leftPaw: case Act.rightPaw: case Act.bothPaws: rate = 46; break;
            case Act.walk: case Act.run: case Act.drag: case Act.roll: case Act.sniff: case Act.tantrum: case Act.flop: rate = 34; break;
            case Act.dig: rate = 48; break;
            case Act.sleep when husky && t > DreamsAfter + 1.2f: rate = 28; break;
            case Act.sleep: case Act.sit: case Act.loading: rate = 11; break;
            case Act.play: rate = 24; break;
        }
        if (trick == Trick.scratch || trick == Trick.shake || husky && act == Act.purr) rate = 32; else if (reach) rate = 26;
        // Whole-body rotations wrap, so unwind them before blending back.
        if (act != Act.roll && abs(pose.rollY) > PI) { pose.rollY = wrapAngle(pose.rollY); motion.rollY = 0; }
        if (husky && act != Act.roll && act != Act.fall && abs(pose.rollX) > PI) { pose.rollX = wrapAngle(pose.rollX); motion.rollX = 0; }
        var goal = target();
        Pose.Spring(ref pose, ref motion, goal, rate, min(dt, 0.05f));
        if (act == Act.roll) { pose.rollY = goal.rollY; motion.rollY = 0; if (husky) { pose.rollX = goal.rollX; motion.rollX = 0; } }
        pose.squash = clamp(pose.squash, -0.22f, 0.2f); pose.eyeOpen = clamp01(pose.eyeOpen); pose.mouth = max(0, pose.mouth); pose.tuck = clamp01(pose.tuck);
        pose.earBack = clamp(pose.earBack, -0.15f, 1);
        if (act != Act.roll) { pose.tailUp = max(-0.35f, pose.tailUp); pose.tailCurl = max(-0.12f, pose.tailCurl); }
    }

    public EyeMode eyes
    {
        get
        {
            if (trick == Trick.scratch) return EyeMode.happy;
            if (trick == Trick.shake) return EyeMode.closed;
            if (Dead) return EyeMode.closed;
            switch (act)
            {
                case Act.beg: return EyeMode.open;
                case Act.flop: return t > 1 ? EyeMode.happy : EyeMode.open;
                case Act.howl: return t > 0.25f && t < 3.55f ? EyeMode.closed : EyeMode.open;
                case Act.yawn: return t > 0.35f && t < 1.6f ? EyeMode.closed : EyeMode.open;
                case Act.tantrum: return Talk(t) > 0.25f ? EyeMode.closed : EyeMode.open;
                case Act.sleep: return t > 0.8f ? EyeMode.closed : EyeMode.open;
                case Act.purr: case Act.meow: return EyeMode.happy;
                case Act.fall: return EyeMode.dizzy;
                case Act.play: return toy.Happy(t) ? EyeMode.happy : EyeMode.open;
                case Act.wake: return t < 0.55f ? EyeMode.closed : EyeMode.open;
                case Act.stretch: return t > 0.35f && t < 0.95f ? EyeMode.closed : EyeMode.open;
                default: return EyeMode.open;
            }
        }
    }
    /// Extra turn on top of the heading (spinning, turning while purring).
    public float spin => act == Act.purr && !husky ? smooth(t / 2) * 2 * PI : act == Act.fall ? smooth(t / 0.8f) * 4 * PI : 0;
    float viewSide => cos(heading) <= 0 ? 1 : -1;

    V3 foot(float p, float amp, float lift) {
        p = frac(p);
        if (p < 0.55f) { return new V3(amp * (1 - 2 * p / 0.55f), 0, 0); }
        float q = (p - 0.55f) / 0.45f;
        return new V3(amp * (-1 + 2 * smooth(q)), 0, lift * sin(PI * q));
    }

    /// How open a husky's mouth is: two barks, in time with voice-husky*.wav (0 and 0.36 s).
    public static float Bark(float t) => t <= 0 ? 0 : t < .24f ? sin(PI * t / .24f) : t > .36f && t < .60f ? sin(PI * (t - .36f) / .24f) : 0;
    /// The syllables of a husky's complaint, in time with tantrum.wav: when each starts, and how long it is.
    static readonly (float at, float length)[] Words = { (.35f, .30f), (.70f, .26f), (1.0f, .28f), (1.35f, .55f), (2.0f, .25f), (2.3f, .28f), (2.65f, .65f) };
    public static float Talk(float t) { foreach (var w in Words) if (t > w.at && t < w.at + w.length) return sin(PI * (t - w.at) / w.length); return 0; }
    /// Digging: strokes per second of each front paw, and when it stops.
    public const float Strokes = 4.5f, DigFrom = 0.12f, DigTo = 1.3f;
    void Dog(ref Pose p)
    {
        bool glad = act == Act.meow || act == Act.purr || act == Act.play;
        if (act == Act.meow) { float k = Bark(t); p.head.z += 3 * (k - p.mouth); p.headPitch += .3f * (k - p.mouth); p.mouth = k; }
        else if (Pants) { float k = sin(time * 8); p.mouth = .30f + .10f * k; p.squash += .012f * k; }
        bool seated = act == Act.sit || act == Act.scratch || act == Act.howl || act == Act.yawn || act == Act.paw || act == Act.beg;
        if (glad || seated || act == Act.idle || act == Act.wake || act == Act.walk) { p.tailUp = .75f; p.tailCurl = .42f; p.tailSide = sin(time * (glad ? 9 : 4)) * (act == Act.walk ? .2f : .38f); p.tailSideCurl = 0; }
        if (seated) { p.tailUp = .45f; p.tailCurl = .26f; p.tailSide += .75f * viewSide; }      // beside the dog, not behind its back
        if (lab)                // carries its tail straight out behind, and it is never quite still
        {
            if (glad || act == Act.idle || act == Act.wake || act == Act.walk) { p.tailUp = glad ? 0.42f : 0.28f; p.tailCurl = 0.05f; p.tailSide = sin(time * (glad ? 13 : act == Act.walk ? 7 : 5)) * (glad ? 0.75f : 0.42f); p.tailSideCurl = 0.10f * sin(time * (glad ? 13 : 5) - 0.9f); }
            if (act == Act.run) { p.tailUp = 0.30f + 0.10f * cos(phase * 2 * PI); p.tailCurl = 0.03f; }
            if (seated) { p.tailUp = -0.05f; p.tailCurl = 0.03f; p.tailSide = 0.95f * viewSide + 0.42f * sin(time * 8); p.tailSideCurl = 0.10f * sin(time * 8 - 0.9f); }     // sweeps the floor
        }
        if (act == Act.purr)        // petted: a dog does not purr or turn around, it stands still and wags its tail so hard that the hips go along
        {
            float w = sin(time * 15), late = sin(time * 15 - 0.8f); var r = Pose.Rest; p.fl = r.fl; p.fr = r.fr; p.hl = r.hl; p.hr = r.hr;
            p.hip.y = 5.5f * w; p.chest.y = -1.8f * w; p.head.y = -1.5f * w; p.headRoll = 0.07f * w; p.headPitch = 0.30f; p.earBack = 0.35f; p.tailSide = 0.95f * late; p.tailUp = lab ? 0.40f : 0.7f; if (lab) { p.hip.y *= 1.35f; p.chest.y *= 1.6f; }
        }
        if (act == Act.howl)        // nose to the sky, ears laid back, and one long note
        {
            float k = smooth(t / 0.4f) * (1 - smooth((t - 3.4f) / 0.4f)), sing = k * sin(t * 24);
            p.head += new V3(-6 * k, 0, 1.5f * k + 0.3f * sing); p.chest.z += 1.5f * k; p.headPitch += 0.95f * k; p.headYaw *= 1 - 0.3f * k; p.earBack = 0.75f * k; p.mouth = 0.62f * k + 0.05f * sing; p.squash += 0.03f * k; p.tailSideCurl = 0;
        }
        switch (act)
        {
        case Act.beg:           // sits up on its haunches and begs, paws dangling
        {
            float k = smooth(t / 0.4f) * (1 - smooth((t - 3.4f) / 0.4f)), b = sin(t * 9) * k, sway = sin(t * 3.1f) * k;
            p.hip = V3.Mix(p.hip, new V3(-6, 0, 18), k); p.chest = V3.Mix(p.chest, new V3(-3, 1.2f * sway, 46), k); p.head = V3.Mix(p.head, new V3(3, 2 * sway, 72), k);
            p.fl = V3.Mix(p.fl, new V3(13, 7, 42 + 3 * b), k); p.fr = V3.Mix(p.fr, new V3(13, -7, 42 - 3 * b), k);
            p.headPitch = 0.24f + 0.14f * k; p.headRoll = 0.20f * sway; p.earBack = 0.12f * k; p.mouth = 0.10f + 0.05f * b;
            break;
        }
        case Act.flop:          // flops down flat, hind legs straight out behind: the "sploot"
        {
            float k = smooth(t / 0.45f), b = sin(time * 2.2f); var r = Pose.Rest; p = r;
            p.hip = V3.Mix(r.hip, new V3(-16, 0, 12.5f + 0.4f * b), k); p.chest = V3.Mix(r.chest, new V3(11, 0, 14 + 0.5f * b), k); p.head = V3.Mix(r.head, new V3(27, 0, 25 + 0.7f * b), k);
            p.fl = V3.Mix(r.fl, new V3(33, 9, 5), k); p.fr = V3.Mix(r.fr, new V3(33, -9, 5), k); p.hl = V3.Mix(r.hl, new V3(-37, 11, 5), k); p.hr = V3.Mix(r.hr, new V3(-37, -11, 5), k);
            p.headPitch = 0.24f - 0.16f * k; p.headYaw = 0.25f * viewSide * k; p.headRoll = 0.10f * viewSide * k; p.mouth = 0.26f + 0.06f * sin(time * 8);
            p.tailBase = new V3(-12, 0, 7 - 7 * k); p.tailUp = 0.05f; p.tailCurl = 0.03f; p.tailSide = 0.55f * sin(time * 9); p.tailSideCurl = 0;
            break;
        }
        case Act.dig:           // front end down, one paw after the other, tail in the air
        {
            float on = smooth((t - DigFrom) / 0.1f) * (1 - smooth((t - DigTo) / 0.15f)), beat = sin(t * Strokes * 4 * PI);
            p.hip = new V3(-15, 0, 36 + 0.8f * beat * on); p.chest = new V3(10, 0, 27 + 1.0f * beat * on); p.head = new V3(21, 0, 47 + 1.6f * beat * on); p.headPitch = -0.22f; p.headRoll = 0.06f * sin(t * Strokes * 2 * PI) * on; p.earBack = 0.25f; p.mouth = 0.22f;
            V3 Paw(float q) { q = frac(q); float back = smooth(q / 0.5f), up = q > 0.5f ? sin((q - 0.5f) * 2 * PI) : 0; return new V3(q < 0.5f ? 42 - 20 * back : 22 + 20 * smooth((q - 0.5f) * 2), 0, 5 + 17 * up); }
            p.fl = V3.Mix(new V3(30, 6, 5), Paw(t * Strokes) + new V3(0, 6, 0), on); p.fr = V3.Mix(new V3(30, -6, 5), Paw(t * Strokes + 0.5f) + new V3(0, -6, 0), on);
            p.tailUp = lab ? 0.75f : 1; p.tailCurl = lab ? 0.04f : 0.35f; p.tailSide = 0.5f * sin(time * 14);
            break;
        }
        case Act.sniff:         // follows a trail
            p.hip.z += 1; p.chest.z -= 7; p.chest.x += 2; p.head = new V3(32 + p.head.x - 23, 5 * sin(time * 2.1f), 33 + 0.6f * sin(time * 34)); p.headPitch = -0.55f + 0.03f * sin(time * 34); p.headYaw = 0.22f * sin(time * 2.1f); p.earBack = -0.08f; p.mouth = 0;
            p.tailUp = lab ? 0.42f : 0.8f; p.tailCurl = lab ? 0.03f : 0.38f; p.tailSide = 0.35f * sin(time * 6);
        break; case Act.yawn:   // leans back, opens wide, curls up at the end and licks its lips
        {
            float k = smooth((t - 0.15f) / 0.55f) * (1 - smooth((t - 1.35f) / 0.3f)), lick = max(0, sin((t - 1.6f) * 5 * PI)) * (t > 1.6f ? 1 : 0);
            p.head += new V3(-3 * k, 0, 2.5f * k); p.chest.z += 1.5f * k; p.headPitch += 0.42f * k; p.headRoll = 0.12f * k * viewSide; p.headYaw *= 1 - 0.35f * k; p.earBack = 0.9f * k; p.squash += 0.05f * k; p.mouth = 0.95f * k + 0.03f * k * sin(t * 40) + 0.12f * lick;
            break;
        }
        case Act.tantrum:       // sits up and tells you off, stamping its feet, then turns its nose away
        {
            float say = Talk(t), on = smooth((t - 0.2f) / 0.2f) * (1 - smooth((t - 3.3f) / 0.2f)), side = sin((t - 0.35f) * 2 * PI * 1.5f), w = (t - 0.2f) * 2 * PI * 2.9f, off = smooth((t - 3.3f) / 0.25f);
            p.mouth = 0.9f * say; p.head += new V3(-4 * say, 4 * side * on, 3.5f * say - 2 * on); p.headPitch = 0.12f + 0.62f * say * on + 0.3f * off; p.headRoll = 0.24f * side * on; p.headYaw += 0.22f * side * on - 0.75f * viewSide * off; p.earBack = 0.8f * on + 0.3f * off;
            p.fl.z += 15 * max(0, sin(w)) * on; p.fr.z += 15 * max(0, -sin(w)) * on; p.fl.x += 5 * max(0, sin(w)) * on; p.fr.x += 5 * max(0, -sin(w)) * on; p.chest.z += 1.6f * abs(sin(w)) * on; p.squash += 0.05f * say;
            p.tailUp = 0.45f; p.tailCurl = 0.26f; p.tailSideCurl = 0; p.tailSide = (0.75f + 0.45f * on * sin(t * 17)) * viewSide;
            break;
        }
        case Act.sleep when t > DreamsAfter:       // on its side, running after something
        {
            float k = Dream, b = sin(time * 1.6f), w = time * 15, q = viewSide;
            p = Pose.Rest; p.rollX = 1.42f * q; p.lift = -16; p.hip = new V3(-15, 0, 30); p.chest = new V3(12, 0, 30); p.head = new V3(34, 0, 33); p.hipR = 15 + 0.6f * b; p.chestR = 14.5f + 0.6f * b; p.headPitch = -0.62f; p.headYaw = 0.12f * k * sin(w * 0.5f);
            p.fl = new V3(21 + 7 * k * sin(w), 7, 7 + 3 * k * cos(w)); p.fr = new V3(17 - 7 * k * sin(w), -7, 9 - 3 * k * cos(w)); p.hl = new V3(-22 - 6 * k * sin(w + 1), 7, 7 + 3 * k * cos(w + 1)); p.hr = new V3(-17 + 6 * k * sin(w + 1), -7, 9 - 3 * k * cos(w + 1));
            p.mouth = 0.14f * k * max(0, sin(w * 0.7f)); p.earBack = 0.2f + 0.35f * k * max(0, sin(w * 0.6f)); p.tailUp = 0.05f; p.tailCurl = 0.05f; p.tailSide = 0.25f * q + 0.15f * k * sin(w * 0.8f); p.tailWave = 0;
            break;
        }
        }
        if (reach)              // the same as picking up its toy, see Toys
        {
            p.hip = new V3(-13, 0, 35); p.chest = new V3(18, 0, 26); p.head = new V3(40, 0, 36); p.headPitch = -0.62f; p.headYaw = p.headRoll = 0; p.mouth = carry ? 0.45f : 0.95f;
            p.fl = new V3(24, 7, 5); p.fr = new V3(19, -7, 5); p.hl = Pose.Rest.hl; p.hr = Pose.Rest.hr;
        }
        else if (carry) { p.mouth = 0.45f; p.headPitch = max(p.headPitch, 0.1f); p.earBack = min(p.earBack, 0.2f); }
        if (act == Act.roll)        // over its back like a log, and then it plays dead with its paws in the air
        {
            float up = max(0, -cos(rollAngle)), paw = 14 - 15 * up, limp = Dead ? sin(time * 2.2f) * 0.5f : sin(t * 14) * 1.5f;
            p = Pose.Rest; p.rollX = rollAngle; p.lift = -8; p.hip = new V3(-14, 0, 23); p.chest = new V3(12, 0, 23); p.head = new V3(32, 0, 25 + 5 * up);
            p.headPitch = -0.15f - 0.55f * up; p.headYaw = 0.35f * viewSide * up; p.earBack = 0.3f; p.mouth = Dead ? 0.35f : 0.25f;
            p.fl = new V3(17 + limp, 8, paw); p.fr = new V3(14 - limp, -8, paw + 2 * up); p.hl = new V3(-20 - limp, 8, paw); p.hr = new V3(-16 + limp, -8, paw + 2 * up);
            p.tailBase = new V3(-12, 0, 0); p.tailUp = 0; p.tailCurl = 0.05f; p.tailSide = 0.3f * viewSide; p.tailWave = 0;
        }
        switch (TrickAt(out float at, out float length))
        {
        case Trick.tilt:        // "what is that?": first one way, then the other
            p.headRoll = (at < length * 0.5f ? 0.5f : -0.5f) * viewSide; p.head.y += p.headRoll * -5; p.headPitch += 0.08f; p.earBack = -0.12f;
        break; case Trick.paw:          // "shake hands": lifts the paw nearest to you, holds it out, and lets you shake it
        {
            float on = smooth(at / 0.35f) * (1 - smooth((at - length + 0.35f) / 0.35f)), up = sin(at * 8) * on;
            if (viewSide > 0) p.fl = V3.Mix(p.fl, new V3(29, 13, 33 + 4 * up), on); else p.fr = V3.Mix(p.fr, new V3(29, -13, 33 + 4 * up), on);
            p.chest.y -= 2.5f * viewSide * on; p.head.y -= 2 * viewSide * on; p.headRoll = 0.16f * viewSide * on; p.headPitch += 0.05f * on; p.earBack = -0.05f * on; p.mouth = 0.22f;
            break;
        }
        case Trick.scratch:      // the hind leg nearest to you goes for the ear
            // Leans on the other haunch with both front paws planted wide, and brings the ear down to the paw. The knee sticks out, see Rig.Leg.
            float side = viewSide, beat = sin(at * 30);
            p.hip = new V3(-9, side * -4, 16); p.chest = new V3(6, side * -5, 33 + 0.4f * beat); p.head = new V3(13, side * -1, 54 + 0.6f * beat);
            p.headRoll = -0.62f * side + 0.03f * beat; p.headYaw += 0.10f * side; p.headPitch = 0.16f; p.earBack = 0.30f + 0.18f * beat; p.mouth = 0.18f;
            p.fl = new V3(17, side > 0 ? 4 : 10, 5); p.fr = new V3(17, side > 0 ? -10 : -4, 5);
            var paw = p.head + new V3(-8 + 4.5f * beat, side * 19, -6 + 6 * beat);
            if (side > 0) p.hl = paw; else p.hr = paw;
            p.tailUp = -0.05f; p.tailCurl = 0.05f; p.tailSide = -1.25f * side + 0.06f * beat;
        break; case Trick.shake:        // from the nose to the tail, each part a little later
            float k = sin(PI * clamp01(at / length)), w1 = at * 30;
            p.headRoll = 0.75f * k * sin(w1); p.head.y += 3 * k * sin(w1); p.chest.y += 3 * k * sin(w1 - 0.9f); p.hip.y += 3 * k * sin(w1 - 1.8f);
            p.earBack = 0.35f + 0.35f * k * sin(w1); p.tailSide = 0.8f * k * sin(w1 - 2.6f);
        break;
        }
    }

    Pose target() {
        var p = Pose.Rest;
        float breathe = sin(time * 2.4f);
        switch (act) {
        case Act.idle: case Act.purr: case Act.meow: case Act.leftPaw: case Act.rightPaw: case Act.bothPaws:
            p.head.z += breathe * 0.7f; p.chest.z += breathe * 0.4f;
            p.tailUp += sin(time * 1.7f) * 0.14f; p.tailCurl += sin(time * 1.7f - 0.9f) * 0.1f; p.tailSide = sin(time * 1.1f) * 0.3f;
        break; case Act.walk: case Act.sniff: walk(ref p);
        break; case Act.run: run(ref p);
        break; case Act.sit: case Act.scratch: case Act.howl: case Act.yawn: case Act.tantrum: case Act.paw: case Act.beg: sit(ref p);
        break; case Act.play: toy.Pose(ref p, t);
        break; case Act.loading:
            sit(ref p);
            p.headRoll = sin(time * 2.6f) * 0.2f; p.head.y = -sin(time * 2.6f) * 2.5f;
        break; case Act.sleep:
            if (t < 0.45f) { sit(ref p); } else { loaf(ref p); }
        break; case Act.wake:
            if (t < 0.12f) { loaf(ref p); } else if (t < 0.65f) { bow(ref p); }
        break; case Act.stretch: if (t < 1.1f) { bow(ref p); p.tailUp += sin(time * 6) * 0.1f; }
        break; case Act.drag:
            walk(ref p);
            V3 hl = p.hl, hr = p.hr;
            bow(ref p);
            p.hl = hl; p.hr = hr;
            p.hip = new V3(-13, 0, 35); p.chest = new V3(15, 0, 24); p.head = new V3(25, 0, 41);
            p.fl = new V3(32, 5, 7); p.fr = new V3(32, -5, 7);
        break; case Act.roll:
            p.hip = new V3(-6, 0, 21); p.chest = new V3(6, 0, 23); p.head = new V3(9, 0, 27); p.hipR = 18.5f; p.chestR = 18;
            p.fl = new V3(12, 5, 11); p.fr = new V3(12, -5, 11); p.hl = new V3(3, 7, 7); p.hr = new V3(3, -7, 7);
            p.headPitch = -0.7f; p.earBack = 0.8f; p.tuck = 1; p.tailBase = new V3(-13, 0, -4); p.tailUp = -1.2f; p.tailCurl = 0.62f; p.tailWave = 0;
            p.rollY = rollAngle;
        break; case Act.fall:
            p.tailUp = 0.5f;
            if (t < 0.8f) {
                run(ref p); p.head.z += 4;
            } else if (t < 2.15f) {
                float k = sin(time * 9) * 1.5f;
                p.rollX = PI * 0.9f; p.lift = 2;
                p.hip = new V3(-16, 0, 33); p.chest = new V3(12, 0, 34); p.head = new V3(34, 0, 37); p.headPitch = -0.85f; p.headYaw = 0.35f * viewSide;
                p.fl = new V3(14 + k, 8, 1); p.fr = new V3(10 - k, -8, 1); p.hl = new V3(-20 - k, 8, 1); p.hr = new V3(-16 + k, -8, 1);
                p.tailUp = 0; p.tailCurl = 0.02f;
            } else { loaf(ref p); p.head.z += 8; }
        break;
        }

        switch (act) {
        case Act.leftPaw: case Act.rightPaw: case Act.bothPaws:
            bool both = act == Act.bothPaws; float hit = 0.07f;
            if (t < hit) {   // lift the paw
                var up = new V3(25, 0, 32);
                p.squash = 0.07f;
                if (both) { p.lift = 9; p.fl = up + new V3(4, 6, -6); p.fr = up + new V3(4, -6, -6); p.chest.z += 6; p.head += new V3(0, 0, 5); }
                else {
                    p.chest += new V3(0, 0, 4); p.head += new V3(-2, 0, 4);
                    if (act == Act.leftPaw) { p.fl = up + new V3(0, 7, 0); } else { p.fr = up + new V3(0, -7, 0); }
                }
            } else if (t < 0.3f) {   // and slap it down on the pointer
                p.chest = new V3(16, 0, 26); p.head = new V3(28, 0, 45); p.headPitch = 0.05f;
                if (both || act == Act.leftPaw) { p.fl = new V3(32, 4, 5); }
                if (both || act == Act.rightPaw) { p.fr = new V3(32, -4, 5); }
                p.tailUp = 1.5f; p.squash = both ? -0.12f : -0.07f;
            }
        break; case Act.meow:
            float k = smooth(t / 0.12f) * (1 - smooth((t - 0.8f) / 0.25f));
            p.squash = 0.07f * k; p.headPitch = 0.24f + 0.3f * k; p.head.z += 3 * k; p.mouth = k; p.earBack = 0.35f * k;
        break; case Act.purr:
            p.head.y = sin(time * 40) * 0.5f; p.hip.y = -sin(time * 40) * 0.5f; p.headPitch = 0.22f;
            float f = phase * 1;
            p.fl += foot(f, 3, 4); p.hr += foot(f, 3, 4); p.fr += foot(f + 0.5f, 3, 4); p.hl += foot(f + 0.5f, 3, 4);
        break; default: break;
        }

        // At rest, look towards the person at the screen, and keep the resting tail on the visible side.
        float look = wrapAngle(-PI / 2 - heading);
        switch (act) {
        case Act.sit: case Act.scratch: case Act.howl: case Act.yawn: case Act.tantrum: case Act.paw: case Act.beg: case Act.loading: case Act.sleep: p.headYaw = max(-0.5f, min(0.5f, look)); p.tailSide *= viewSide; p.tailSideCurl *= viewSide;
        break; case Act.idle: p.headYaw = max(-0.25f, min(0.25f, look));
        break; default: break;
        }
        if (act == Act.idle || act == Act.walk || act == Act.run || act == Act.sniff) {
            float lean = push * 6, bend = max(-1, min(1, turnRate * 0.09f));
            p.chest.x -= lean * 0.4f; p.head.x -= lean; p.head.z -= abs(lean) * 0.3f; p.hip.z -= max(0, -lean) * 0.6f; p.earBack += max(0, push) * 0.5f;
            p.tailUp -= push * 0.12f; p.tailSide -= bend * 0.8f; p.tailSideCurl -= bend * 0.05f;
            p.headYaw += bend * 0.35f; p.headRoll -= bend * 0.16f; p.head.y += bend * 3; p.hip.y -= bend * 2;
        }
        if (act == Act.idle || act == Act.sit || act == Act.walk || act == Act.loading || act == Act.play) {
            if (time > blinkAt) { p.eyeOpen = 0; }
            if (time > twitchAt) { p.earBack += 0.3f; }
        }
        if (husky) Dog(ref p);
        return p;
    }

    void walk(ref Pose p) {
        float a = 11, w = phase * 2 * PI;
        p.fl += foot(phase, a, 8); p.hr += foot(phase + 0.08f, a, 7); p.fr += foot(phase + 0.5f, a, 8); p.hl += foot(phase + 0.58f, a, 7);
        float bob = sin(w * 2) * 1.6f;
        p.hip.z += bob; p.chest.z -= bob * 0.6f; p.head.z -= bob * 0.5f; p.head.x += sin(w * 2 + 0.6f) * 0.9f;
        p.hip.y = sin(w) * 1.2f; p.chest.y = -sin(w) * 1;
        p.tailUp = 0.95f + sin(w * 2) * 0.07f; p.tailSide = sin(w) * 0.32f; p.tailCurl = 0.15f; p.tailWave = 0.14f; p.squash = sin(w * 2 + 0.5f) * 0.022f; p.headRoll = sin(w) * 0.045f;
    }
    void run(ref Pose p) {
        float w = phase * 2 * PI, s = sin(w), c = cos(w);
        p.hip = new V3(-18 - s * 4, 0, 29 + c * 4); p.chest = new V3(12 + s * 4, 0, 30 - c * 3); p.head = new V3(27 + s * 3, 0, 50 - c * 2.5f);
        p.lift = max(0, s) * 7;
        p.fl = new V3(14 + s * 20, 6, 5 + max(0, c) * 9); p.fr = new V3(14 + sin(w - 0.5f) * 20, -6, 5 + max(0, cos(w - 0.5f)) * 9);
        p.hl = new V3(-17 - s * 19, 6.5f, 5 + max(0, -c) * 7); p.hr = new V3(-17 - sin(w - 0.4f) * 19, -6.5f, 5 + max(0, -cos(w - 0.4f)) * 7);
        p.squash = s * 0.05f; p.tailUp = 0.6f + c * 0.2f; p.tailCurl = 0.07f + s * 0.05f; p.tailWave = 0.16f; p.earBack = 0.35f; p.hipR = 13.5f; p.chestR = 12.5f;
    }
    void sit(ref Pose p) {
        float b = sin(time * 2.1f);
        p.hip = new V3(-8, 0, 17); p.chest = new V3(4, 0, 38 + b * 0.5f); p.head = new V3(9, 0, 63 + b * 0.8f); p.hipR = 18.5f + b * 0.2f; p.chestR = 14.5f;
        p.fl = new V3(12, 5, 5); p.fr = new V3(12, -5, 5); p.hl = new V3(5, 11, 5); p.hr = new V3(5, -11, 5);
        p.tailBase = new V3(-13, 0, -10); p.tailUp = -0.1f; p.tailCurl = 0.07f + max(0, sin(time * 1.3f)) * 0.09f;
        p.tailSide = 0.85f + sin(time * 0.9f) * 0.12f; p.tailSideCurl = 0.25f + sin(time * 0.9f - 0.8f) * 0.07f; p.tailWave = 0;
    }
    void loaf(ref Pose p) {
        float b = sin(time * 1.6f);
        p.hip = new V3(-12, 0, 15 + b * 0.5f); p.chest = new V3(6, 0, 14); p.head = new V3(17, 3, 20 + b * 0.5f); p.hipR = 16 + b * 0.5f; p.chestR = 14;
        p.fl = new V3(14, 7, 5); p.fr = new V3(14, -7, 5); p.hl = new V3(-6, 11, 5); p.hr = new V3(-6, -11, 5);
        p.headPitch = 0.1f; p.headRoll = 0.13f; p.tailBase = new V3(-13, 0, -9); p.tailUp = 0; p.tailCurl = 0; p.tailSide = 1; p.tailSideCurl = 0.42f; p.tailWave = 0;
    }
    void bow(ref Pose p) {
        p.hip = new V3(-14, 0, 37); p.chest = new V3(15, 0, 19); p.head = new V3(24, 0, 34); p.headPitch = 0.2f;
        p.fl = new V3(35, 6, 5); p.fr = new V3(35, -6, 5); p.tailUp = 1.2f; p.tailCurl = 0.1f;
    }
}
