#include "Geometry.hpp"
#include <cstdio>
#include <new>

static_assert(sizeof(Vertex) == 48 && sizeof(Face) == 16);
static_assert(sizeof(Panel) == 208 && sizeof(Spark) == 32);

namespace {
constexpr int divideAt = 13, macroAt = 41, strikeAt = 73, endAt = 96;
const V paper = rgb(0xfff9ed), ink = rgb(0x090813), gold = rgb(0xedaa4a);
struct Actor {
    V dye, skin, hair;
    float yaw, roll, iris, jaw;
};
const Actor cast[] = {{rgb(0x10dfff), rgb(0xe7a381), rgb(0x1d2248), .37f, .086f, .116f, .977f},
                      {rgb(0xff398c), rgb(0xffdfd3), rgb(0x721944), -.19f, -.086f, .139f, .902f},
                      {rgb(0xc0ff4f), rgb(0xffcca2), rgb(0xffebc9), -.34f, -.105f, .112f, .951f}};
struct Take {
    int k;
    Actor model;
    float f, look, open, jaw, force, wind;
    bool macro;
};
thread_local Take take;
float widthAt(float y) {
    float jaw = take.model.jaw;
    float h = clamp((y + .9f) / 1.83f, 0.f, 1.f);
    float chin = (take.k == 0 ? .071f : take.k == 1 ? .025f : .05f) * bell((y + .705f) * 7.4f);
    float half = .66f * powf(max(0.f, 4 * h * (1 - h)), .51f);
    return .007f + half * (1 - .26f * s(-.285f, -.89f, y)) * mix(1.f, jaw, s(-.26f, -.71f, y)) +
           chin * .46f;
}
float front(float x, float y) {
    float ax = abs(x), u = ax / max(.01f, widthAt(y));
    float curve = sqrtf(max(0.f, 1 - u * u));
    float dome = .655f - .49f * s(.48f, .96f, y) - .055f * s(-.47f, -.89f, y);
    float z = -.08f + dome * (.63f * curve + .37f * sqrtf(curve));
    float nose = bell(x * 17) * (.061f * bell((y + .115f) * 5) + .069f * bell((y + .25f) * 14));
    float socket = bell((ax - .30f) * 4.7f) * bell((y - .024f) * 8);
    float brow = bell((ax - .265f) * 4.2f) * bell((y - .183f) * 14);
    float lid = bell((ax - .3f) * 5.25f) * bell((y - .015f - .2f * (ax - .3f)) * 10);
    float gape = bell(x * 5) * bell((y + .476f) * 10);
    return z + nose - .021f * socket + .016f * brow + .021f * lid * take.open - .174f * take.jaw * gape +
           .04f * bell((y + .448f) * 14) * bell(x * 5) +
           .034f * bell((ax - .365f) * 6) * bell((y + .181f) * 9);
}
float eyeX(int sign) { return sign * (.296f - .012f * take.look) - take.model.yaw * .054f * take.look; }
float eyeY() { return .007f + .006f * take.look - .028f * (1 - take.look); }

void locks(Stage &d, Space head) {
    auto &t = take;
    int k = t.k;
    V hair = t.model.hair;
    float wind = t.wind;
    sphere(d, HAIR, head.child({0, .358f, -.176f}), {.742f, .69f, .745f}, hair, 48);
    auto lock = [&](V root, V mid, V tip, float width, int seed, float depth = .35f) {
        float flutter = wind * (.062f + .122f * rnd(seed)) + .035f * sinf(t.f * .234f + seed);
        tip.y += flutter;
        tip.x += flutter * (k == 1 ? -.78f : tip.x * .53f);
        mid.y += flutter * .19f;
        auto at = [&](float u) { return bez(root, mid, tip, u); };
        d.loft(
            HAIR, 23, 10,
            [&](float u) {
                float r = width * (.002f + (.68f + .48f * s(0, .33f, u)) * powf(1 - u, .83f));
                return Vertex{head(at(u)), hair, {r, r * depth, 0}};
            },
            head.B.z, .49f);
        for (int n = 0; n < 3; n++) {
            V e = tip + V{.062f * bipolar(seed + 4 * n), .061f * bipolar(seed + n + 11), .037f};
            V c = mid + V{width * .65f * bipolar(seed + n), 0, width * .53f};
            d.tube(
                INK, 18, 5, [&](float u) { return head(bez(root, c, e, u)); },
                n == 2 ? hair * .81f + t.model.dye * .39f : ink, .0039f, .0003f);
        }
    };
    for (int side : {-1, 1}) {
        float j = side;
        for (int i = 0; i < 15; i++) {
            int seed = 41 * i + side + 2;
            float a = i / 14.f, extra = .26f * rnd(seed), x = .57f + .49f * a;
            V b{j * (.18f + .39f * a), .72f - .86f * a, -.068f};
            V m{j * (.77f + .22f * a), 1.14f - 1.31f * a, .065f};
            V e{j * (x + extra), 1.37f - 1.93f * a + extra, -.18f};
            if (k == 0) {
                b = {j * (.33f + .21f * a), .59f - .52f * a, -.235f};
                m = {j * (.61f + .12f * a), .92f - 1.07f * a, .052f};
                e = {j * (.81f + .14f * rnd(seed)) - .115f, .93f - 1.51f * a + .16f * rnd(seed + 5), -.38f};
            }
            if (k == 1) {
                b = {j * .42f, .62f - .46f * a, -.26f};
                m = {j * (.78f + .22f * a), .26f - a * .84f, -.03f};
                e = {j * (.8f + .68f * a + extra), -.78f - a * .43f + extra, -.36f};
            }
            if (k == 2) {
                e = {.88f - 1.92f * a + .19f * bipolar(seed),
                     1.035f + .125f * sinf(pi * a) + .16f * rnd(seed), -.31f};
                b = {j * (.56f - .18f * a), .42f + .23f * a, -.22f};
                m = {e.x * .8f + .29f, .9f + .123f * rnd(seed + 11), .04f};
                if (i >= 10) {
                    e = {j * (.83f + .15f * rnd(seed)), .79f - .23f * (i - 10), -.19f};
                    m = {j * .73f, .53f - .17f * (i - 10), .04f};
                }
            }
            lock(b, m, e, .129f + .049f * rnd(seed + 119), seed, .61f);
        }
        for (int i = 0; i < 4; i++) {
            float x = .58f + .038f * i;
            lock({.38f * j, .60f, .398f}, {x * j, .388f, .54f},
                 {j * (x + .057f * bipolar(i + 51)), (k == 1 ? -.74f : -.19f) + .116f * i, .34f}, .108f,
                 i + 12);
        }
    }
    for (int j : {-1, 1}) {
        for (int i = 0; i < (k == 1 ? 9 : 3); i++) {
            float a = i / 9.f, flutter = .088f * sin(.14f * t.f - 2.6f * a + j);
            float length = k == 1 ? 1.82f + .58f * rnd(74 + i) : .73f + .23f * rnd(74 + i);
            V b{j * (.388f + .144f * a), .682f, .351f};
            V mid{j * (.74f + .21f * a), .235f, .44f};
            V tip{j * (.564f + .339f * a + flutter + .138f * wind), .71f - length + wind * .194f,
                  .669f - .13f * a};
            lobe(d, HAIR, head(b), head(mid), head(j * (.51f + .21f * a), k == 1 ? -.44f : .005f, .537f),
                 head(tip), hair, .047f + .029f * a, .029f, head.B.z, .88f, -1.18f, 31);
            V e = tip + X * (.06f * sin(i * 19) + .02f);
            d.tube(
                INK, 34, 5,
                [&](float u) {
                    return head(bez(b, mid + Z * .06f,
                                    V{j * (.55f + .18f * a), k == 1 ? -.43f : .02f, .49f}, e, u));
                },
                i % 3 == 1 ? t.model.dye * .7f : ink, .0058f, .0003f);
        }
    }
    for (int j : {-1, 1})
        for (int i = 0; i < 6; i++) {
            float u = i / 5.f, phase = t.f * .136f + 1.5f * u + j;
            float lift = .11f * sinf(phase) + wind * .18f;
            V start{j * (.3f + .17f * u), .747f, .42f};
            V bend{j * (.72f + .09f * u), .48f + .23f * u, .63f};
            V mid{j * (.482f + .19f * u), -.278f, .55f};
            V end{j * (.63f + .39f * u + lift), -.422f - .29f * u + lift, .53f};
            if (k == 1) {
                mid.x = j * (.44f + .23f * u);
                end.y -= .55f;
                end.x = j * (.43f + .63f * u + lift);
            }
            V color = i % 3 == 0 ? t.model.dye * .73f : hair * .51f;
            d.tube(
                INK, 34, 5, [&](float a) { return head(bez(start, bend, mid, end, a)); }, color, .0074f,
                .0002f);
        }
    for (int i = 0; i < 13; i++) {
        float u = i / 12.f;
        float x = 1.22f * u - .61f;
        float rise = (k == 0 ? .175f : k == 1 ? .022f : .191f) * rnd(i + 99);
        float drift = k == 0 ? -.35f : k == 1 ? -.24f : .25f;
        lock({x * .55f, .73f, .14f}, {x, .99f + rise - .62f * x * x, .341f},
             {x + drift, .94f + rise - .87f * x * x, .38f}, .139f, i * 17 + 412);
    }
    for (int i = 0; i < 16; i++) {
        float u = i / 15.f, x = 1.26f * u - .63f;
        int seed = i * 87;
        float rim = sqrtf(max(0.f, 1 - sq(x / .805f)));
        V b{x * .61f, .789f, .35f}, m{x, .684f, .75f * rim};
        V tip{x, .31f + .19f * rnd(seed), .68f * rim};
        if (k == 0) {
            b.x -= .19f;
            m.x -= .18f;
            tip.x += .096f;
            tip.y -= i % 5 == 2 ? .248f : .072f;
        } else if (k == 1) {
            b.x += .108f;
            m.x += .119f;
            tip.x -= .073f;
            tip.y = .141f + .163f * rnd(seed) - .224f * abs(x);
            tip.z = .747f * rim;
        } else {
            b.x += .24f;
            m.x += .11f;
            tip.x -= .12f;
            tip.y = .54f + .086f * rnd(seed) - .30f * abs(x);
            if (i == 9 || i == 11) {
                tip.y = .046f;
                tip.x = -.109f;
            }
        }
        lock(b, m, tip, .124f + .06f * rnd(seed + 123), seed, .51f);
    }
}
void actor(Stage &d, Space h) {
    auto &t = take;
    int k = t.k;
    V skin = t.model.skin;
    d.grid(
        SKIN, 172, 114,
        [&](float u, float v) {
            float y = -.8999f + v * 1.8298f;
            float x = widthAt(y) * sinf(u * tau);
            float z = cosf(u * tau) > 0
                          ? front(x, y)
                          : -.08f + .74f * cosf(u * tau) * s(-.88f, -.24f, y) * s(.94f, .63f, y);
            float chin = s(-.696f, -.90f, y);
            z = mix(z, .386f + .032f * cosf(u * tau), chin * chin);
            y += .043f * chin * chin;
            V q{x, y, z};
            return Vertex{h(q - Y * (.45f * t.jaw * s(-.48f, -.81f, y))), skin, q};
        },
        true);
    for (int j : {-1, 1}) {
        Space ear = h.child({.65f * j, -.122f, -.04f}, rz(-.34f * j));
        sphere(d, MATTE, ear, {.129f, .232f, .107f}, skin);
        sphere(d, MATTE, ear.child({0, .028f, .059f}), {.076f, .145f, .07f}, skin * .71f);
        flourish(d, ear(-.05f, .11f, .136f), ear(.07f, .18f, .155f), ear(.11f, .063f, .12f),
                 ear(-.022f, -.05f, .157f), ink, .009f);
        if (k != 2) {
            d.ring(GOLD, ear(0, -.252f, .119f), h.B, k == 1 ? .107f : .065f, .012f, gold);
            if (k == 1)
                d.solid(GOLD, ear(0, -.329f, .122f), ear(-.067f, -.582f, .131f), .021f, gold, .002f, 5);
        }
    }
    Space body = h.child({0, -.73f, -.13f}, rx(.066f) * ry(-t.model.yaw * .68f) * rz(-t.model.roll * .6f));
    turn(d, MATTE, body, skin,
         {{-1.33f, .45f, .36f}, {-.37f, .318f, .287f}, {.16f, .32f, .341f}, {.49f, .41f, .31f}}, 32, 14);
    V fabric = k == 0 ? rgb(0x18234d) : k == 1 ? rgb(0x3a162f) : rgb(0x243338);
    turn(d, CLOTH, body, fabric,
         {{-3.2f, 1.62f, .62f},
          {-1.38f, 1.59f, .62f},
          {-.81f, 1.5f, .55f},
          {-.52f, 1.12f, .483f},
          {-.32f, .46f, .391f}},
         52, 25, .8f);
    for (int j : {-1, 1}) {
        float side = j;
        d.grid(
            CLOTH, 32, 24,
            [&](float u, float v) {
                float ang = side * (.062f + u * 3.06f);
                float rad = .543f + .194f * v + .196f * u;
                float height = k == 0 ? .487f : k == 1 ? .367f : .315f;
                V p = V{sinf(ang) * rad, -.856f + v * height * (1 + .28f * sinf(pi * u)) + .28f * u,
                        cosf(ang) * rad};
                p.y += .19f * sin(ang * side * 1.4f) + .11f * t.wind * u;
                return Vertex{body(p), v > .914f ? t.model.dye * .74f : fabric, p};
            },
            false, false, .32f);
        if (k == 1) {
            for (int i = 0; i < 2; i++) {
                float z = .68f - .018f * i;
                d.solid(GOLD, body(.137f * side, -.614f - .101f * i, z),
                        body(.137f * side, -.614f - .101f * i, z + .024f), .027f, gold, .027f, 12);
            }
        }
        for (int i = 0; i < 3; i++) {
            float y = -.59f - .121f * i;
            lobe(d, CLOTH, body(.46f * side, y, .251f), body(.64f * side, y + .03f, .403f),
                 body(1.13f * side, y - .04f, .422f), body(1.56f * side, y - .32f, .11f),
                 fabric * (1.34f - .1f * i), .055f, .036f);
        }
    }
    locks(d, h);
    if (k == 1) {
        Space pin = h.child({.522f, .453f, .588f}, rz(-.23f) * ry(.46f));
        for (int i = 0; i < 5; i++) {
            float angle = tau * i / 5 + .27f;
            V e = wheel(angle);
            lobe(d, GOLD, pin(e * .019f), pin(e * .056f + Z * .036f), pin(e * .092f + Z * .033f),
                 pin(e * .146f), gold, .037f, .018f, pin.B.z);
        }
        bead(d, BRIGHT, pin(0, 0, .04f), .034f, paper * 1.73f);
        for (int i = 0; i < 8; i++)
            bead(d, GOLD, pin(.116f + i * .018f, .082f + .018f * i, -.024f * i), .017f - i * .001f, gold);
    }
    for (int j : {-1, 1}) {
        for (int i = 0; i < 2; i++) {
            float drop = .07f * i;
            d.tube(
                GOLD, 28, 6,
                [&](float u) {
                    float ang = (.029f + u * 1.14f) * j;
                    return body(.915f * sinf(ang),
                                -.873f + .169f * u + .081f * u * u - drop + .021f * sin(u * pi),
                                .703f * cosf(ang));
                },
                gold, .008f, .006f);
        }
    }
    Space jewel = body.child({0, -.921f, .688f}, rz(pi * .25f));
    d.box(GOLD, jewel(), {.105f, .105f, .021f}, gold, jewel.B);
    d.box(INK, jewel(0, 0, .022f), {.083f, .083f, .013f}, ink, jewel.B);
    d.box(BRIGHT, jewel(0, 0, .038f), {.061f, .061f, .014f}, t.model.dye * 1.46f, jewel.B);
    bead(d, BRIGHT, jewel(0, 0, .056f), .024f, paper * 1.22f);
}

float auraPower(float f) {
    return .27f + .51f * s(4, 22, f) + .08f * s(24, 40, f) + .27f * pulse(69, 77, 80, 94, f);
}

void sparks(Stage &d, int W, int H, int k, float tx, float ty, bool macro) {
    for (int i = 0; i < 119; i++) {
        int seed = 61 * i + 329 * k;
        float age = frac(rnd(seed) + take.f * (.009f + .017f * rnd(seed + 1)));
        float x = .68f * bipolar(seed + 2) * .50f + .048f * sinf(age * 7.4f + seed);
        float y = 1.24f * age - .62f;
        float clear = s(.132f, .241f, abs(x)) + .94f * s(.14f, .323f, abs(y - ty));
        float size = .0013f + .0057f * pow4(rnd(seed + 4));
        float gain =
            auraPower(take.f) * min(1.f, clear) * pulse(.05f, .15f, .86f, .97f, age) * (macro ? .28f : 1.f);
        if (gain < .03f)
            continue;
        bool star = i % 9 == 0;
        float cx = .5f * W + (tx + x) * H, cy = (.5f - y) * H;
        float r = size * H;
        int reach = ceilf(r * (star ? 8.f : 4.7f));

        int kind = star ? 1 : (k == 1 && i % 4 == 0 ? 2 : 0);
        d.sparks.push_back({{cx, cy, r, gain}, {float(reach), float(kind), age * 7 + seed, sinf(seed)}});
    }
}

simd_float4 row(V v, float w = 0) { return {v.x, v.y, v.z, w}; }

simd_float4x4 rows(simd_float4 x, simd_float4 y, simd_float4 z, simd_float4 w) {
    return simd_transpose(simd_float4x4{x, y, z, w});
}
}

Stage *createStage() { return new (std::nothrow) Stage; }
void destroyStage(Stage *stage) { delete stage; }

Scene makeScene(Stage *storage, int w, int height, int sz, int fi, int k) {
    Stage &stage = *storage;
    stage.verts.clear();
    stage.faces.clear();
    stage.sparks.clear();
    float f = fi;
    bool macro = fi >= macroAt && fi < strikeAt, last = fi >= strikeAt;
    float reveal = s(0, divideAt, f), push = s(divideAt, macroAt, f);
    float zoom = s(macroAt, strikeAt, f), release = s(strikeAt, endAt - 1, f);
    float force = macro ? .23f + .77f * zoom : last ? .75f - .32f * release : .20f * push;
    float flash = pulse(68, 73, 73, 76, f);
    Actor g = cast[k];
    float look = s(2 + k * 3, 21 + k * 3, f);
    float open = .006f + .875f * s(6 + k * 2, 16 + k * 3, f) + .21f * s(39, 55, f);
    float jaw = (k == 1 ? .004f : k == 0 ? .005f : .014f) * look;
    if (last)
        jaw = (k == 1 ? .018f : k == 0 ? .042f : .032f) * (.22f + .78f * pulse(73, 79, 81, 95, f));
    float wind = .24f * push + .54f * s(64, 80, f) + .16f * sin(.31f * f) + .26f * reveal;
    if (last)
        open = (k == 1 ? .993f : .936f) - .096f * release;
    take = {k, g, f, look, open, jaw, force, wind, macro};
    float yaw = g.yaw * (1.41f - .51f * look) + .082f * (k - 1) * push;
    float pitch = .189f - .205f * look + .056f * push;
    float roll = g.roll + .05f * sin(.105f * f + k);
    float size = .26f + .03f * reveal + .033f * push;
    float ty = .062f + .023f * look;
    float tx = (k - 1) * .590f;
    V aim{0, .015f, .356f};
    if (macro) {
        int sign = k == 0 ? -1 : 1;
        float x = eyeX(sign), y = eyeY();
        aim = {x, y, front(x, y)};
        size = (k == 1 ? 1.66f : 1.81f) + zoom * (k == 1 ? 1.08f : 1.23f);
        yaw = g.yaw * .57f;
        pitch = .018f;
        roll = k == 1 ? .105f : k == 0 ? .184f : -.196f;
        ty = (k == 1 ? .027f : k == 0 ? .061f : -.03f) - .024f * zoom;
        tx += (1 - zoom) * .024f * (k - 1);
    }
    if (last) {
        size = .345f - .069f * release;
        ty = .086f;
        yaw = g.yaw * (.52f + .53f * release);
        if (k == 1)
            yaw = .22f - .47f * release;
        pitch = k == 1 ? .133f - .12f * release : -.114f + .078f * release;
        roll = g.roll * (1.11f - .51f * release);
    }
    float shake = (.017f * bell((f - 76) * .21f) + .009f * bell((f - 14) * .28f));
    tx += shake * bipolar(fi * 361);
    ty += shake * bipolar(fi * 812);
    Space h{{tx / size, ty / size, 0}, rz(roll) * rx(pitch) * ry(yaw)};
    h.p = h.p - h.B * aim;

    actor(stage, h);
    sparks(stage, w, height, k, tx, ty, macro);

    V eye{0, 0, 5.9f};
    float focal = eye.z * (2 * w) / (float(w) / height / size);
    M light = orient({k == 2 ? -.68f : .68f, .79f, .54f});
    float scale = sz / 3.51f;
    auto axis = [&](V v) { return row(v, -dot(v, h.p)); };
    simd_float4 W{0, 0, 0, 1};
    auto lx = axis(light.x), ly = axis(light.y), lz = axis(light.z);
    Scene scene{};
    scene.camera = rows(row(X * (focal / w)), row(Y * (focal / height)), W * .05f, row(-Z, eye.z));
    auto halfTexel = W / sz;
    scene.shadow =
        rows(lx * (2 * scale / sz) + halfTexel, -ly * (2 * scale / sz) - halfTexel, lz / 16.f + W * .5f, W);
    scene.panel = {row(eye),
                   row(light.z),
                   row(g.dye),
                   row(g.skin),
                   rows(lx, ly, lz, W),
                   focal,
                   eye.z,
                   scale,
                   .022f,
                   f,
                   look,
                   open,
                   jaw,
                   force,
                   g.yaw,
                   g.iris,
                   tx,
                   ty,
                   reveal,
                   zoom,
                   flash,
                   k,
                   macro,
                   last,
                   0};
    scene.vertices = stage.verts.data();
    scene.faces = stage.faces.data();
    scene.sparks = stage.sparks.data();
    scene.vertexCount = int(stage.verts.size());
    scene.faceCount = int(stage.faces.size());
    scene.sparkCount = int(stage.sparks.size());
    for (auto m : {PANE, BRIGHT, LAMP, SKY, INK, SPECK, HATCH})
        scene.nonCasters |= 1u << m;
    return scene;
}

int writeScore(void) {
    constexpr int rate = 48000, samples = endAt * rate / 24;
    vector<float> track(samples * 2);
    float rumble = 0, air = 0;
    for (int i = 0; i < samples; i++) {
        float f = i * 24.f / rate, t = f / 24.f;
        float white = bipolar(i + 110271);
        rumble += .024f * (white - rumble);
        air += .38f * (white - air);
        float swell = pulse(0, 12, 12, 16, f) + pulse(17, 39, 40, 43, f) * .8f +
                      pulse(42, 71, 71, 73, f) * 1.4f;
        float bass = (.08f + .13f * swell) * sinf(tau * (43 * t + 1.01f * t * t));
        float body = swell * (.42f * rumble + .058f * air) + bass;
        for (int channel = 0; channel < 2; channel++) {
            float v = body;
            for (int j = 0; j < 3; j++) {
                float age = (f - (j == 0 ? divideAt : j == 1 ? macroAt : strikeAt)) / 24;
                if (age < 0) continue;
                float gain = j == 2 ? 1.23f : j == 0 ? .79f : .55f;
                float pitch = j == 2 ? 39 : j == 1 ? 91 : 61;
                v += gain * (.62f * expf(-6 * age) * sinf(tau * (pitch * age + 2.88f * (1 - expf(-49 * age)))) +
                             .39f * white * expf(-88 * age) + .47f * air * expf(-12 * age) +
                             .95f * rumble * expf(-5 * age));
                for (float ratio : {1.f, 1.51f, 2.11f, 3.78f}) {
                    float hz = (j == 2 ? 291 : j == 1 ? 580 : 387) * ratio + channel * 2;
                    // Match the original -O3 build even when SwiftPM optimizes for size.
                    v = fmaf(gain * .056f * sinf(tau * hz * age), expf(-age * ratio * 2.8f), v);
                }
            }
            float whine = pulse(42, 69, 70, 72, f);
            v += .055f * whine * sinf(tau * ((210 + 3 * channel) * t + 46 * t * t * t));
            track[2 * i + channel] = .86f * tanhf(v) * pulse(0, 3, 89, endAt, f);
        }
    }
    return fwrite(track.data(), sizeof(float), track.size(), stdout) == track.size() && fflush(stdout) == 0;
}
