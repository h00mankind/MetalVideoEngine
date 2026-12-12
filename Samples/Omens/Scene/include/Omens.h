#pragma once
#include <simd/simd.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    simd_float4 eye, lamp, dye, skin;
    simd_float4x4 light;
    float focal, focus, scale, softness;
    float f, look, open, jaw;
    float force, yaw, iris, tx;
    float ty, reveal, zoom, flash;
    int k, macro, last, padding;
} Panel;

typedef struct {
    simd_float4 position, shape;
} Spark;

typedef struct {
    simd_float4x4 camera, shadow;
    Panel panel;
    const void *vertices, *faces;
    const Spark *sparks;
    int vertexCount, faceCount, sparkCount;
    unsigned nonCasters;
} Scene;

typedef struct Stage Stage;
Stage *createStage(void);
void destroyStage(Stage *stage);

// Scene data belongs to the stage until its next build or destruction.
Scene makeScene(Stage *stage, int width, int height, int shadowSize, int frame, int panel);

// Fill the 48 kHz interleaved stereo score. Return zero if the sample count is wrong.
int makeScore(float *track, int sampleCount);

#ifdef __cplusplus
}
#endif
