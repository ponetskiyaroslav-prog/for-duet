//
//  ShaderTypes.h
//  FurSim
//
//  Shared between Swift (via the bridging header) and Metal.
//  Only vector_float4 / matrix_float4x4 are used so the memory layout
//  is identical on both sides.
//

#ifndef ShaderTypes_h
#define ShaderTypes_h

#include <simd/simd.h>

/// Nodes per strand (root + 7 segments).
#define FUR_NODES 8
/// Max simultaneous fingers that interact with the fur.
#define FUR_MAX_TOUCHES 4
/// Coat index that samples the coat texture made from the user's photo.
#define FUR_COAT_PHOTO 5

/// Static description of one hair + its "groom" memory.
typedef struct {
    vector_float4 rootPos;   // xyz: root on the skin (cm), w: length (cm)
    vector_float4 normal;    // xyz: skin normal at root, w: random 0..1
    vector_float4 groom;     // xyz: current lying direction (changes when combed), w: unused
    vector_float4 natural;   // xyz: natural lying direction, w: width multiplier
} FurStrand;

typedef struct {
    vector_float4 position;  // xyz: finger point on the skin (cm), w: unused
    vector_float4 velocity;  // xyz: finger movement per sub-step (cm), w: tool radius (cm)
} FurTouch;

typedef struct {
    matrix_float4x4 viewProj;
    vector_float4 cameraPos;   // xyz
    vector_float4 lightDir;    // xyz, normalized, points TO the light
    vector_float4 gravity;     // xyz: acceleration (cm/s^2), w: dt of a sub-step (s)
    vector_float4 params0;     // x: length scale, y: tool strength 0..1, z: tool (0 hand, 1 comb), w: time (s)
    vector_float4 params1;     // x: active touch count, y: coat index (FUR_COAT_PHOTO = photo texture), z: plasticity, w: relax rate
    vector_float4 surface;     // x: back curvature k, y: breathing offset (cm), z: stiffness scale, w: hair width (cm)
    vector_float4 patch;       // x: half width (cm), y: zMin, z: zMax, w: photo coat brightness
    FurTouch touches[FUR_MAX_TOUCHES];
} FurUniforms;

#endif /* ShaderTypes_h */
