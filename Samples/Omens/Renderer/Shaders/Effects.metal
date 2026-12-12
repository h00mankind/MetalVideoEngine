V auraTint(int k) { return k == 0 ? rgb(0x4233db) : k == 1 ? rgb(0x9622ca) : rgb(0x1b9b55); }
float auraPower(float f) {
    return .27f + .51f * s(4, 22, f) + .08f * s(24, 40, f) + .27f * pulse(69, 77, 80, 94, f);
}
float currents(float x, float y, float t, int k) {
    float a = noise2(7 * x + k * 17, 3 * y - t);
    float b = noise2(x * 17 + a * 1.7f, y * 5 - t * 1.52f);
    return a * .61f + b * .29f + .1f * noise2(48 * x + b * 2, 12 * y - 2.7f * t);
}
V aura(V c, float x, float y, float frame, int k, float bg, bool macro, V hue) {
    V deep = auraTint(k);
    float t = frame * .058f, energy = auraPower(frame) * (k == 2 ? .93f : 1.f);
    float swirl = currents(x, y, t, k);
    float side = abs(x);
    float edge = s(.136f, .29f, side) + .69f * s(.15f, .44f, abs(y));
    float phase = 9 * y - 1.81f * t + 2 * k + 3 * x;
    float drift = k == 0   ? .029f * sin(phase * 1.21f)
                  : k == 1 ? .049f * cos(phase * .67f)
                           : .031f * sin(1.45f * phase);
    float fan = side + .068f * swirl + drift - .021f * cos(phase * .62f);
    float wings = s(.166f, .306f, fan) + s(.224f, .527f, abs(y));
    float flame = .5f + .5f * sin(fan * 93 + 8 * swirl - 3 * t);
    float arc = fan - .254f + .012f * sin(phase * 2.1f);
    float core = abs(arc + .0185f) < .055f ? bell(arc * 218) + .54f * bell((arc + .037f) * 460) : 0.f;
    float veil = abs(arc + .019f) < .16f ? bell(arc * 37) + .39f * bell((arc + .038f) * 76) : 0.f;
    float strand = (.3f + .7f * s(.1f, .8f, flame)) * s(.16f, .27f, fan);
    float rim = bell((side - .218f) * 14) * (.66f + .34f * cos(phase));
    if (bg > 0) {
        V sky = ink + deep * (.04f + .86f * sq(.49f + swirl));
        sky += hue * (.09f + 1.12f * sq(.41f + swirl) + .16f * flame);
        sky += paper * (.63f * s(.43f, .82f, swirl) + .5f * core);
        c = mix(c, sky * energy, bg);
    }
    float face = 1 - s(.154f, .238f, side);
    float guard = 1 - face * s(.355f, .123f, abs(y));
    float gain = energy * guard * (macro ? .157f : k == 2 ? .66f : .89f);
    float opacity = gain * (.31f * strand + .27f * veil + .055f * wings);
    c = mix(c, deep * 1.18f, saturate(opacity));
    c += gain * ((deep * .83f + hue * .24f) * (.125f * edge + .16f * rim) +
                 hue * (.45f * strand + .51f * veil + .80f * core));
    c += gain * paper * (.84f * core * s(.16f, .28f, fan) * (.53f + .47f * sin(phase)) + .15f * strand);
    if (!macro) {
        for (int j = 0; j < 2; j++) {
            float phase2 = 5 * x + t * 1.22f + 2.6f * j + k;
            float path = y + .414f - 1.23f * x * x + .085f * sin(phase2) + .026f * swirl + .072f * j;
            if (abs(path) < .35f) {
                float width = .0025f + .009f * sq(.5f + .5f * cos(phase2 + .3f));
                float wave = bell(path / width);
                float tail = bell((path + .028f) * 250);
                float light = bell(path * 16);
                float pulse = .53f + .23f * cos(phase2 * .81f);
                c += gain * pulse *
                     (hue * (.61f * light + 1.21f * wave + .82f * tail) + paper * (.84f * wave + .43f * tail));
            }
        }
    }
    return c;
}

float2 gutters(float v, float reveal) {
    return float2(-1, 1) * (.283f + .093f * (1 - reveal)) + v * float2(-.115f, .098f);
}
int panelIndex(float2 xy, float2 size, float reveal) {
    float2 uv = (xy - .5f * size) * float2(1, -1) / size.y;
    float2 g = gutters(uv.y, reveal);
    return uv.x < g.x ? 0 : uv.x < g.y ? 1 : 2;
}
V effects(V c, float u, float v, bool bg, constant Panel &t) {
    int k = t.k, fi = int(t.f);
    float f = t.f, tx = t.tx, ty = t.ty, zoom = t.zoom, flash = t.flash, force = t.force, reveal = t.reveal;
    bool macro = t.macro, last = t.last;
    float2 g = gutters(v, reveal);
    float left = g.x, right = g.y;
    float dist = min(abs(u - left), abs(u - right));
    if (macro) {
        float dx = u - tx, dy = v - ty;
        float flare = bell(dy * 214) + .36f * bell(dy * 51) + .054f * bell(dy * 12);
        c += t.dye.xyz * flare * (.27f + 1.39f * zoom) * bell(dx * 2);
        float r = length(float2(dx, dy));
        if (r > .18f || flash > 0.f) {
            float2 dir = r > 0.f ? float2(dx, dy) / r : float2(1.f, 0.f);
            float ray = noise2(123 * dir.x, 123 * dir.y);
            c = mix(c, ink, s(.63f, 1.f, ray) * s(.18f, .54f, r) * .92f);
            if (flash > 0.f)
                c += paper * (flash * s(.55f, .025f, r + .069f * ray) * 1.95f);
        }
    }
    float wash = s(.16f, .51f, abs(v)) * .51f + s(.18f, .305f, abs(u - tx)) * .52f;
    if (wash > 0.f) {
        float speed = noise2((u + .12f * v) * 288, v * 13 + f * .37f) +
                      .5f * noise2((u + .12f * v) * 472, v * 6 + f * .64f);
        c += t.dye.xyz * (s(.67f, 1.35f, speed) * wash * (.29f + .91f * force));
        if (last) {
            float spray = noise2((u + .08f * v) * 323, v * 5 + f * .89f);
            c += paper * (.36f * flash + wash * s(.92f, 1.44f, speed));
            c = mix(c, ink, .88f * wash * s(.57f, 1.f, spray));
            c += t.dye.xyz * (.42f * wash * s(.46f, .95f, -spray));
        }
    } else if (last) {
        c += paper * (.36f * flash);
    }
    if (fi < 13)
        c = mix(V{.61f, .66f, .86f} * dot(c, V{.29f, .6f, .11f}), c, .48f + .24f * reveal);
    if (fi < 13 && k != 1)
        c = c * (.76f + .24f * s(0, 8, f + k - 1));
    {
        float grit = noise2(u * 349, v * 381 + fi / 3);
        float dust = noise2(u * 29 - v * 7, 18 * v + fi * .097f);
        c = c * (1.f + .041f * grit + .058f * dust);
    }
    c = aura(c, u - tx, v - ty, f, k, bg ? .83f : 0.f, macro, t.dye.xyz);
    if (dist < .019f) {
        float black = .0118f + .0025f * noise2(v * 57, fi / 3) + .0018f * noise2(v * 276, fi / 2);
        float rim = dist - black;
        c = mix(ink, c, s(-.001f, .001f, rim));
        if (rim < .002f)
            c = c * s(-.002f, .001f, rim);
    }
    return c;
}
