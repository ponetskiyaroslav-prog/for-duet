//
//  FurShaders.metal
//  FurSim
//
//  Strand-based fur: every hair is a chain of FUR_NODES points simulated on the GPU
//  (Verlet + follow-the-leader length constraint + shape matching to a "groomed" rest shape).
//  Fingers act as a palm (presses and drags) or a comb (pushes hairs ahead and parts them
//  into clumps). The rest direction of every hair slowly adapts to how it was stroked,
//  so combed fur stays combed.
//

#include <metal_stdlib>
using namespace metal;

#include "ShaderTypes.h"

// MARK: - Helpers

static inline float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static inline float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    float2 w = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

static inline float fbm(float2 p) {
    float sum = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 4; ++i) {
        sum += amp * valueNoise(p);
        p *= 2.03;
        amp *= 0.5;
    }
    return sum;
}

/// The skin is a gently curved "cat back": a cylinder along Z.
static inline float surfaceHeight(float3 p, constant FurUniforms& u) {
    return -u.surface.x * p.x * p.x + u.surface.y;
}

/// Rest direction of node `t` (0 = root, 1 = tip): hair leaves the skin steeply
/// and then lies down along the groom direction.
static inline float3 restDirection(float3 n, float3 groom, float t) {
    float b = mix(0.25, 1.0, t);
    return normalize(mix(n, groom, b));
}

/// Coat texture coordinates of a root position on the patch.
static inline float2 coatUV(float3 root, constant FurUniforms& u) {
    return float2((root.x + u.patch.x) / (2.0 * u.patch.x),
                  (root.z - u.patch.y) / (u.patch.z - u.patch.y));
}

/// Colour of a hair grown from the user's photo: the photo texture, a lighter tip and per-hair variation.
static inline float3 photoCoatColor(float3 root, float seed, float t,
                                    texture2d<float> coatTex, constant FurUniforms& u) {
    constexpr sampler coatSampler(filter::linear, address::clamp_to_edge);
    float3 c = coatTex.sample(coatSampler, coatUV(root, u), level(0.0)).rgb * u.patch.w;
    c = mix(c, min(c * 1.18 + 0.03, float3(1.0)), smoothstep(0.7, 1.0, t) * 0.5);
    return c * mix(0.88, 1.10, seed);
}

/// Coat colours. `t` is the position along the hair (0 root .. 1 tip).
static inline float3 coatColor(float3 root, float seed, int coat, float t) {
    float2 q = root.xz;
    float variation = mix(0.86, 1.12, seed);
    float3 c;

    if (coat == 0 || coat == 1) {
        // Tabby: stripes run across the back (spine is along Z).
        float n = fbm(q * 0.35);
        float stripe = sin(q.y * 1.35 + n * 4.0 + sin(q.x * 0.7) * 0.8);
        float s = smoothstep(0.15, 0.65, stripe);
        float3 lightC = coat == 0 ? float3(0.93, 0.60, 0.27) : float3(0.80, 0.79, 0.77);
        float3 darkC  = coat == 0 ? float3(0.60, 0.27, 0.08) : float3(0.15, 0.14, 0.14);
        c = mix(lightC, darkC, s);
        // Agouti: lighter band near the tips of the light hairs.
        c = mix(c, min(c * 1.25 + 0.05, float3(1.0)), smoothstep(0.65, 1.0, t) * (1.0 - s) * 0.6);
    } else if (coat == 2) {
        // Black
        c = float3(0.045, 0.040, 0.045);
    } else if (coat == 3) {
        // White, slightly creamy at the root
        c = mix(float3(0.88, 0.82, 0.74), float3(0.96, 0.94, 0.91), smoothstep(0.0, 0.5, t));
    } else {
        // Calico: white base with orange and black patches
        float n1 = fbm(q * 0.28 + 3.1);
        float n2 = fbm(q * 0.22 + 17.0);
        c = float3(0.95, 0.93, 0.89);
        c = mix(c, float3(0.90, 0.52, 0.20), smoothstep(0.52, 0.56, n1));
        c = mix(c, float3(0.07, 0.06, 0.06), smoothstep(0.56, 0.60, n2));
    }
    return c * variation;
}

// MARK: - Simulation

kernel void furReset(device FurStrand*       strands [[buffer(0)]],
                     device float4*          pos     [[buffer(1)]],
                     device float4*          prev    [[buffer(2)]],
                     constant FurUniforms&   u       [[buffer(3)]],
                     constant uint&          count   [[buffer(4)]],
                     uint gid [[thread_position_in_grid]])
{
    if (gid >= count) { return; }
    FurStrand s = strands[gid];
    strands[gid].groom = s.natural;

    float3 n = s.normal.xyz;
    float3 groom = normalize(s.natural.xyz);
    float3 p = s.rootPos.xyz + n * u.surface.y;
    float segLen = s.rootPos.w * u.params0.x / float(FUR_NODES - 1);

    uint base = gid * FUR_NODES;
    pos[base] = float4(p, 1.0);
    prev[base] = float4(p, 1.0);
    for (uint i = 1; i < FUR_NODES; ++i) {
        float t = float(i) / float(FUR_NODES - 1);
        p += restDirection(n, groom, t) * segLen;
        pos[base + i] = float4(p, 1.0);
        prev[base + i] = float4(p, 1.0);
    }
}

kernel void furSimulate(device FurStrand*       strands [[buffer(0)]],
                        device float4*          pos     [[buffer(1)]],
                        device float4*          prev    [[buffer(2)]],
                        constant FurUniforms&   u       [[buffer(3)]],
                        constant uint&          count   [[buffer(4)]],
                        uint gid [[thread_position_in_grid]])
{
    if (gid >= count) { return; }

    FurStrand s = strands[gid];
    float3 n = s.normal.xyz;
    float3 root = s.rootPos.xyz + n * u.surface.y;      // breathing moves the skin
    float len = s.rootPos.w * u.params0.x;
    float segLen = len / float(FUR_NODES - 1);
    float3 groom = normalize(s.groom.xyz);

    float dt = u.gravity.w;
    float3 gravityStep = u.gravity.xyz * dt * dt;

    float strength = u.params0.y;
    int tool = int(u.params0.z + 0.5);
    float time = u.params0.w;
    int touchCount = int(u.params1.x + 0.5);
    float stiffScale = u.surface.z;

    uint base = gid * FUR_NODES;
    pos[base] = float4(root, 1.0);
    prev[base] = float4(root, 1.0);

    float3 prevNode = root;
    float touched = 0.0;

    // Kept per node so velocities can be corrected after the whole strand is solved.
    float3 oldPos[FUR_NODES];
    float3 newPos[FUR_NODES];
    float3 correction[FUR_NODES];
    bool hitSkin[FUR_NODES];

    for (uint i = 1; i < FUR_NODES; ++i) {
        float t = float(i) / float(FUR_NODES - 1);
        float3 p  = pos[base + i].xyz;
        float3 pp = prev[base + i].xyz;

        // Verlet velocity with damping and a safety clamp.
        float3 vel = (p - pp) * 0.93;
        float vl = length(vel);
        float maxV = segLen * 0.6;
        if (vl > maxV) { vel *= maxV / vl; }

        // Shape matching towards the groomed rest shape (stiffer near the root).
        float3 restDir = restDirection(n, groom, t);
        float3 target = prevNode + restDir * segLen;
        float k = mix(0.30, 0.05, t) * stiffScale;

        float3 np = p + vel + gravityStep + (target - p) * k;

        float skinH = surfaceHeight(np, u);

        // Fingers
        for (int j = 0; j < touchCount; ++j) {
            FurTouch tc = u.touches[j];
            float3 tp = tc.position.xyz;
            float3 tv = tc.velocity.xyz;
            float radius = tc.velocity.w;
            float2 rel = np.xz - tp.xz;

            if (tool == 0) {
                // Palm: presses the coat down and drags it along.
                float r = length(rel);
                float w = 1.0 - smoothstep(radius * 0.55, radius, r);
                if (w > 0.0) {
                    float pressH = skinH + len * mix(0.75, 0.12, strength);
                    if (np.y > pressH) {
                        np.y = mix(np.y, pressH, w);
                        np.xz += tv.xz * w * mix(0.35, 0.9, strength) * t;
                        // Scratching ruffles the coat a little, more when fast and strong.
                        float speed = length(tv.xz);
                        float2 jitter = float2(hash21(float2(float(gid), float(i) + time * 7.0)),
                                               hash21(float2(float(i) * 3.7 + time * 5.0, float(gid) * 0.37))) - 0.5;
                        np.xz += jitter * min(speed, segLen) * strength * 0.6 * w;
                        touched = max(touched, w);
                    }
                }
            } else {
                // Comb: a row of teeth perpendicular to the movement.
                float speed = length(tv.xz);
                if (speed > 1e-4) {
                    float2 dir = tv.xz / speed;
                    float2 lat = float2(-dir.y, dir.x);
                    float a = dot(rel, dir);
                    float b = dot(rel, lat);
                    float halfWidth = radius;
                    float thick = 0.12;
                    float teethDepth = skinH + len * mix(0.6, 0.02, strength);
                    // Swept region between the previous and current comb position (no tunnelling).
                    if (fabs(b) < halfWidth && np.y > teethDepth && a < thick && a > -speed - thick) {
                        float edge = 1.0 - smoothstep(halfWidth * 0.8, halfWidth, fabs(b));
                        np.xz += dir * (thick - a) * edge;
                        // Teeth gaps: pull hairs towards the nearest gap -> clumps and partings.
                        float spacing = 0.18;
                        float gapCenter = (floor(b / spacing) + 0.5) * spacing;
                        np.xz += lat * (gapCenter - b) * 0.25 * edge;
                        touched = max(touched, edge);
                    }
                }
            }
        }

        // Skin collision
        float minH = surfaceHeight(np, u) + 0.02;
        hitSkin[i] = np.y < minH;
        if (hitSkin[i]) { np.y = minH; }

        // Inextensible hair (follow the leader)
        float3 unconstrained = np;
        float3 d = np - prevNode;
        float dl = length(d);
        np = prevNode + (dl > 1e-5 ? d / dl : restDir) * segLen;

        oldPos[i] = p;
        newPos[i] = np;
        correction[i] = np - unconstrained;
        prevNode = np;
    }

    // Velocity correction for follow-the-leader (Mueller et al. 2012): the length constraint
    // moves each node, and without this the moves turn into velocity and hairs keep twitching
    // after the finger lifts. Hairs resting on the skin lose their vertical speed and some slide.
    for (uint i = 1; i < FUR_NODES; ++i) {
        float3 nextCorrection = (i + 1 < FUR_NODES) ? correction[i + 1] : float3(0.0);
        float3 old = oldPos[i] + 0.9 * nextCorrection;
        if (hitSkin[i]) {
            old.y = newPos[i].y;
            old.xz = mix(old.xz, newPos[i].xz, 0.3);
        }
        prev[base + i] = float4(old, 1.0);
        pos[base + i] = float4(newPos[i], 1.0);
    }

    // Groom memory: touched hairs adopt their current direction, the rest slowly relax.
    float plasticity = u.params1.z;
    float relax = u.params1.w;
    if (touched > 0.0) {
        float3 tipDir = prevNode - root;
        float tl = length(tipDir);
        if (tl > 1e-5) {
            tipDir /= tl;
            float up = dot(tipDir, n);
            if (up < 0.12) { tipDir = normalize(tipDir + n * (0.12 - up)); }
            groom = normalize(mix(groom, tipDir, plasticity * touched));
        }
    } else {
        groom = normalize(mix(groom, normalize(s.natural.xyz), relax));
    }
    strands[gid].groom = float4(groom, 0.0);
}

// MARK: - Rendering

struct HairOut {
    float4 position [[position]];
    float3 worldPos;
    float3 tangent;
    float3 color;
    float  ao;
};

vertex HairOut hairVertex(uint vid [[vertex_id]],
                          uint iid [[instance_id]],
                          const device float4*    pos     [[buffer(0)]],
                          const device FurStrand* strands [[buffer(1)]],
                          constant FurUniforms&   u       [[buffer(2)]],
                          texture2d<float>        coatTex [[texture(0)]])
{
    uint node = vid >> 1;
    float side = (vid & 1u) ? 1.0 : -1.0;
    uint base = iid * FUR_NODES;

    float3 p = pos[base + node].xyz;
    float3 t = (node < FUR_NODES - 1) ? (pos[base + node + 1].xyz - p)
                                      : (p - pos[base + node - 1].xyz);
    float tl = length(t);
    t = tl > 1e-6 ? t / tl : float3(0.0, 1.0, 0.0);

    float3 viewDir = normalize(u.cameraPos.xyz - p);
    float3 sideV = cross(t, viewDir);
    float sl = length(sideV);
    sideV = sl > 1e-5 ? sideV / sl : float3(1.0, 0.0, 0.0);

    FurStrand s = strands[iid];
    float tt = float(node) / float(FUR_NODES - 1);
    float width = u.surface.w * s.natural.w * pow(1.0 - tt, 0.7) + 0.0015;
    float3 wp = p + sideV * width * 0.5 * side;

    float len = max(s.rootPos.w * u.params0.x, 1e-3);
    float rel = saturate((p.y - surfaceHeight(p, u)) / len * 1.4);

    HairOut out;
    out.position = u.viewProj * float4(wp, 1.0);
    out.worldPos = wp;
    out.tangent = t;
    int coat = int(u.params1.y + 0.5);
    out.color = coat == FUR_COAT_PHOTO ? photoCoatColor(s.rootPos.xyz, s.normal.w, tt, coatTex, u)
                                       : coatColor(s.rootPos.xyz, s.normal.w, coat, tt);
    out.ao = mix(0.22, 1.0, pow(rel, 0.8)) * mix(0.75, 1.0, tt);
    return out;
}

fragment float4 hairFragment(HairOut in [[stage_in]],
                             constant FurUniforms& u [[buffer(0)]])
{
    // Kajiya-Kay hair shading
    float3 T = normalize(in.tangent);
    float3 L = normalize(u.lightDir.xyz);
    float3 V = normalize(u.cameraPos.xyz - in.worldPos);
    float3 H = normalize(L + V);

    float TL = dot(T, L);
    float diffuse = sqrt(max(0.0, 1.0 - TL * TL));
    float TH = dot(T, H);
    float sinTH = sqrt(max(0.0, 1.0 - TH * TH));
    float spec1 = pow(sinTH, 90.0) * 0.22;
    float spec2 = pow(sinTH, 18.0) * 0.10;

    float3 col = in.color * (0.30 + 0.80 * diffuse) * in.ao;
    col += (float3(spec1) + in.color * spec2) * in.ao;
    return float4(col, 1.0);
}

// Skin under the coat (fills the gaps between hairs)

struct SkinOut {
    float4 position [[position]];
    float3 worldPos;
};

vertex SkinOut skinVertex(uint vid [[vertex_id]],
                          const device float4*  verts [[buffer(0)]],
                          constant FurUniforms& u     [[buffer(1)]])
{
    float3 p = verts[vid].xyz;
    p.y += u.surface.y;
    SkinOut out;
    out.position = u.viewProj * float4(p, 1.0);
    out.worldPos = p;
    return out;
}

fragment float4 skinFragment(SkinOut in [[stage_in]],
                             constant FurUniforms& u [[buffer(0)]],
                             texture2d<float> coatTex [[texture(0)]])
{
    int coat = int(u.params1.y + 0.5);
    float3 c = coat == FUR_COAT_PHOTO ? photoCoatColor(in.worldPos, 0.5, 0.0, coatTex, u)
                                      : coatColor(in.worldPos, 0.5, coat, 0.0);
    return float4(c * 0.2, 1.0);
}
