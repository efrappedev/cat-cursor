import AppKit
import Metal
import QuartzCore

private let shaderSource = """
#include <metal_stdlib>
using namespace metal;
struct Prim { float4 a, b, sh, up, info; };
struct U { float4 view, headC, headF, headL, headU, fur, fur2, eye, pupil, outline, line, inner, acc, p1, p2, p3; };
struct V { float4 pos [[position]]; };
vertex V vs(uint i [[vertex_id]]) { float2 p = float2((i << 1) & 2, i & 2); V o; o.pos = float4(p * 2 - 1, 0, 1); return o; }

static float cross2(float2 a, float2 b) { return a.x * b.y - a.y * b.x; }
// Exact distance to a capsule whose ends have different radii.
static float cone(float2 p, float2 a, float2 b, float ra, float rb) {
    float2 ba = b - a; float l2 = dot(ba, ba), dr = ra - rb;
    if (l2 <= dr * dr + 1e-4) return min(length(p - a) - ra, length(p - b) - rb);
    float l = sqrt(l2); float2 d = ba / l, q = p - a; float2 w = float2(abs(cross2(d, q)), dot(d, q));
    float s = dr / l, c = sqrt(1 - s * s), k = dot(w, float2(-s, c));
    if (k < 0) return length(w) - ra;
    if (k > c * l) return length(w - float2(0, l)) - rb;
    return dot(w, float2(c, s)) - ra;
}
static float smin(float a, float b, float k) { if (k < .01) return min(a, b); float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * .25; }
static float cover(float d, float aa) { return clamp(.5 - d / aa, 0.0, 1.0); }
static float hash(float2 p) { return fract(sin(dot(p, float2(41.3, 289.1))) * 43758.5); }

static float seg(float2 p, float2 a, float2 b) { float2 q = p - a, d = b - a; return length(q - d * clamp(dot(q, d) / max(dot(d, d), 1e-5), 0.0, 1.0)); }
static float tri(float2 p, float2 a, float2 b, float2 c) {
    float x = cross2(b - a, p - a), y = cross2(c - b, p - b), z = cross2(a - c, p - c), d = min(seg(p, a, b), min(seg(p, b, c), seg(p, c, a)));
    return (x >= 0 && y >= 0 && z >= 0) || (x <= 0 && y <= 0 && z <= 0) ? -d : d;
}

// Labrador: how far a part fades out inside its own edge. Wide where it grows out of the body, thin where it hangs free.
static float melt(float kind, float k, float back) {
    if (kind < 1.5) return 9 + kind;
    if (kind < 2.5) return mix(1.0, 11.0, back);
    if (kind < 6.5) return mix(10.0, 1.4, smoothstep(.12, .62, k));
    if (kind < 7.5) return 1.6;
    if (kind < 8.5) return mix(6.0, 1.0, smoothstep(.0, .22, k));
    if (kind < 9.5) return mix(8.0, 1.4, smoothstep(.05, .40, k));
    return 7;
}

static float4 shade(float2 at, constant U &u, constant Prim *pr) {
    float s = u.view.x, aa = 1.3 / s;
    float2 p = float2(at.x, u.view.y - at.y) / s;
    int n = int(u.view.z);
    float D = 1e3, best = -1e4, nearest = 1e3, S = 1e3, dh = 1e3, headZ = -1e4, dl = 1e3, legZ = -1e4, du = 1e3, lifted = -1e4;
    float dEar = 1e3, dEar2 = 1e3, contact = 1e3; int win = 0, near = 0; float wt = 0, nt = 0; float3 nrm = float3(0, 0, 1), sky = float3(0, 1, 0), tip = float3(0);
    for (int i = 0; i < n; i++) {
        constant Prim &q = pr[i];
        float d = cone(p, q.a.xy, q.b.xy, q.a.w, q.b.w);
        D = smin(D, d, q.up.w);
        float2 ba = q.b.xy - q.a.xy; float t = clamp(dot(p - q.a.xy, ba) / max(dot(ba, ba), 1e-3), 0.0, 1.0);
        float r = mix(q.a.w, q.b.w, t), z = mix(q.a.z, q.b.z, t);
        int part = int(q.info.x);
        if (d < nearest) { nearest = d; near = i; nt = t; }
        if (d < 0) {
            float2 off = p - mix(q.a.xy, q.b.xy, t); float h = sqrt(max(r * r - dot(off, off), 0.0));
            float zz = z + h;
            if (zz > best) { best = zz; win = i; wt = t; nrm = float3(off, h) / r; }
        }
        if (part == 3) sky = q.up.xyz;
        if (part == 9) tip = q.b.xyz;
        if (part == 2) { if (d < dh) { dh = d; headZ = z; } }
        if ((part == 4 || part == 6) && d > 0 && d < dl) { dl = d; legZ = z; }
        if ((part == 5 || part == 6) && q.info.w > .5 && d < du) { du = d; lifted = z + 4; }
        if (part == 8) { if (q.info.w > 0) dEar = min(dEar, d); else dEar2 = min(dEar2, d); }
        // The shadow lies on the ground, so it is as squashed as the ground is.
        float2 gy = float2(1, 2.1); float ds = cone(p * gy, q.sh.xy * gy, q.sh.zw * gy, q.a.w * .85, q.b.w * .85);
        S = smin(S, ds, 6); if (part == 7) contact = min(contact, ds);
    }
    if (best < -9e3) { win = near; wt = nt; }
    constant Prim &w = pr[win];
    int part = int(w.info.x), pat = int(u.p1.x);
    float T = mix(w.info.y, w.info.z, wt), dorsal = dot(nrm, w.up.xyz);
    float3 vF = u.headF.xyz, vL = u.headL.xyz, vU = u.headU.xyz;
    float2 hq = (p - u.headC.xy) / u.headC.w; float hh = 1 - dot(hq, hq);
    float3 hv = float3(hq, sqrt(max(hh, 0.0)));
    float f = dot(hv, vF), l = dot(hv, vL), uu = dot(hv, vU);
    bool isHead = part == 2 || part == 12;

    float3 at3 = float3(p, best < -9e3 ? mix(w.a.z, w.b.z, wt) : best);        // where this pixel is, in space

    float3 col = u.fur.rgb, crease = u.line.rgb; float m = 0;
    if (part <= 9 || part == 12) {
        if (pat == 1) {
            float wv = .04 * sin(dorsal * 5);
            if (part == 0 || part == 1) { float b = abs(fract((T + (part == 1 ? .1 : 0.0) + wv) * 3.4) - .5) * 2; m = smoothstep(0.0, .12, b - mix(1.02, .60, clamp(dorsal * .75 + .55, 0.0, 1.0))); }
            else if (part == 9) { float b = abs(fract(T * 5.5) - .5) * 2; m = smoothstep(.0, .15, b - .5); }
            else if (part >= 3 && part <= 6) { float b = abs(fract(T * 4 + .2) - .5) * 2; m = smoothstep(.0, .15, b - .72) * step(.2, T); }
            else if (part == 2 && hh > 0) {
                float a = max(0.0, 1 - smoothstep(.35, .95, uu));
                for (int k = -1; k <= 1; k++) { float len = k == 0 ? .30 : .42; m = max(m, (1 - smoothstep(.03, .065, abs(l - k * .2))) * smoothstep(len, len + .08, uu)); }
                if (abs(l) > .72) m = max(m, 1 - smoothstep(.03, .06, min(abs(uu - .02), abs(uu + .24))));
                (void)a;
            }
        } else if (pat == 2) {
            if (part == 0) m = smoothstep(.12, .2, -dorsal - .1);
            if (part == 1) m = smoothstep(.0, .1, -dorsal - .15);
            if (part == 7) m = 1;
            if (part == 4 || part == 6) m = smoothstep(.72, .76, T);
            if (part == 9) m = smoothstep(.74, .76, T);
            if (part == 2 && hh > 0 && f > 0) m = max(smoothstep(.0, .06, .50 - length(float2(l * .95, uu + .52))), smoothstep(0.0, .03, .10 - abs(l) - max(0.0, uu) * .12) * step(uu, .7) * step(-.5, uu) * (u.p3.z == 1 ? 0.0 : 1.0));
            if (part == 12) m = step(dorsal, .25);
        } else if (pat == 3) {
            if (part == 0) m = step(.42, sin(T * 6.5 + 1.2) * .7 + dorsal * .75);
            if (part == 2 && hh > 0) m = step(.0, l * 1.1 + uu * .55 - .28 + .06 * sin(uu * 9));
            if (part == 8) m = w.info.w > 0 ? 1 : 0;
            if (part == 9) m = step(.35, T);
            if (part == 5) m = step(T, .3);
            if (u.p3.z == 4 && part == 8) m = 1;
        } else if (pat == 4) {
            if (part >= 7 && part <= 9) m = 1;
            if (part == 4 || part == 6) m = smoothstep(.45, 1.0, T);
            if (part == 2 && hh > 0) m = 1 - smoothstep(.45, .95, length(float2(l, uu + .22)) + (f < 0 ? 1.0 : 0.0));
            if (part == 12) m = 1;
        } else if (pat == 5) {
            float2 g = part == 2 ? float2(l, uu) * 2.6 + 7 : float2(T * 4 + part * 3.1, dorsal * 2.1 + 9);
            float2 c = floor(g), o = fract(g) - .5; float r = hash(c);
            m = r > .3 ? 1 - smoothstep(.2, .28, length(o - (r - .5) * .3)) : 0;
            if (part == 2 && f > .3 && uu < .25) m = 0;
            if (part == 7) m = 0;
        } else if (pat >= 6) {                                                 // hero suit
            if (part <= 1 || (part >= 3 && part <= 7)) m = 1;
            if (part == 2 && hh > 0 && f > 0) {
                float se = aa / u.headC.w;
                if (pat == 6) m = cover(max(abs(uu - .03) - .27 + .10 * abs(l) - .05 * smoothstep(.12, .0, abs(l)), abs(l) - .93), se * 1.5);   // eye mask
                else m = 1 - cover(length(float2(l * .92, uu + .62)) - .46, se * 1.5);                       // hood, open around the mouth
            } else if (part == 2 && pat == 7) m = 1;
            if (part == 2 && pat == 6 && hh > 0 && f <= 0) m = 1 - smoothstep(.08, .12, abs(uu - .03));       // the mask's band goes round
            if (part == 8 && pat == 7) m = 1;
        }
        if (u.p3.w >= 2 && u.p3.w < 4) {
            m = 0;
            if (part == 7) m = 1;
            float raised = part == 5 || part == 6 ? w.info.w : 0;                   // a leg up at the ear shows its grey thigh and shin
            if (part == 5) m = smoothstep(.34, .48, T);
            if (part == 6) m = mix(1.0, smoothstep(.80, .88, T), raised);
            if (part == 9) m = 1 - smoothstep(16.0, 19.0, length(at3 - tip));
            if (part == 0 || part == 1 || part == 3 || part == 4 || part == 5) {    // chest and front legs: one shape in space, so no seams
                float3 rel = (at3 - pr[0].b.xyz) / 13; float high = dot(rel, sky);
                m = max(m, smoothstep(.25, .55, dot(rel, float3(u.headF.w, u.headL.w, u.headU.w)) - high * (high > 0 ? .22 : .45)));
                if (part == 5) m *= 1 - raised;
            }
            if (part == 12) m = 1;
            if (part == 2) {                                                        // mask, all the way under the chin
                float3 hn = hh > 0 ? hv : float3(normalize(hq), 0); float hf = dot(hn, vF), hu = dot(hn, vU);
                m = smoothstep(.0, .05, .76 - length(float2(dot(hn, vL) * .95, hu + .32))) * smoothstep(-.45, -.25, hf - max(hu + .3, 0.0));
            }
            if (part == 2 && hh > 0 && f > 0) {
                m = max(m, smoothstep(.0, .04, .13 - length(float2(abs(l) - .40, (uu - .36) * 1.5))));      // brows
                m = max(m, smoothstep(.0, .04, (.80 - uu) * .34 - abs(l)) * step(.2, uu));                  // blaze
            }
        }
        col = mix(col, u.fur2.rgb, clamp(m, 0.0, 1.0));
        if (u.p3.w >= 2) crease = mix(crease, u.fur2.rgb * .84, clamp(m, 0.0, 1.0));       // soft folds in white fur
        if (u.p3.w >= 2 && part == 12) col *= mix(.93, 1.0, smoothstep(-.9, .5, nrm.y));   // gives the white snout its shape
        if (pat >= 6) {                                                        // boots and belt in the cape's colour
            float ac = part == 7 ? 1.0 : (part == 4 || part == 6) ? smoothstep(.70, .74, T) : part == 0 ? 1 - smoothstep(.055, .075, abs(T - .30)) : 0.0;
            col = mix(col, u.acc.rgb, ac);
        }
        if (u.p3.z == 1 && part == 7 && pat < 6) col = u.inner.rgb;                       // fox socks
        if (u.p3.z == 3 && part == 12) col = u.fur2.rgb;                       // bear muzzle
        if (part == 8 && u.p3.w < 4 && (u.p3.z != 4 || u.p3.w >= 2)) {                                        // inside of the ear
            float d = w.info.w > 0 ? dEar : dEar2, low = u.p3.z == 3 ? 1.0 : smoothstep(.12, .5, T);
            if (u.p3.w >= 2) low = smoothstep(.65, 1.15, dot(at3 - u.headC.xyz, vU) / u.headC.w);
            col = mix(col, u.inner.rgb, cover(d + 2.9, aa * 2) * smoothstep(.15, .4, vF.z) * low);
        }
    } else if (part == 10) col = u.acc.rgb * mix(.86, 1.0, clamp(nrm.y + .7, 0.0, 1.0));
    else if (part == 11) col = float3(.985, .98, .96) * mix(.9, 1.0, clamp(nrm.y + .8, 0.0, 1.0));
    if (part == 11 && u.p2.z < 5 && u.p3.w == 1) col = float3(.95, .75, .25) * mix(.8, 1.05, clamp(nrm.y + .7, 0.0, 1.0));

    // Labrador: one coat of one colour, so every part melts into the next instead of being cut out in front of it.
    bool lab = u.p3.w >= 4; float dHead = 1e3;
    if (lab && (part <= 9 || part == 12)) {
        float3 sum = float3(0), nn = float3(0), hold = float3(u.headF.w, u.headL.w, u.headU.w); float back = smoothstep(.15, .85, -dot(hq, vF.xy)), front = melt(w.info.x, T, back), total = 0, legs = 0, body = 0, skull = 0, ref = best < -9e3 ? mix(w.a.z, w.b.z, wt) : best;
        for (int i = 0; i < n; i++) {
            constant Prim &q = pr[i]; int kind = int(q.info.x);
            if (kind == 10 || kind == 11) continue;
            float d = cone(p, q.a.xy, q.b.xy, q.a.w, q.b.w);
            float2 ba = q.b.xy - q.a.xy; float t = clamp(dot(p - q.a.xy, ba) / max(dot(ba, ba), 1e-3), 0.0, 1.0);
            float r = mix(q.a.w, q.b.w, t), z = mix(q.a.z, q.b.z, t), k = mix(q.info.y, q.info.z, t); float2 off = p - mix(q.a.xy, q.b.xy, t);
            float h = sqrt(max(r * r - dot(off, off), 0.0)); float3 nv = float3(off, h) / max(r, length(off)), at = float3(p, z + h);
            if (kind == 2 || kind == 12) dHead = min(dHead, d);
            if ((kind == 4 || kind == 6) && d > 0) legs = max(legs, (1 - smoothstep(0.0, 6.0, d)) * step(1.5, abs(float(i) - float(win))) * smoothstep(.50, .70, k) * smoothstep(-3.0, 0.0, z + 2 - ref));
            if (kind == 9 && d > 0) legs = max(legs, (1 - smoothstep(0.0, 4.5, d)) * smoothstep(.35, .6, k) * smoothstep(1.0, 5.0, z - ref) * .8);
            if (kind == 7 && d > 0) legs = max(legs, (1 - smoothstep(0.0, 4.5, d)) * step(2.5, abs(float(i) - float(win))) * smoothstep(1.0, 4.0, z - ref));
            float soft = melt(q.info.x, k, back);
            float g = (smoothstep(0.0, soft, -d) + 1e-4 * exp(-max(d, 0.0))) * exp(clamp((at.z - ref) / (1.8 + .75 * min(soft, front)), -14.0, 0.0));
            float3 rel = (at - pr[0].b.xyz) / 15; float high = dot(rel, sky), mm = 0; float3 tint = float3(1);
            if (kind <= 7) {
                mm = smoothstep(.15, 1.1, dot(rel, hold) - high * .30) * .55;
                mm = max(mm, smoothstep(.0, 1.1, -dot(nv, sky)) * .40);
                if (kind >= 3) mm = max(mm, smoothstep(.45, 1.0, k) * .40);
                tint = mix(float3(1), float3(.97, .92, .83), smoothstep(.35, 1.0, dot(nv, sky)) * (1 - smoothstep(.3, .6, kind >= 3 ? k : 0.0)));
            } else if (kind == 9) { mm = max(.22 * smoothstep(.5, 1.0, k), smoothstep(.1, 1.0, -nv.y) * .30); tint = mix(float3(1), float3(.97, .92, .83), smoothstep(.0, 1.0, nv.y)); }
            else {
                float3 e = (at - u.headC.xyz) / u.headC.w; float ef = dot(e, vF), eu = dot(e, vU);
                if (kind == 8) tint = mix(float3(.965, .905, .81), float3(.90, .80, .65), smoothstep(.75, -.75, eu));
                else {
                    mm = smoothstep(.35, 1.45, ef - eu * .75) * .80 * mix(.2, 1.0, smoothstep(-.7, .1, vF.z));
                    tint = mix(float3(1), float3(.97, .92, .83), smoothstep(.45, 1.0, eu));
                }
            }
            sum += mix(u.fur.rgb, u.fur2.rgb, mm) * tint * g; nn += nv * g; total += g; if (kind < 8) body += g; if (kind == 2 || kind == 12) skull += g;
        }
        col = sum / total; nrm = normalize(nn); body /= total;
        col *= mix(float3(1), float3(.90, .82, .70), smoothstep(-8.0, 0.0, D) * .34 * body);                 // the whole outline turns away, not each part
        col *= mix(float3(1), float3(.86, .77, .64), legs * .85 * body);                                    // a free leg throws a soft shadow behind it
        if (headZ > best && dh > 0) col *= mix(float3(1), float3(.84, .74, .61), (1 - smoothstep(0.0, 9.0, dh)) * body * smoothstep(.75, .05, -dot(normalize(hq), vF.xy)));      // and so does the head
        col *= mix(float3(.93, .90, .86), float3(1), mix(1.0, smoothstep(-.9, .2, nrm.y), skull / total * (1 - back)));
    }

    // Gently darker towards the ground, which gives light coats some volume
    col *= mix(float3(.945, .925, .90), float3(1), smoothstep(-3.0, -.6, (p.y - u.headC.y) / u.headC.w));

    // Soft crease where the head or a leg overlaps the body
    if (!lab && !isHead && part != 8 && part < 10 && headZ > best && dh > 0) col = mix(col, crease, cover(abs(dh - .5) - .3, aa) * .85 * smoothstep(.12, .4, vF.z) * smoothstep(-.35, .75, dot(normalize(p - u.headC.xy), normalize(float2(-vF.x, -.45)))));
    if (!lab && part < 8 && !isHead && legZ + 2 > best && dl < 2) col = mix(col, crease, cover(abs(dl - .4) - .25, aa) * .55);
    if (!lab && u.p3.w >= 2 && part < 8 && !isHead && lifted > best && du > 0) col = mix(col, crease * .8, cover(abs(du - .5) - .45, aa) * .9);      // the edge of a raised leg

    // Face
    if (isHead && hh > 0 && f > 0) {
        float es = .245 * u.p2.w, ex = .43;
        float2 e = float2(abs(l) - ex, uu - .03) / es; float fw = max(aa / u.headC.w / es * 1.1 / max(.3, abs(f)), .02);
        if (abs(l) < 1) {
            int mode = int(u.p1.z); float open = u.p1.w;
            if (mode == 0 && open < .25) mode = 2;
            if (mode == 0) {
                float2 g = float2(e.x, e.y / mix(.4, 1.0, open)); float r = length(g);
                if (u.p3.w >= 2) col = mix(col, u.pupil.rgb, cover(r - 1.2, fw));
                col = mix(col, u.eye.rgb, cover(r - 1, fw));
                col = mix(col, u.pupil.rgb, cover(r - u.p3.y, fw));
                float gl = u.p3.y > .8 ? .24 : .15;                              // a glint, on the same side in both eyes
                col = mix(col, float3(1), cover(length(g - float2(-.24, .30)) - gl, fw));
            } else if (mode == 3) {
                float r = length(e), a = atan2(e.y, e.x) / 6.28318 * (l > 0 ? 1 : -1);
                float sp = abs(fract(r * 2.1 - a - u.view.w * 1.5) - .5) * 2;
                col = mix(col, u.eye.rgb, cover(r - 1.05, fw) * smoothstep(.35, .6, sp));
            } else {
                float sg = mode == 1 ? 1 : -1; float2 g = float2(e.x, (e.y * sg + .45));
                float arc = max(abs(length(g) - 1) - .17, -(g.y - .25));
                float3 ec = dot(abs(u.eye.rgb - u.fur.rgb), float3(1)) > .5 && u.p3.y < .8 ? u.eye.rgb : u.pupil.rgb;
                if (dot(abs(ec - u.fur.rgb), float3(1)) < .3) ec = u.eye.rgb;
                if (u.p3.w >= 2) ec = u.pupil.rgb;
                col = mix(col, ec, cover(arc, fw));
            }
        }
        float fa = aa / u.headC.w * 1.2;
        if (u.p2.x > .03 && u.p3.w < 2) {                                                     // open mouth
            float k = u.p2.x; float2 g = float2(l, uu + .42);
            float mth = max(length(g / float2(.20, .30 * k)) - 1, (g.y - .12 * k) / .2) * .2;
            col = mix(col, float3(.66, .13, .18), cover(mth, fa));
            col = mix(col, float3(.95, .50, .52), cover(max(mth, (length((g + float2(0, .22 * k)) / float2(.13, .12)) - 1) * .12), fa));
            float tooth = max(abs(abs(l) - .09) - .035 * clamp((g.y + .02) / (.12 * k) , 0.0, 1.0), -g.y - .02);
            col = mix(col, float3(1), cover(max(tooth, mth), fa) * step(.4, k));
        }
        if (u.p2.y >= 0) {                                                      // loading spinner on the forehead
            float2 g = float2(l, uu - .52); float r = length(g), a = atan2(g.x, g.y) / 6.28318;
            float cell = floor(a * 8 + .5), ca = cell / 8 * 6.28318; float2 c = float2(sin(ca), cos(ca)) * .155;
            float on = fract(cell / 8 - u.p2.y);
            float3 sc = dot(u.fur.rgb, float3(.33)) > .5 ? float3(.1) : float3(1);
            col = mix(col, sc, cover(length(g - c) - .036, fa) * mix(.15, 1.0, on * on) * step(r, .3));
        }
    }
    if ((u.p2.z > 0 || u.p3.z == 1 || u.p3.z == 4) && isHead && vF.z > -.25) { // nose, sits on the muzzle tip
        float reach = u.p3.w >= 2 ? 1.50 : u.p3.z == 1 ? 1.34 : (u.p3.z == 4 ? 1.36 : (u.p3.z == 3 ? 1.12 : .97));
        float2 c = u.headC.xy + (vF.xy * reach - vU.xy * (reach > 1.05 ? .24 : .26)) * u.headC.w;
        float2 g = (p - c) / u.headC.w; float3 nc = reach > 1.05 ? float3(.1, .07, .07) : float3(.93, .50, .55);
        float w2 = (u.p3.w >= 4 ? .185 : reach > 1.05 ? .15 : .085) * max(.55, abs(vF.z)), h2 = u.p3.w >= 4 ? .13 : reach > 1.05 ? .11 : .06;
        col = mix(col, nc, cover((length(g / float2(w2, h2)) - 1) * h2, aa / u.headC.w));
    }

    // A husky's mouth: lips along the snout and a jaw hinged at the back, placed in space so it is right from every side.
    // Painted over everything, so the chest can never cut the tongue.
    if (u.p3.w >= 2 && vF.z > -.2 && length(p - u.headC.xy) < u.headC.w * 2.4) {
        float2 q = (p - u.headC.xy) / u.headC.w; float fa = aa / u.headC.w, k = min(1.0, u.p2.x), hang = u.p3.w - (u.p3.w >= 4 ? 4 : 2);
        float3 dark = float3(.12, .08, .09), pink = float3(.95, .50, .58), rose = float3(.80, .34, .43);
        #define AT(f, s, h) ((f) * vF.xy + (s) * vL.xy + (h) * vU.xy)
        float2 F = AT(1.42, 0, -.50), J = AT(1.28 - .22 * k, 0, -.60 - .50 * k), under = AT(1.50, 0, -.34);
        float hole = 1e3, jaw = 1e3, lip = seg(q, under, F) - .014;
        for (int sd = -1; sd <= 1; sd += 2) {
            float seen = smoothstep(-.25, .30, vF.z * .5 + sd * vL.z * .87);     // the far cheek hides behind the snout
            float side = sd * .32 * seen, back = mix(1.38, .92, seen);
            float2 C = AT(back, side, -.43), B = AT(mix(1.42, 1.22, seen), side * 1.05, -.64), M = AT(mix(1.26, 1.10, seen) - .14 * k, side * 1.05, -.68 - .46 * k), a = F, b = J;
            for (int n4 = 1; n4 <= 4; n4++) {                                    // upper lip and jaw are curves that meet at the corner
                float t = n4 / 4.0; float2 c = mix(mix(F, B, t), mix(B, C, t), t), d = mix(mix(J, M, t), mix(M, C, t), t);
                hole = min(hole, min(tri(q, a, b, d), tri(q, a, d, c))); jaw = min(jaw, seg(q, b, d) - mix(.085, .03, t)); lip = min(lip, seg(q, a, c) - .014);
                a = c; b = d;
            }
        }
        if (k > .04) {
            jaw = min(jaw, hole); hole -= .012;
            if (lab) {                                                           // the jaw is the same fur as the cheeks: only its shape outside the head has an edge
                float away = smoothstep(-.04, .10, dHead / u.headC.w); float3 chin = mix(u.fur.rgb, u.fur2.rgb, .72) * float3(.95, .93, .90);
                col = mix(col, chin, mix(smoothstep(.0, .11, -jaw), cover(jaw, fa), away)); col = mix(col, chin * float3(.84, .77, .68), cover(abs(jaw) - .008, fa) * away * .8);
            } else { col = mix(col, u.fur2.rgb * .95, cover(jaw, fa)); col = mix(col, u.fur2.rgb * .74, cover(abs(jaw) - .009, fa)); }
            D = min(D, jaw * u.headC.w);
            col = mix(col, float3(.30, .08, .12), cover(hole, fa));
            float2 root = AT(.95, 0, -.58 - .26 * k), edge = J + AT(-.06, 0, .07), end = edge + AT(.10, 0, -.27 * hang);
            col = mix(col, pink, cover(max(seg(q, root, edge) - .135, hole), fa));
            if (hang > .05) {
                float lick = seg(q, edge, end) - mix(.125, .150, clamp(dot(q - edge, end - edge) / max(dot(end - edge, end - edge), 1e-4), 0.0, 1.0));
                col = mix(col, rose, cover(lick - .014, fa) * hang); col = mix(col, pink, cover(min(lick, max(seg(q, root, edge) - .135, hole)), fa) * hang);
                col = mix(col, rose, cover(seg(q, edge, mix(edge, end, .75)) - .010, fa) * hang);
                D = min(D, (lick - .014) * u.headC.w + (1 - hang) * 3);
            }
        }
        col = mix(col, dark, cover(lip, fa));
    }

    float inside = cover(D, aa), ow = u.p1.y, rim = cover(D - ow, aa);
    float shadow = u.p3.x * (.85 * smoothstep(9.0, -12.0, S) + .75 * smoothstep(8.0, -5.0, contact));
    float halo = ow > 0 || u.p3.w < 2 ? .10 * smoothstep(ow + 3.5, ow, D) : 0;                             // keeps the white edge readable on white pages
    float4 c = float4(0, 0, 0, max(shadow, halo));
    c = c * (1 - rim) + float4(u.outline.rgb, 1) * rim;
    c = c * (1 - inside) + float4(col, 1) * inside;
    return c;
}
// Coat markings have hard edges, so pixels where the colour changes are drawn from four samples.
fragment float4 fs(V in [[stage_in]], constant U &u [[buffer(0)]], constant Prim *pr [[buffer(1)]]) {
    float4 c = shade(in.pos.xy, u, pr); float3 e = fwidth(c.rgb);
    if (max(e.x, max(e.y, e.z)) < .06) return c;
    return (shade(in.pos.xy + float2(-.125, -.375), u, pr) + shade(in.pos.xy + float2(.375, -.125), u, pr) + shade(in.pos.xy + float2(-.375, .125), u, pr) + shade(in.pos.xy + float2(.125, .375), u, pr)) * .25;
}
"""

final class Renderer {
    static let shared = Renderer()
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipe: MTLRenderPipelineState

    private init() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { fatalError("Metal is not available on this Mac") }
        device = d; queue = q
        do {
            let lib = try d.makeLibrary(source: shaderSource, options: nil)
            let pd = MTLRenderPipelineDescriptor()
            pd.vertexFunction = lib.makeFunction(name: "vs"); pd.fragmentFunction = lib.makeFunction(name: "fs")
            pd.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipe = try d.makeRenderPipelineState(descriptor: pd)
        } catch { fatalError("Shader: \(error)") }
    }

    private func encode(_ f: RigFrame, to tex: MTLTexture, scale: Float, offset: V2 = V2()) -> MTLCommandBuffer? {
        guard let cb = queue.makeCommandBuffer() else { return nil }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = tex; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .store
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        var u = f.u, prims = f.prims
        u.view.x = scale; u.view.y = Float(tex.height)
        if offset != V2() {
            for i in prims.indices {
                prims[i].a.x -= offset.x; prims[i].a.y -= offset.y; prims[i].b.x -= offset.x; prims[i].b.y -= offset.y
                prims[i].sh -= SIMD4(offset.x, offset.y, offset.x, offset.y)
            }
            u.headC.x -= offset.x; u.headC.y -= offset.y
        }
        e.setRenderPipelineState(pipe)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        let buf = device.makeBuffer(bytes: prims, length: MemoryLayout<Prim>.stride * prims.count, options: .storageModeShared)
        e.setFragmentBuffer(buf, offset: 0, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        return cb
    }

    func draw(_ f: RigFrame, in layer: CAMetalLayer) {
        guard layer.drawableSize.width > 1, let dr = layer.nextDrawable(),
              let cb = encode(f, to: dr.texture, scale: Float(layer.drawableSize.width) / canvasW) else { return }
        cb.present(dr); cb.commit()
    }

    /// Still picture. `crop` is in canvas units (origin bottom left).
    func image(_ f: RigFrame, crop: CGRect, scale: CGFloat) -> CGImage? {
        let w = Int(crop.width * scale), h = Int(crop.height * scale)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]
        td.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let tex = device.makeTexture(descriptor: td), let cb = encode(f, to: tex, scale: Float(scale), offset: V2(Float(crop.minX), Float(crop.minY))) else { return nil }
        if td.storageMode == .managed, let b = cb.makeBlitCommandEncoder() { b.synchronize(resource: tex); b.endEncoding() }
        cb.commit(); cb.waitUntilCompleted()
        var data = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&data, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let p = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
