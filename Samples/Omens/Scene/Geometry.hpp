#pragma once
// Geometry builders from Omens Aura (studio, nib and atelier).
#include <algorithm>
#include "Omens.h"
#include <cmath>
#include <cstdint>
#include <vector>
using namespace std;
constexpr float pi = 3.14159265358979323846f, tau = 2 * pi;
float sat(float x) { return min(1.f, max(0.f, x)); }
float sq(float x) { return x * x; }
float smooth(float x) {
    x = sat(x);
    return x * x * (3 - 2 * x);
}
float s(float a, float b, float x) { return smooth((x - a) / (b - a)); }
float pulse(float a, float b, float c, float d, float x) { return s(a, b, x) * s(d, c, x); }
float frac(float x) { return x - floorf(x); }
float spow(float x, float p) { return copysignf(powf(abs(x), p), x); }
float bell(float x) { return expf(-x * x); }
float pow4(float x) { return sq(sq(x)); }
template <class T> T mix(T a, T b, float x) { return a + (b - a) * x; }
struct V {
    float x = 0, y = 0, z = 0;
    V operator-() const { return {-x, -y, -z}; }
    V operator+(V b) const { return {x + b.x, y + b.y, z + b.z}; }
    V operator-(V b) const { return {x - b.x, y - b.y, z - b.z}; }
    V operator*(V b) const { return {x * b.x, y * b.y, z * b.z}; }
    V operator*(float b) const { return {x * b, y * b, z * b}; }
    V operator/(float b) const { return *this * (1 / b); }
    V &operator+=(V b) { return *this = *this + b; }
};
V operator*(float k, V v) { return v * k; }
V gray(float a) { return {a, a, a}; }
constexpr V X{1, 0, 0}, Y{0, 1, 0}, Z{0, 0, 1};
V rgb(uint32_t c) { return {float((c >> 16) & 255), float((c >> 8) & 255), float(c & 255)}; }
float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
V cross(V a, V b) { return {a.y * b.z - b.y * a.z, a.z * b.x - b.z * a.x, a.x * b.y - b.x * a.y}; }
float len2(V a) { return dot(a, a); }
float len(V a) { return sqrtf(len2(a)); }
V norm(V a) { return a / sqrtf(max(1e-19f, len2(a))); }
V bez(V a, V b, V c, float t) { return a * sq(1 - t) + b * (2 * t * (1 - t)) + c * sq(t); }
V bez(V a, V b, V c, V d, float t) { return mix(bez(a, b, c, t), bez(b, c, d, t), t); }
struct M {
    V x = X, y = Y, z = Z;
    V operator*(V p) const { return x * p.x + y * p.y + z * p.z; }
    M operator*(M b) const { return {*this * b.x, *this * b.y, *this * b.z}; }
};
M rx(float a) {
    float c = cosf(a), s = sinf(a);
    return {X, {0, c, s}, {0, -s, c}};
}
M ry(float a) {
    float c = cosf(a), s = sinf(a);
    return {{c, 0, -s}, Y, {s, 0, c}};
}
M rz(float a) {
    float c = cosf(a), s = sinf(a);
    return {{c, s, 0}, {-s, c, 0}, Z};
}
M orient(V z, V hint = Y) {
    z = norm(z);
    if (abs(dot(hint, z)) > .996f)
        hint = abs(z.y) > .9f ? X : Y;
    V x = norm(cross(hint, z));
    return {x, cross(z, x), z};
}
uint32_t hash32(uint32_t x) {
    x ^= x >> 16;
    x *= 0x7feb352dU;
    x ^= x >> 15;
    x *= 0x846ca68bU;
    return x ^ (x >> 16);
}
float rnd(uint32_t x) { return float(hash32(x) >> 8) * (1.f / 16777216); }
float bipolar(uint32_t x) { return 2 * rnd(x) - 1; }
const uint32_t HX = 0x25673u, HY = 0x77395u, HZ = 0x4159f71u;
float noise(V v) {
    int a = floorf(v.x), b = floorf(v.y), c = floorf(v.z);
    uint32_t k = a * HX + b * HY + c * HZ;
    float x = smooth(v.x - a), y = smooth(v.y - b), z = smooth(v.z - c);
    auto layer = [&](uint32_t n) {
        return mix(mix(bipolar(n), bipolar(n + HX), x), mix(bipolar(n + HY), bipolar(n + HX + HY), x), y);
    };
    return mix(layer(k), layer(k + HZ), z);
}
struct Vertex {
    V p, col, uv, n{};
};
struct Face {
    int a, b, c, m;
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
    GOLD,
    LEAF,
    PASTE
};

struct Stage {
    vector<Vertex> verts;
    vector<Face> faces;
    vector<Spark> sparks;
    template <class F>
    void grid(int mat, int nu, int nv, F gen, bool wu = false, bool wv = false, float facet = 0) {
        int base = (int)verts.size(), row = nu + 1;
        for (int j = 0; j <= nv; j++)
            for (int i = 0; i <= nu; i++)
                verts.push_back(gen(float(i) / nu, float(j) / nv));
        for (int j = 0; j <= nv; j++)
            for (int i = 0; i <= nu; i++) {
                int a = base + j * row + i;
                V dx = verts[i == nu ? wu ? a - nu + 1 : a : a + 1].p -
                       verts[i == 0 ? wu ? a + nu - 1 : a : a - 1].p;
                V dy = verts[j == nv ? wv ? a - (nv - 1) * row : a : a + row].p -
                       verts[j == 0 ? wv ? a + (nv - 1) * row : a : a - row].p;
                if (len2(cross(dx, dy)) < 1e-19f) {
                    int t = a + (j == 0 ? row : -row);
                    dx = verts[i == nu ? wu ? t - nu + 1 : t : t + 1].p -
                         verts[i == 0 ? wu ? t + nu - 1 : t : t - 1].p;
                }
                V n = norm(cross(dx, dy));
                if (len2(verts[a].n) < 1e-8f)
                    verts[a].n = n;
                if (i != nu && j != nv) {
                    faces.push_back({a, a + 1, a + row, mat});
                    faces.push_back({a + 1, a + row + 1, a + row, mat});
                }
            }
        if (facet > 0)
            for (int k = int(faces.size()) - nu * nv * 2; k < int(faces.size()); k++) {
                auto &f = faces[k];
                Vertex a = verts[f.a], b = verts[f.b], c = verts[f.c];
                V n = norm(cross(b.p - a.p, c.p - a.p));
                a.n = mix(a.n, n, facet);
                b.n = mix(b.n, n, facet);
                c.n = mix(c.n, n, facet);
                f.a = (int)verts.size();
                f.b = f.a + 1;
                f.c = f.a + 2;
                verts.push_back(a);
                verts.push_back(b);
                verts.push_back(c);
            }
    }
    template <class F> void globe(int mat, int nu, int nv, F gen, float facet = 0) {
        grid(
            mat, nu, nv,
            [&](float u, float v) {
                float a = tau * u, b = (v - .5f) * pi, r = max(.00007f, cosf(b));
                V q{r * sinf(a), sinf(b), r * cosf(a)};
                return gen(q, u, v);
            },
            true, false, facet);
    }
    void ell(int mat, V p, V size, V colour, M R = {}, int slices = 18, float rough = 0) {
        if (rough > 0) {
            globe(mat, slices, max(6, slices / 2), [&](V q, float u, float v) {
                V local = q * size;
                float m = noise(local * 5 + q * .69f);
                return Vertex{p + R * (local * (1 + rough * m)), colour * (1 + .04f * m), local};
            });
            return;
        }
        V inv{1 / size.x, 1 / size.y, 1 / size.z};
        globe(mat, slices, max(5, slices / 2), [&](V q, float u, float v) {
            V local = q * size;
            return Vertex{p + R * local, colour, local, R * norm(q * inv)};
        });
    }
    template <class F> void loft(int mat, int segments, int sides, F line, V hint = Z, float facet = 0) {
        vector<M> axis(segments + 1);
        vector<Vertex> nodes(segments + 1);
        float arc = 0;
        V n = hint;
        vector<float> length;
        for (int i = 0; i <= segments; i++) {
            nodes[i] = line(float(i) / segments);
            if (i)
                arc += len(nodes[i].p - nodes[i - 1].p);
            length.push_back(arc);
        }
        for (int i = 0; i <= segments; i++) {
            V T = norm(nodes[min(i + 1, segments)].p - nodes[max(0, i - 1)].p);
            if (abs(dot(T, n)) > .98f)
                n = abs(T.y) > .8f ? X : Y;
            axis[i] = orient(T, n);
            n = axis[i].y;
        }
        grid(
            mat, sides, segments,
            [&](float u, float v) {
                int i = int(v * segments + .5f);
                float a = tau * u;
                auto b = nodes[i];
                V local{b.uv.x * cosf(a), b.uv.y * sinf(a), 0};
                return Vertex{b.p + axis[i] * local, b.col, local + Z * length[i]};
            },
            true, false, facet);
    }
    template <class F>
    void tube(int mat, int segments, int sides, F line, V colour, float rad, float end = -1, V hint = Z) {
        if (end < 0)
            end = rad;
        loft(
            mat, segments, sides, [&](float u) { return Vertex{line(u), colour, gray(mix(rad, end, u))}; },
            hint);
    }
    void ring(int mat, V center, M R, float radius, float width, V col, int nu = 40, int nv = 8) {
        grid(
            mat, nu, nv,
            [&](float u, float v) {
                V e{cosf(u * tau), sinf(u * tau), 0};
                V p = e * (radius + width * cosf(v * tau)) + Z * (width * sinf(v * tau));
                return Vertex{center + R * p, col, p};
            },
            true, true);
    }
    void box(int m, V center, V half, V col, M R = {}, int nu = 1, int nv = 1) {
        for (int k = 0; k < 3; k++) {
            M B = k == 0 ? M{} : k == 1 ? M{Y, Z, X} : M{Z, X, Y};
            for (int j : {-1, 1})
                grid(m, nu, nv, [&](float u, float v) {
                    V uv = (B * V{2 * u - 1, 2 * v - 1, float(j)}) * half;
                    return Vertex{center + R * uv, col, uv};
                });
        }
    }
    void solid(int m, V a, V b, float rad, V col, float rad2 = -1, int seg = 24, V hint = Y) {
        if (rad2 < 0)
            rad2 = rad;
        M B = orient(b - a, hint);
        grid(
            m, seg, 3,
            [&](float u, float v) {
                float r = (v < .2f || v > .8f) ? .00001f : v < .5f ? rad : rad2;
                V q{cosf(tau * u) * r, sinf(tau * u) * r, v < .5f ? 0.f : len(b - a)};
                V n = v < .2f   ? -Z
                      : v > .8f ? Z
                                : norm(V{cosf(tau * u), sinf(tau * u), (rad - rad2) / len(b - a)});
                return Vertex{a + B * q, col, q, B * n};
            },
            true);
    }
};
void flourish(Stage &d, V a, V b, V c, V e, V ink, float width, V axis = Z, int seg = 16) {
    d.loft(
        INK, seg, 7,
        [&](float u) {
            float r = width * (.033f + powf(max(.0001f, sinf(u * pi)), .72f));

            return Vertex{bez(a, b, c, e, u), ink, {r, r * .67f, 0}};
        },
        axis);
}
void lobe(Stage &d, int mat, V a, V b, V c, V e, V col, float width, float depth, V axis = Z,
          float power = .52f, float bias = 0, int seg = 16) {
    d.loft(
        mat, seg, 13,
        [&](float u) {
            float r = powf(max(.0001f, sinf(u * pi)), power) * (1 + bias * (u - .5f));
            return Vertex{bez(a, b, c, e, u), col, {r * width, r * depth, 0}};
        },
        axis);
}
struct Space {
    V p;
    M B{};
    V operator()(float x = 0, float y = 0, float z = 0) const { return p + B * V{x, y, z}; }
    V operator()(V q) const { return p + B * q; }
    Space child(V q, M r = {}) const { return {p + B * q, B * r}; }
};
struct Sec {
    float y, w, d, z = 0, x = 0;
};
template <class T> T spline(T b, T c, T d, T e, float t) {
    return c +
           (d - b + (b * 2.f - c * 5.f + d * 4.f - e + (c * 3.f - b - d * 3.f + e) * t) * t) * (.5f * t);
}
Sec section(const vector<Sec> &k, float v) {
    int n = int(k.size()) - 1;
    float u = v * n;
    int i = min(n - 1, int(u));
    float t = u - i;
    auto get = [&](float Sec::*p) {
        return spline(k[max(i - 1, 0)].*p, k[i].*p, k[i + 1].*p, k[min(n, i + 2)].*p, t);
    };
    return {get(&Sec::y), max(.0001f, get(&Sec::w)), max(.0001f, get(&Sec::d)), get(&Sec::z), get(&Sec::x)};
}
V wheel(float a) { return {cosf(a), sinf(a), 0}; }
V profile(Sec s, float a, float sharp = 1) {
    return {s.x + spow(sinf(a), sharp) * s.w, s.y, s.z + spow(cosf(a), sharp) * s.d};
}
void turn(Stage &d, int m, Space a, V c, const vector<Sec> &k, int nx = 32, int ny = 18, float sharp = 1) {
    d.grid(
        m, nx, ny,
        [&](float u, float v) {
            V q = profile(section(k, v), u * tau, sharp);
            return Vertex{a(q), c, q};
        },
        true);
}
void sphere(Stage &d, int m, Space a, V size, V c, int slices = 24) { d.ell(m, a.p, size, c, a.B, slices); }
void bead(Stage &d, int m, V a, float r, V c, int sl = 12) { d.ell(m, a, gray(r), c, {}, sl); }
