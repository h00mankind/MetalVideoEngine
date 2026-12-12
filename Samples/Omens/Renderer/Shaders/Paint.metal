void mark(thread V &c, float m, V color) { c = mix(c, color, saturate(m)); }
void pen(thread V &c, float m) { mark(c, m, ink); }
float eyeX(int sign, constant Panel &t) { return sign * (.296f - .012f * t.look) - t.yaw * .054f * t.look; }
float eyeY(constant Panel &t) { return .007f + .006f * t.look - .028f * (1 - t.look); }

V background(float x, float y, float rh, constant Panel &t) {
    float frame = t.f;
    float u = x / rh, v = y / rh;
    float h = u + v * (t.k - 1) * .14f;
    float a = noise2(h * 67, 5 * v + frame * .24f) + .61f * noise2(h * 199, v * 11 + frame * .55f) +
              .19f * noise2(h * 481, v * 31 + frame);
    float fire = .107f + .66f * sq(v) + .19f * a + .28f * s(.84f, 1.41f, a);
    return ink + t.dye.xyz * (fire * (.56f + .64f * t.force)) + paper * s(1.22f, 1.57f, a) * .47f;
}

V eyePaint(float x, float y, int sign, float lid, float low, constant Panel &t) {
    V dye = t.dye.xyz;
    float size = t.iris * (1 - .09f * t.force + .08f * (1 - t.look)) * (t.macro ? .88f : 1.f);
    float u = (x - eyeX(sign, t)) / size, v = (y - eyeY(t)) / size;
    float r = length(float2(u, v));
    float2 dir = r > 0.f ? float2(u, v) / r : float2(1.f, 0.f);
    float ray = noise2(dir.x * 46, dir.y * 46) + .53f * noise2(dir.x * 105, dir.y * 105);
    float iris = r + .027f * ray;
    V white = mix(paper, dye, .11f * t.force);
    white = mix(white, rgb(0x967d92) * .84f + dye * .14f, .83f * s(.068f, .028f, lid - y));
    white += dye * (.27f * t.force);
    V col = white;
    if (iris < 1.027f) {
        col =
            ink + dye * (.09f + .15f * (1 - v) + .31f * bell((r - .66f) * 6) + .21f * ray * s(.92f, .46f, v));
        col = mix(col, ink, .91f * s(.81f, 1.f, iris));
        col += dye * (.67f * line(iris - .74f, .014f, .026f) + .45f * s(-.44f, -.82f, v));
        float pupil = (t.k == 2 ? .425f : t.k == 1 ? .506f : .449f) - .097f * t.force;
        col = mix(col, ink, s(pupil + .034f, pupil - .015f, iris));
        col += dye * (.56f * line(r - pupil, .025f, .022f) + .37f * line(r - .94f, .012f, .011f));
        V accent = t.k == 0 ? rgb(0x738aff) : t.k == 1 ? rgb(0xb568ff) : rgb(0xffac16);
        col = mix(col, ink, .73f * s(-.11f, .57f, v));
        col += accent * (.58f * bell((r - .62f) * 7) * s(.025f, -.55f, v));
        col += dye * (.48f * bell((r - .704f) * 13) * s(-.05f, -.53f, v));
        float phi = .07f * sin(.113f * t.f);
        float shine = ellipse(u + .42f - phi, v - .32f, .183f, .127f) +
                      ellipse(u + .156f - phi, v - .495f, .06f, .052f) +
                      ellipse(u - .41f, v + .41f, .077f, .065f);
        float dx = u - .5f, dy = v + .229f;
        shine += .81f * (bell(dx * 44) * bell(dy * 7) + bell(dx * 7) * bell(dy * 44));
        shine += .6f * ellipse(u + .17f, v + .658f, .094f, .029f);
        if (t.macro) {
            float a = atan2(v, u);
            float orbit = .56f + .15f * sin(t.f * .18f + 2 * t.k);
            float bead = pow(max(0.f, cos((a + t.f * .029f) * (t.k == 0 ? 7 : t.k == 1 ? 4 : 12))), 8.f);
            col += dye * (.39f * line(iris - orbit, .008f, .012f) + bead * 1.56f * bell((r - orbit) * 25));
        }
        col += paper * shine * 1.36f;
        col = mix(white, col, s(1.027f, .98f, iris));
    }
    col +=
        dye * (t.force * ((t.macro ? .85f : .13f) * bell(r * 2.3f) + .43f * bell(v * 54) * bell(u * .85f)));
    col += paper * (float(t.macro) * s(t.k == 1 ? .88f : .75f, 1.f, t.force) *
                    s(.67f, .11f, r + .123f * ray) * 1.6f);
    return mix(col, ink, .64f * s(.007f, 0, y - low));
}

V portrait(V q, V base, constant Panel &t) {
    int k = t.k, j = q.x < 0 ? -1 : 1;
    float x = abs(q.x), y = q.y;
    float a = (x - .30f) / .215f, b = clamp(a, -1.f, 1.f);
    float arch = max(0.f, 1 - b * b), slant = k == 1 ? .032f : k == 0 ? .044f : .035f;
    float mid = .008f + slant * b;
    float top = mid + (arch > 0.f ? t.open * (k == 1 ? .135f : .109f) * pow(arch, .67f) : 0.f);
    float low = mid - (arch > 0.f ? t.open * (k == 1 ? .103f : .081f) * pow(arch, .78f) : 0.f);
    float aa = t.macro ? .00087f : .0025f;
    V shade = t.skin.xyz * V{.79f, .55f, .61f} + t.dye.xyz * .047f;
    V rose = rgb(0xe26077);
    float brow = (k == 0   ? .172f
                  : k == 1 ? .214f
                           : .192f) +
                 (k == 0 ? .064f : .043f) * a - .042f * a * a + .056f * s(-.1f, -1.f, a) * (1 - t.look);
    float eyeRange = pulse(-1.12f, -.88f, .93f, 1.33f, a);
    float bag = low - .037f - .02f * arch;
    float crease = top + .055f + .011f * b;
    V c;
    if (abs(a) < 1 && y > low && y < top) {
        c = eyePaint(q.x, y, j, top, low, t);
    } else {
        c = mix(base, rose, (k == 1 ? .253f : .158f) * bell((x - .374f) * 5.9f) * bell((y + .177f) * 9));

        mark(c, .46f * eyeRange * s(crease + .055f, crease - .032f, y) * s(bag - .027f, bag + .048f, y), shade);
        mark(c,
             .49f * s(.005f, -.002f, x - .046f + .054f * y) * pulse(-.298f, -.253f, -.018f, .08f, y) * (j < 0),
             shade);
        mark(c, .85f * line(y + .299f - .33f * x, .012f * s(.08f, 0, x), aa) * s(.081f, .057f, x), shade);
        mark(c, .74f * line(y + .293f - .17f * x, .004f, aa) * pulse(.019f, .036f, .05f, .081f, x),
             rgb(0x7c3734));
        mark(c, .82f * ellipse(x, y + .243f, .019f, .008f), paper);
        mark(c, .56f * ellipse(x - .367f, y + .154f, .046f, .008f), paper);
        if (k == 0) {
            float scar = q.x + .399f + .24f * y;
            mark(c, .72f * line(scar, .007f + .003f * sin(y * 31), aa) * pulse(-.58f, -.36f, .24f, .36f, y),
                 rgb(0x9f4b49));
            mark(c, .67f * line(scar - .012f, .003f, aa) * pulse(-.49f, -.27f, .22f, .31f, y), paper);
        }
        if (k == 1)
            pen(c, ellipse(q.x - .386f, y + .14f, .010f, .010f));
        if (k == 2 && j == 1) {
            float cross = abs(x - .458f) + .56f * abs(y + .164f);
            mark(c, s(.026f, .021f, cross), rgb(0xa15917));
            mark(c, s(.019f, .014f, cross), paper + t.dye.xyz * .4f);
            mark(c, ellipse(x - .413f, y + .207f, .008f, .009f), gold);
        }
    }
    float tail = max(0.f, a - 1);
    float wing = top + tail * .27f;
    float thick = (k == 1 ? .017f : .012f) * (.36f + .99f * s(-1.09f, .27f, a)) * s(1.32f, .94f, a);
    pen(c, line(y - wing, thick, aa) * pulse(-1.045f, -.94f, 1.22f, 1.32f, a));
    pen(c, line(y - low, .0034f + .0047f * s(-.3f, 1.f, b), aa) * pulse(-1.03f, -.79f, .97f, 1.05f, a));
    if (k == 1 && a > .55f && a < 1.25f) {
        #pragma unroll
        for (int i = 0; i < 4; i++) {
            float start = .619f + .111f * i;
            float anchor = .008f + slant * start + t.open * .135f * pow(1 - start * start, .67f);
            float tip = anchor + (a - start) * (.19f - .035f * i) + .42f * sq(a - start);
            pen(c, line(y - tip, .009f * s(start + .26f, start, a), aa) *
                       pulse(start - .06f, start, start + .19f, start + .27f, a));
        }
    }
    mark(c, line(y - crease, .0036f, aa) * eyeRange * .74f, rgb(0x76364a));
    mark(c, line(y - bag, .0031f, aa) * pulse(-.26f, .22f, .68f, 1.05f, a) * .46f, rgb(0x964c58));
    float bw = (k == 1 ? .013f : .021f) * pulse(-1.176f, -.81f, .369f, 1.32f, a);
    mark(c, line(y - brow, bw, aa) * pulse(-1.193f, -1.108f, 1.24f, 1.33f, a),
         k == 0   ? ink
         : k == 1 ? rgb(0x57142f)
                  : rgb(0x71401e));
    {
        float area = pulse(.199f, .27f, .446f, .54f, x) *
                     pulse(-.26f, -.158f, -.131f, -.098f, y - .28f * (x - .31f));
        if (area > 0) {
            float h = fract(91 * (x + .42f * y) + .12f * noise(q * 48));
            mark(c, area * s(.73f, .98f, h) * .46f, rose);
        }
    }
    float halfWidth = (k == 1 ? .147f : k == 0 ? .179f : .191f) * (.90f + .10f * t.look);
    float u = q.x / halfWidth;
    if (abs(u) < 1.035f) {
        float w = max(0.f, 1 - u * u);
        float grin = k == 2 ? .038f : k == 0 ? -.009f : .018f;
        float lip = -.454f + grin * sq(u) + (k == 2 ? .019f : .004f) * u - .005f * bell(u * 4);
        float gap = t.jaw * pow(w, .82f);
        float upper = lip + .26f * gap, bottom = lip - .74f * gap;
        float tint = k == 1 ? .72f : .32f;
        mark(c, tint * line(y - lip, .037f * w + .009f * bell((abs(u) - .304f) * 6), .012f), rose);
        mark(c, .46f * line(y - bottom + .027f, .015f * w, .013f), rgb(0xe68482));
        mark(c, .73f * ellipse(u + .14f, y - bottom + .023f, .236f, .005f), paper);
        if (y < upper && y > bottom) {
            c = rgb(0x501830);
            if (y > upper - .014f * w && gap > .018f)
                c = paper * .92f;
        }
        mark(c, .95f * line(y - upper, .0063f * (.37f + .63f * w), aa), rgb(0x431128));
        mark(c, .91f * line(y - bottom, .0042f * (.47f + .53f * w), aa), rgb(0x571327));
    }
    mark(c, .53f * line(y + .531f + .64f * t.jaw, .0059f, .009f) * s(.084f, .013f, x), shade);
    return c;
}
V material(int m, V p, V n, V eye, V c, V q, constant Panel &t, depth2d<float, access::sample> map) {
    if (m == INK || m == BRIGHT)
        return c;
    if (dot(n, eye) < 0)
        n = -n;
    float edge = dot(n, eye), l = dot(n, t.lamp.xyz);
    V hue = t.dye.xyz;
    float lit = l > .16f ? s(.16f, .213f, l) * s(.33f, .58f, shade(p, n, t, map)) : 0.f;
    V shade = c * V{.74f, .53f, .62f} + hue * .063f;
    V color = mix(shade, c, lit);
    if (m == HAIR) {
        V dark = mix(ink, c, .31f);
        float band = s(.193f, .07f, abs(n.y - .52f + .081f * noise(q * 17)));
        color = mix(dark, c, lit) + hue * (.04f + .21f * band + .24f * s(.32f, .17f, edge));
        if (t.k == 2)
            color = mix(rgb(0x352349), c, .322f + .51f * lit) + hue * band * .22f;
        color += paper * (.18f * band * lit) + hue * (.19f * band + .25f * s(.42f, .05f, edge));
        color += hue * (.25f * s(.13f, .024f, abs(n.y + .29f)) * s(.12f, .88f, l));
    } else if (m == SKIN) {
        float shadow = s(.29f, .16f, l) * s(.18f, .49f, abs(q.x));
        color =
            mix(mix(color, c, .24f + .42f * bell(q.x * 8) * bell((q.y + .24f) * 6)), ink, .247f * shadow);
        if (q.z > .05f)
            color = portrait(q, color, t);
    } else if (m == GOLD)
        color = mix(ink, gold, .27f + .68f * lit) + paper * s(.18f, .05f, abs(n.y - .31f));
    else if (m == CLOTH)
        color = c * (.41f + .69f * lit) + hue * (.21f * s(.42f, .13f, edge));
    if (lit < .84f) {
        float base = fract(57 * (q.x + .57f * q.y + .34f * q.z));
        if (base < .10f || base > .66f) {
            float hatch = fract(base + .098f * noise(q * 47));
            color = mix(color, ink, (1 - lit) * (m == SKIN ? .096f : .23f) * s(.76f, .96f, hatch));
        }
    }
    color += hue * ((.37f + .52f * t.force) * s(.32f, .09f, edge) + .16f * t.force);
    return color;
}
