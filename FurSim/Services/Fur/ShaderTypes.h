//
//  ShaderTypes.h
//  FurSim
//
//  Memory layout shared by Swift (through the bridging header) and Metal.
//

#ifndef ShaderTypes_h
#define ShaderTypes_h

#include <simd/simd.h>

/// Points per hair: the root and 7 segments.
#define FUR_NODES 8
/// Fingers that can touch the fur at the same time.
#define FUR_MAX_TOUCHES 4

/// One hair. `groom` is its memory of how it was last stroked; the rest never changes.
typedef struct {
    vector_float4 rootPos;   // xyz: root on the skin (cm), w: length (cm)
    vector_float4 normal;    // xyz: skin normal at the root, w: random 0..1
    vector_float4 groom;     // xyz: direction the hair lies in now
    vector_float4 natural;   // xyz: direction it was born with, w: width multiplier
} FurStrand;

typedef struct {
    vector_float4 position;  // xyz: finger on the skin (cm), w: how firmly it has landed, 0..1
    vector_float4 velocity;  // xyz: movement during this step (cm), w: tool radius (cm)
} FurTouch;

typedef struct {
    matrix_float4x4 viewProj;
    vector_float4 cameraPos;
    vector_float4 lightDir;    // points to the light
    vector_float4 gravity;     // xyz: cm/s^2, w: step length (s)

    float lengthScale;
    float strength;            // 0..1: how hard the hand presses, how deep the brush goes
    float hairWidth;           // cm
    float curvature;           // roundness of the back

    float breath;              // skin offset (cm)
    float plasticity;          // how quickly a touched hair remembers its new direction
    float relax;               // how quickly an untouched hair forgets it
    float coatReveal;          // 0..1: how far the new coat has replaced the previous one

    float halfWidth;           // the patch of fur (cm)
    float zMin;
    float zMax;
    float unused;

    vector_float4 coatLook;    // brightness and tip lightness of the coat, then of the previous coat

    unsigned int tool;         // 0 hand, 1 brush
    unsigned int touchCount;
    unsigned int step;         // running number of the simulation step, seeds the noise
    unsigned int strandCount;

    FurTouch touches[FUR_MAX_TOUCHES];
} FurUniforms;

#endif /* ShaderTypes_h */
