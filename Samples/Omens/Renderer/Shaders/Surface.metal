#include <metal_stdlib>
using namespace metal;
using V = float3;

struct Panel {
    float4 eye, lamp, dye, skin;
    float4x4 light;
    float focal, focus, scale, softness;
    float f, look, open, jaw;
    float force, yaw, iris, tx;
    float ty, reveal, zoom, flash;
    int k, macro, last, padding;
};
struct Vertex {
    packed_float3 p, col, uv, n;
};
struct Surface {
    V p, col, uv, n;
    int m;
};
struct Spark {
    float4 position, shape;
};
enum Mat {
    SET,
    PANE,
    SKY,
    BRIGHT,
    LAMP,
    DECOR,
    INK,
    MATTE,
    GLAZE,
    EYE,
    METAL,
    WOOD,
    CLOTH,
    SKIN,
    HAIR,
    PAINT,
    SILK,
    CHIN,
    PITCH,
    HATCH,
    PORE,
    GLOW,
    IRIS,
    SPECK,
    PLEAT,
    FOLD,
    STRIPE,
    GOLD
};
constant V ink(9, 8, 19), paper(255, 249, 237), gold(237, 170, 74);
constant uint HX = 0x25673u, HY = 0x77395u, HZ = 0x4159f71u;

float sq(float x) { return x * x; }
float bell(float x) { return exp(-x * x); }
float smooth(float x) {
    x = saturate(x);
    return x * x * (3 - 2 * x);
}
float s(float a, float b, float x) { return smooth((x - a) / (b - a)); }
float pulse(float a, float b, float c, float d, float x) { return s(a, b, x) * s(d, c, x); }
float line(float x, float width, float aa = .002f) { return s(width + aa, width - aa, abs(x)); }
float ellipse(float x, float y, float w, float h) { return s(1.08f, .89f, sq(x / w) + sq(y / h)); }
V rgb(uint c) { return V((c >> 16) & 255, (c >> 8) & 255, c & 255); }
float bipolar(uint x) {
    x ^= x >> 16;
    x *= 0x7feb352dU;
    x ^= x >> 15;
    x *= 0x846ca68bU;
    x ^= x >> 16;
    return float(x >> 8) * (2.f / 16777216) - 1;
}
inline uint4 hash4(uint4 x) {
    x ^= x >> 16;
    x *= 0x7feb352dU;
    x ^= x >> 15;
    x *= 0x846ca68bU;
    x ^= x >> 16;
    return x >> 8;
}
float layer(uint k, float x, float y) {
    float4 b = float4(hash4(uint4(k, k + HX, k + HY, k + HX + HY)));
    return mix(mix(b.x, b.y, x), mix(b.z, b.w, x), y) * (2.f / 16777216.f) - 1.f;
}
float noise2(float u, float v) {
    float fu = floor(u), fv = floor(v);
    return layer(uint(int(fu)) * HX + uint(int(fv)) * HY, smooth(u - fu), smooth(v - fv));
}
float noise(V v) {
    float3 fv = floor(v);
    int3 a = int3(fv);
    uint k = uint(a.x) * HX + uint(a.y) * HY + uint(a.z) * HZ;
    float x = smooth(v.x - fv.x), y = smooth(v.y - fv.y);
    return mix(layer(k, x, y), layer(k + HZ, x, y), smooth(v.z - fv.z));
}

Surface surface(uint faceId, float2 bw, device const Vertex *verts, device const uint4 *faces) {
    uint4 face = faces[faceId - 1];
    Vertex a = verts[face.x], b = verts[face.y], c = verts[face.z];
    float u = bw.x, v = bw.y, w = 1 - u - v;
    return {V(a.p) * w + V(b.p) * u + V(c.p) * v, V(a.col) * w + V(b.col) * u + V(c.col) * v,
            V(a.uv) * w + V(b.uv) * u + V(c.uv) * v, normalize(V(a.n) * w + V(b.n) * u + V(c.n) * v),
            int(face.w)};
}

constant float2 taps[16] = {{.124, .04},   {-.24, -.18},   {.026, .39},    {.334, -.325},
                            {-.53, .128},  {.49, .294},    {-.157, -.619}, {-.338, .59},
                            {.691, -.24},  {-.722, -.353}, {.36, .74},     {.23, -.806},
                            {-.755, .473}, {.92, .14},     {-.56, -.79},   {-.108, .981}};
float shade(V p, V n, constant Panel &t, depth2d<float, access::sample> shadow) {
    V q = (t.light * float4(p + n * (1.47f / t.scale), 1)).xyz;
    int sz = shadow.get_width();
    q.xy = q.xy * t.scale + .5f * sz;
    int2 xy = int2(q.xy + .5f);
    if (any(xy < 30) || any(xy > sz - 30))
        return 1;
    float z = q.z + .75f / t.scale;
    float zDepth = z * (1.f / 16.f) + .5f;
    float bDepth = shadow.read(uint2(xy));
    bDepth = max(bDepth, shadow.read(uint2(xy + int2(4, 0))));
    bDepth = max(bDepth, shadow.read(uint2(xy + int2(-4, 0))));
    bDepth = max(bDepth, shadow.read(uint2(xy + int2(0, 4))));
    bDepth = max(bDepth, shadow.read(uint2(xy + int2(0, -4))));
    float blocker = (bDepth - zDepth) * 16.f;
    if (blocker < 0)
        return 1;
    float wid = min(24.f, 1.15f + t.softness * t.scale * blocker);
    float refDepth = (z + .19f * wid / t.scale) * (1.f / 16.f) + .5f;
    constexpr sampler cmpSampler(coord::normalized, address::clamp_to_edge, filter::linear,
                                 compare_func::greater_equal);
    float invSz = 1.f / float(sz);
    float2 baseUV = (q.xy + .5f) * invSz;
    float widUV = wid * invSz;
    float sum = 0;
    for (int i = 0; i < 16; i++)
        sum += shadow.sample_compare(cmpSampler, baseUV + widUV * taps[i], refDepth);
    return sum * (1.f / 16.f);
}
