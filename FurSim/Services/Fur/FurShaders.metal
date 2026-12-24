//
//  FurShaders.metal
//  FurSim
//
//  Every hair is a chain of FUR_NODES points moved on the GPU: Verlet integration, a pull towards
//  the direction the hair is groomed in, and a follow-the-leader pass that keeps its length.
//  The hand presses hairs down and drags them, the brush pushes them ahead of its teeth.
//  A touched hair slowly adopts the direction it was left in, so stroked fur stays stroked.
//
//  The constants of `furSimulate` define how the fur feels under the finger. They are the ones
//  of the first build; change them only on purpose. What differs from it is stability: see `calm`
//  and `random2`.
//

#include <metal_stdlib>
using namespace metal;

#include "ShaderTypes.h"

// MARK: - Helpers

/// Two independent random numbers in 0..1. Integer hash: it stays random for any hair number.
/// (A float `fract(x * 123.34)` hash runs out of precision after a few thousand hairs and then
/// returns the same value for all of them, which makes whole areas of fur jump together.)
static inline float2 random2(uint a, uint b, uint c) {
    uint3 v = uint3(a, b, c) * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return float2(float(v.x >> 8u), float(v.y >> 8u)) / 16777216.0;
}

/// The skin is the gently rounded back of a cat: a cylinder along Z.
static inline float surfaceHeight(float x, constant FurUniforms& u) {
    return -u.curvature * x * x + u.breath;
}

/// Direction of the hair at `t` (0 root .. 1 tip): it leaves the skin steeply, then lies down.
static inline float3 restDirection(float3 n, float3 groom, float t) {
    return normalize(mix(n, groom, mix(0.25, 1.0, t)));
}

// MARK: - Simulation

kernel void furReset(device FurStrand*     strands [[buffer(0)]],
                     device float4*        pos     [[buffer(1)]],
                     device float4*        prev    [[buffer(2)]],
                     constant FurUniforms& u       [[buffer(3)]],
                     uint gid [[thread_position_in_grid]])
{
    if (gid >= u.strandCount) { return; }
    FurStrand s = strands[gid];
    strands[gid].groom = s.natural;

    float3 n = s.normal.xyz;
    float3 groom = normalize(s.natural.xyz);
    float3 p = s.rootPos.xyz + n * u.breath;
    float segLen = s.rootPos.w * u.lengthScale / float(FUR_NODES - 1);

    uint base = gid * FUR_NODES;
    pos[base] = float4(p, 1.0);
    prev[base] = float4(p, 1.0);
    for (uint i = 1; i < FUR_NODES; ++i) {
        p += restDirection(n, groom, float(i) / float(FUR_NODES - 1)) * segLen;
        pos[base + i] = float4(p, 1.0);
        prev[base + i] = float4(p, 1.0);
    }
}

kernel void furSimulate(device FurStrand*     strands [[buffer(0)]],
                        device float4*        pos     [[buffer(1)]],
                        device float4*        prev    [[buffer(2)]],
                        constant FurUniforms& u       [[buffer(3)]],
                        uint gid [[thread_position_in_grid]])
{
    if (gid >= u.strandCount) { return; }

    FurStrand s = strands[gid];
    float3 n = s.normal.xyz;
    float3 root = s.rootPos.xyz + n * u.breath;
    float len = s.rootPos.w * u.lengthScale;
    float segLen = len / float(FUR_NODES - 1);
    float3 groom = normalize(s.groom.xyz);
    float3 gravityStep = u.gravity.xyz * u.gravity.w * u.gravity.w;

    uint base = gid * FUR_NODES;
    pos[base] = float4(root, 1.0);
    prev[base] = float4(root, 1.0);

    float3 parent = root;
    float3 parentVel = float3(0.0);
    float touched = 0.0;

    // Keeping the length of a hair feeds energy into its tip. Without this, a hair keeps whipping
    // back and forth for 2-3 seconds after the finger has gone (tips moved 4 mm every frame).
    // Sharing a part of the motion of the neighbour below makes the hair spring back once and rest.
    const float calm = 0.3;

    for (uint i = 1; i < FUR_NODES; ++i) {
        float t = float(i) / float(FUR_NODES - 1);
        float3 p = pos[base + i].xyz;

        // Verlet velocity, damped and capped.
        float3 vel = (p - prev[base + i].xyz) * 0.93;
        float speedNow = length(vel);
        float maxSpeed = segLen * 0.6;
        if (speedNow > maxSpeed) { vel *= maxSpeed / speedNow; }
        if (i > 1) { vel = mix(vel, parentVel, calm); }
        parentVel = vel;

        // Pull towards the groomed direction, stiffer near the root.
        float3 rest = restDirection(n, groom, t);
        float3 np = p + vel + gravityStep + (parent + rest * segLen - p) * mix(0.30, 0.05, t);

        float skin = surfaceHeight(np.x, u);

        for (uint j = 0; j < u.touchCount; ++j) {
            float3 finger = u.touches[j].position.xyz;
            float press = u.touches[j].position.w;
            float3 move = u.touches[j].velocity.xyz;
            float radius = u.touches[j].velocity.w;
            float2 rel = np.xz - finger.xz;
            float speed = length(move.xz);

            if (u.tool == 0) {
                // Hand: presses the coat down and drags it along.
                float w = 1.0 - smoothstep(radius * 0.55, radius, length(rel));
                float pressed = skin + len * mix(1.1, mix(0.75, 0.12, u.strength), press);
                if (w > 0.0 && np.y > pressed) {
                    np.y = mix(np.y, pressed, w);
                    np.xz += move.xz * w * press * mix(0.35, 0.9, u.strength) * t;
                    // A moving hand ruffles the coat a little.
                    float2 ruffle = random2(gid, i, u.step) - 0.5;
                    np.xz += ruffle * min(speed, segLen) * u.strength * 0.6 * w * press;
                    touched = max(touched, w * press);
                }
            } else if (speed > 1e-4) {
                // Brush: a row of teeth across the movement. Tests the whole area swept in this step.
                float2 dir = move.xz / speed;
                float2 side = float2(-dir.y, dir.x);
                float ahead = dot(rel, dir);
                float across = dot(rel, side);
                const float thickness = 0.12;
                float teeth = skin + len * mix(1.1, mix(0.6, 0.02, u.strength), press);
                if (fabs(across) < radius && np.y > teeth && ahead < thickness && ahead > -speed - thickness) {
                    float edge = 1.0 - smoothstep(radius * 0.8, radius, fabs(across));
                    np.xz += dir * (thickness - ahead) * edge;
                    // Hairs slide into the gaps between the teeth: clumps and partings.
                    const float spacing = 0.18;
                    float gap = (floor(across / spacing) + 0.5) * spacing;
                    np.xz += side * (gap - across) * 0.25 * edge;
                    touched = max(touched, edge * press);
                }
            }
        }

        np.y = max(np.y, surfaceHeight(np.x, u) + 0.02);

        // Hair doesn't stretch.
        float3 d = np - parent;
        float dl = length(d);
        np = parent + (dl > 1e-5 ? d / dl : rest) * segLen;

        prev[base + i] = float4(p, 1.0);
        pos[base + i] = float4(np, 1.0);
        parent = np;
    }

    if (touched > 0.0) {
        float3 lie = parent - root;
        float l = length(lie);
        if (l > 1e-5) {
            lie /= l;
            float up = dot(lie, n);
            if (up < 0.12) { lie = normalize(lie + n * (0.12 - up)); }
            groom = normalize(mix(groom, lie, u.plasticity * touched));
        }
    } else {
        groom = normalize(mix(groom, normalize(s.natural.xyz), u.relax));
    }
    strands[gid].groom = float4(groom, 0.0);
}

// MARK: - Drawing the hair

struct HairOut {
    float4 position [[position]];
    float3 worldPos;
    float3 tangent;
    float3 color;
    float  light;     // 0..1: how much light reaches this point of the coat
};

/// Colour of the coat at a root. A new coat grows in from the head to the tail.
/// rgb: colour, a: how much lighter the tips are (ticked "agouti" hairs).
static inline float4 coatAt(float2 root, texture2d<float> coat, texture2d<float> previous, constant FurUniforms& u) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 uv = float2((root.x + u.halfWidth) / (2.0 * u.halfWidth), (root.y - u.zMin) / (u.zMax - u.zMin));
    float4 now = coat.sample(s, uv, level(0.0));
    now = float4(min(now.rgb * u.coatLook.x, float3(1.0)), now.a * u.coatLook.y);
    if (u.coatReveal >= 1.0) { return now; }
    float4 before = previous.sample(s, uv, level(0.0));
    before = float4(min(before.rgb * u.coatLook.z, float3(1.0)), before.a * u.coatLook.w);
    float edge = u.coatReveal * 1.3 - 0.15 + 0.06 * sin(uv.x * 9.0);
    float m = smoothstep(edge - 0.12, edge + 0.12, uv.y);
    return now * (1.0 - m) + before * m;
}

vertex HairOut hairVertex(uint vid [[vertex_id]],
                          uint iid [[instance_id]],
                          const device float4*    pos      [[buffer(0)]],
                          const device FurStrand* strands  [[buffer(1)]],
                          constant FurUniforms&   u        [[buffer(2)]],
                          texture2d<float>        coat     [[texture(0)]],
                          texture2d<float>        previous [[texture(1)]])
{
    uint node = vid >> 1;
    float side = (vid & 1u) ? 1.0 : -1.0;
    uint base = iid * FUR_NODES;

    float3 p = pos[base + node].xyz;
    float3 t = node < FUR_NODES - 1 ? pos[base + node + 1].xyz - p : p - pos[base + node - 1].xyz;
    float tl = length(t);
    t = tl > 1e-6 ? t / tl : float3(0.0, 1.0, 0.0);

    // A ribbon that always faces the camera.
    float3 across = cross(t, normalize(u.cameraPos.xyz - p));
    float al = length(across);
    across = al > 1e-5 ? across / al : float3(1.0, 0.0, 0.0);

    FurStrand s = strands[iid];
    float along = float(node) / float(FUR_NODES - 1);
    float width = u.hairWidth * s.natural.w * pow(1.0 - along, 0.7) + 0.0015;
    float3 wp = p + across * width * 0.5 * side;

    float seed = s.normal.w;
    float4 c = coatAt(s.rootPos.xz, coat, previous, u);
    float3 color = c.rgb;
    color = mix(color, min(color * 1.25 + 0.05, float3(1.0)), smoothstep(0.6, 1.0, along) * c.a);
    color *= mix(0.86, 1.12, seed);
    color *= float3(1.0, 1.0 + 0.05 * (fract(seed * 7.31) - 0.5), 1.0 + 0.12 * (fract(seed * 13.7) - 0.5));

    // Deep in the coat it is dark. A hair pressed flat isn't deep, though: its neighbours are flat too.
    float len = max(s.rootPos.w * u.lengthScale, 1e-3);
    float3 tip = pos[base + FUR_NODES - 1].xyz;
    float pressed = clamp(0.4 * len / max(tip.y - surfaceHeight(tip.x, u), 1e-3), 1.0, 1.7);
    float depth = saturate((p.y - surfaceHeight(p.x, u)) / len * 1.4 * pressed);

    HairOut out;
    out.position = u.viewProj * float4(wp, 1.0);
    out.worldPos = wp;
    out.tangent = t;
    out.color = color;
    out.light = mix(0.22, 1.0, pow(depth, 0.8)) * mix(0.75, 1.0, along);
    return out;
}

fragment float4 hairFragment(HairOut in [[stage_in]],
                             constant FurUniforms& u [[buffer(0)]])
{
    // Kajiya-Kay hair shading: a soft body and two highlights across the hair.
    float3 T = normalize(in.tangent);
    float3 L = u.lightDir.xyz;
    float3 H = normalize(L + normalize(u.cameraPos.xyz - in.worldPos));

    float TL = dot(T, L);
    float TH = dot(T, H);
    float diffuse = sqrt(max(0.0, 1.0 - TL * TL));
    float shine = sqrt(max(0.0, 1.0 - TH * TH));

    float3 color = in.color * (0.30 + 0.80 * diffuse);
    color += float3(pow(shine, 90.0) * 0.22) + in.color * pow(shine, 18.0) * 0.10;
    return float4(color * in.light, 1.0);
}

// MARK: - Drawing the skin (fills the gaps between hairs)

struct SkinOut {
    float4 position [[position]];
    float2 root;
};

vertex SkinOut skinVertex(uint vid [[vertex_id]],
                          const device float4*  verts [[buffer(0)]],
                          constant FurUniforms& u     [[buffer(1)]])
{
    float3 p = verts[vid].xyz;
    p.y += u.breath;
    SkinOut out;
    out.position = u.viewProj * float4(p, 1.0);
    out.root = p.xz;
    return out;
}

fragment float4 skinFragment(SkinOut in [[stage_in]],
                             constant FurUniforms& u        [[buffer(0)]],
                             texture2d<float>      coat     [[texture(0)]],
                             texture2d<float>      previous [[texture(1)]])
{
    return float4(coatAt(in.root, coat, previous, u).rgb * 0.2, 1.0);
}

// MARK: - Painting the built-in coats

static inline float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 w = f * f * (3.0 - 2.0 * f);
    uint x = uint(int(i.x) + 4096), y = uint(int(i.y) + 4096);
    float a = random2(x, y, 7u).x, b = random2(x + 1u, y, 7u).x;
    float c = random2(x, y + 1u, 7u).x, d = random2(x + 1u, y + 1u, 7u).x;
    return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

static inline float fbm(float2 p) {
    float sum = 0.0, amp = 0.5;
    for (int i = 0; i < 4; ++i) { sum += amp * valueNoise(p); p = p * 2.03 + 11.7; amp *= 0.5; }
    return sum / 0.9375;
}

/// Mackerel tabby seen from above: a line along the spine and broken stripes that run down the sides.
static inline float tabbyMark(float2 q) {
    float side = fabs(q.x);
    float2 bend = float2(fbm(q * 0.38 + 5.0), fbm(q * 0.38 + 55.0)) - 0.5;
    float phase = (q.y + bend.y * 3.6) * 2.05 - side * 0.75 + sign(q.x) * 1.3;
    float wave = sin(phase + bend.x * 3.0);
    float broken = fbm(float2(q.x * 0.75 + (q.x > 0.0 ? 40.0 : 0.0), q.y * 0.9) + 31.0);
    float stripe = smoothstep(0.25, 0.80, wave - (0.52 - broken) * 2.2) * smoothstep(0.1, 0.7, side);
    float line = 1.0 - smoothstep(0.05, 0.62, fabs(q.x + bend.x * 1.6));
    line *= 0.55 + 0.45 * smoothstep(0.38, 0.62, fbm(float2(3.0, q.y * 0.8) + 63.0));
    float saddle = 1.0 - smoothstep(0.4, 2.6, side + bend.y * 2.0);      // darker back
    return saturate(max(max(stripe, line * 0.85), saddle * 0.42));
}

/// Writes a coat into a texture: x across the back, y from the head to the tail.
kernel void paintCoat(texture2d<float, access::write> out  [[texture(0)]],
                      constant uint&                  coat [[buffer(0)]],
                      constant float4&                patch [[buffer(1)]],   // half width, zMin, zMax (cm)
                      uint2 gid [[thread_position_in_grid]])
{
    if (gid.x >= out.get_width() || gid.y >= out.get_height()) { return; }
    float2 uv = (float2(float(gid.x), float(gid.y)) + 0.5) / float2(float(out.get_width()), float(out.get_height()));
    float2 q = float2((uv.x * 2.0 - 1.0) * patch.x, mix(patch.y, patch.z, uv.y));

    float soft = fbm(q * 0.5 + 90.0);          // large, gentle changes of tone
    float3 c;
    float tick = 0.0;

    if (coat <= 2u) {                          // tabbies: ginger, silver, brown
        float mark = tabbyMark(q);
        float3 light = coat == 0u ? float3(0.93, 0.60, 0.27) : (coat == 1u ? float3(0.80, 0.79, 0.77) : float3(0.66, 0.51, 0.35));
        float3 dark  = coat == 0u ? float3(0.60, 0.27, 0.08) : (coat == 1u ? float3(0.15, 0.14, 0.14) : float3(0.17, 0.12, 0.09));
        c = mix(light * mix(0.86, 1.10, soft), dark, mark);
        tick = (1.0 - mark) * 0.6;
    } else if (coat == 3u) {                   // black, brownish where the light catches it
        c = float3(0.125, 0.108, 0.104) * mix(0.8, 1.25, soft);
        tick = 0.35;
    } else if (coat == 4u) {                   // white
        c = mix(float3(0.93, 0.89, 0.83), float3(0.97, 0.95, 0.92), soft);
    } else if (coat == 5u) {                   // blue-grey
        c = mix(float3(0.39, 0.42, 0.47), float3(0.50, 0.53, 0.58), soft);
        tick = 0.45;
    } else {                                   // calico and tortoiseshell
        float n1 = fbm(q * 0.30 + 3.1), n2 = fbm(q * 0.26 + 47.0);
        float3 orange = float3(0.90, 0.52, 0.20), black = float3(0.11, 0.09, 0.085);
        if (coat == 6u) {
            c = float3(0.95, 0.93, 0.89);
            c = mix(c, orange, smoothstep(0.52, 0.57, n1));
            c = mix(c, black, smoothstep(0.56, 0.61, n2));
        } else {
            float mottle = fbm(q * 1.1 + 13.0);
            c = mix(black, float3(0.70, 0.36, 0.13), smoothstep(0.47, 0.60, n1 * 0.55 + mottle * 0.45));
        }
        tick = 0.15;
    }
    out.write(float4(c, tick), gid);
}
