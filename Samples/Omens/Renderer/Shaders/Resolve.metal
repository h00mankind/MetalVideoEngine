using Visibility = texture2d<uint, access::read>;

constant uint faceMask = 0x01FFFFFFu;
inline float2 unpackBary(uint p) { return float2(float(p & 0xFFFFu), float(p >> 16)) * (1.f / 65535.f); }
constant uint inkBits = 7, inkMask = (1u << inkBits) - 1, coverageShift = 3 * inkBits;
constant float maxCoverage = float((1u << (32 - coverageShift)) - 1);

struct PanelSlice {
    int x;
    float invNear;
};

void stroke(int2 xy, int2 step, uint ax, uint bx, Visibility samples, depth2d<float, access::read> depthTex,
            constant Panel &t, float invNear, device const Vertex *verts, device const uint4 *faces,
            device atomic_uint *marks) {
    uint fa = ax & faceMask, fb = bx & faceMask;
    int ma = fa == 0 ? SKY : int(ax >> 25);
    int mb = fb == 0 ? SKY : int(bx >> 25);
    if (ma == INK || ma == SPECK || mb == INK || mb == SPECK)
        return;
    if ((ma <= INK || ma == HATCH) && (mb <= INK || mb == HATCH))
        return;
    float da = depthTex.read(uint2(xy));
    float db = depthTex.read(uint2(xy + step));
    int2 aXY = xy;
    if (db > da) {
        uint tf = fa; fa = fb; fb = tf;
        int tm = ma; ma = mb; mb = tm;
        float td = da; da = db; db = td;
        aXY = xy + step;
    }
    if (fa == 0 || ma <= INK || ma == SPECK || ma == HATCH)
        return;
    float gap = db > 0 ? (da / db - 1) * t.focal : 1000;
    if (ma == mb && gap < 47)
        return;
    bool edge = mb <= DECOR || gap > 10;
    Surface hit = surface(fa, unpackBary(samples.read(uint2(aXY)).y), verts, faces);
    V n = hit.n;
    int2 size = int2(samples.get_width(), samples.get_height()) / 2;
    if (dot(n, V(size.x - xy.x, xy.y - size.y, t.focal)) < 0)
        n = -n;
    if (edge) {
        float2 outward = 0;
        float thresh = da * (1 - 26 / t.focal);
        int2 maxCoord = size * 2 - 1;
        for (int i = 0; i < 12; i++) {
            float angle = i * (M_PI_F / 6);
            float2 d = float2(cos(angle), sin(angle));
            int2 q = clamp(xy + int2(round(d * 5)), int2(0), maxCoord);
            uint sp = samples.read(uint2(q)).x;
            uint sf = sp & faceMask;
            if (sf == 0 || (sp >> 25) <= DECOR || depthTex.read(uint2(q)) < thresh)
                outward += d * float2(1, -1);
        }
        if (dot(outward, outward) > .5f)
            n = V(normalize(outward), 0);
    }
    float f = saturate(-n.y * .84f + n.x * .27f + .31f);
    float thick = edge ? 1.18f + .95f * f : .65f + .33f * f;
    if (ma == EYE || ma == IRIS || ma == FOLD)
        thick *= .48f;
    float r = thick * .5f * (size.x / 1024.f) * clamp(sqrt(t.focus * (da * invNear)), .47f, 1.11f);
    float2 center = float2(2 * xy + step - 1) * .25f;
    int2 lo = max(int2(0), int2(center - r - .75f)), hi = min(size - 1, int2(center + r + .75f));
    uint3 color = uint3(clamp(hit.col * V(.163f, .08f, .149f) + V(13.5, 7.5, 24.5), 0.f, float(inkMask)));
    uint packed = (color.r << (2 * inkBits)) | (color.g << inkBits) | color.b;
    for (int y = lo.y; y <= hi.y; y++)
        for (int x = lo.x; x <= hi.x; x++) {
            if (panelIndex(float2(x, y), float2(size), t.reveal) != t.k)
                continue;
            uint cover = uint(maxCoverage * saturate(r + .535f - distance(float2(x, y), center)) + .5f);
            if (cover)
                atomic_fetch_max_explicit(marks + y * size.x + x, (cover << coverageShift) | packed,
                                          memory_order_relaxed);
        }
}

kernel void contours(Visibility samples [[texture(0)]], depth2d<float, access::read> depthTex [[texture(1)]],
                     constant Panel &t [[buffer(0)]], device const Vertex *verts [[buffer(1)]],
                     device const uint4 *faces [[buffer(2)]], device atomic_uint *marks [[buffer(3)]],
                     constant PanelSlice &range [[buffer(4)]], uint2 tid [[thread_position_in_grid]]) {
    uint2 xy = uint2(tid.x + uint(range.x), tid.y);
    uint a = samples.read(xy).x;
    uint bx = samples.read(xy + uint2(1, 0)).x;
    if (a != bx)
        stroke(int2(xy), int2(1, 0), a, bx, samples, depthTex, t, range.invNear, verts, faces, marks);
    uint by = samples.read(xy + uint2(0, 1)).x;
    if (a != by)
        stroke(int2(xy), int2(0, 1), a, by, samples, depthTex, t, range.invNear, verts, faces, marks);
}

struct Sprite {
    float4 p [[position]];
    uint index [[flat]];
};
vertex Sprite sparkVertex(uint i [[vertex_id]], uint j [[instance_id]],
                          device const Spark *sparks [[buffer(0)]], constant float2 &size [[buffer(1)]]) {
    Spark a = sparks[j];
    float2 xy = trunc(a.position.xy) - a.shape.x + float2(i % 2, i / 2) * (2 * a.shape.x + 1);
    return {float4(xy / size * float2(2, -2) + float2(-1, 1), 0, 1), j};
}
fragment float4 sparkColor(Sprite in [[stage_in]], device const Spark *sparks [[buffer(0)]],
                           constant Panel &t [[buffer(1)]]) {
    Spark a = sparks[in.index];
    float2 uv = (floor(in.p.xy) - a.position.xy) / a.position.z;
    float u = uv.x, v = uv.y, gain = a.position.w;
    V hue = t.dye.xyz;
    if (a.shape.y == 2) {
        float angle = a.shape.z;
        float x = .52f * (u * cos(angle) + v * sin(angle));
        float y = .52f * (v * cos(angle) - u * sin(angle));
        float petal = s(1.1f, .73f, sq(x + .36f * sq(y)) + sq(.59f * y));
        return float4(gain * (hue * 1.33f + paper * .49f) * petal, 0);
    }
    bool star = a.shape.y == 1;
    u += v * (star ? .09f : .37f * a.shape.w);
    float halo = bell(u * .38f) * bell(v * .3f);
    float core = bell(u * 1.51f) * bell(v * .71f);
    if (star)
        core += bell(u * 3.2f) * bell(v * .241f) + bell(v * 3.7f) * bell(u * .29f);
    return float4(gain * (hue * (halo * .64f + core * 1.67f) + paper * (1.83f * core)), 0);
}

kernel void shadePanel(Visibility samples [[texture(0)]],
                       depth2d<float, access::sample> shadow [[texture(1)]],
                       texture2d<float, access::write> plate [[texture(2)]],
                       texture2d<float, access::read> sparks [[texture(3)]], constant Panel &t [[buffer(0)]],
                       device const Vertex *verts [[buffer(1)]],
                       device const uint4 *faces [[buffer(2)]], device const uint *marks [[buffer(3)]],
                       constant PanelSlice &range [[buffer(4)]], uint2 tid [[thread_position_in_grid]]) {
    uint2 xy = uint2(tid.x + uint(range.x), tid.y);
    float2 size = float2(plate.get_width(), plate.get_height());
    if (panelIndex(float2(xy), size, t.reveal) != t.k)
        return;
    uint2 hits[4];
    for (uint i = 0; i < 4; i++)
        hits[i] = samples.read(xy * 2 + uint2(i % 2, i / 2)).xy;
    uint f0 = hits[0].x & faceMask, f1 = hits[1].x & faceMask;
    uint f2 = hits[2].x & faceMask, f3 = hits[3].x & faceMask;
    if ((f0 | f1 | f2 | f3) == 0) {
        V c = background(xy.x * 2, xy.y * 2, size.y * 2, t);
        uint mark = marks[xy.y * plate.get_width() + xy.x];
        if (mark) {
            V strokeColor = V((mark >> (2 * inkBits)) & inkMask, (mark >> inkBits) & inkMask, mark & inkMask);
            c = mix(c, strokeColor, float(mark >> coverageShift) / maxCoverage);
        }
        plate.write(float4(c + sparks.read(xy).xyz, 1.f), xy);
        return;
    }
    uint fids[4] = {f0, f1, f2, f3};
    V sum = 0;
    bool bg = true;
    uint doneMask = 0;
    for (uint i = 0; i < 4; i++) {
        if (doneMask & (1u << i))
            continue;
        uint fid = fids[i];
        float2 bw = fid ? unpackBary(hits[i].y) : float2(0);
        float count = 1;
        for (uint j = i + 1; j < 4; j++) {
            if (!(doneMask & (1u << j)) && fids[j] == fid) {
                if (fid)
                    bw += unpackBary(hits[j].y);
                count++;
                doneMask |= (1u << j);
            }
        }
        if (fid == 0) {
            uint2 p = xy * 2 + uint2(i % 2, i / 2);
            sum += background(p.x, p.y, size.y * 2, t) * count;
        } else {
            bg = false;
            Surface h = surface(fid, bw / count, verts, faces);
            sum += material(h.m, h.p, h.n, normalize(t.eye.xyz - h.p), h.col, h.uv, t, shadow) * count;
        }
    }
    V c = sum * .25f;
    uint mark = marks[xy.y * plate.get_width() + xy.x];
    if (mark) {
        V strokeColor = V((mark >> (2 * inkBits)) & inkMask, (mark >> inkBits) & inkMask, mark & inkMask);
        c = mix(c, strokeColor, float(mark >> coverageShift) / maxCoverage);
    }
    plate.write(float4(c + sparks.read(xy).xyz, bg ? 1.f : 0.f), xy);
}

struct AllPanels {
    Panel p[3];
    float glowThreshold;
    float pad0, pad1, pad2;
};

inline void storeHighlights(threadgroup float3 (&tg)[16][16], V contrib, uint2 lid, uint2 tgid,
                            texture2d<float, access::write> light) {
    tg[lid.y][lid.x] = contrib;
    threadgroup_barrier(mem_flags::mem_threadgroup);
    uint tid1d = lid.y * 16 + lid.x;
    if (tid1d < 16) {
        uint bx = (tid1d & 3) * 4;
        uint by = (tid1d >> 2) * 4;
        uint2 outXY = tgid * 4 + uint2(tid1d & 3, tid1d >> 2);
        if (outXY.x < light.get_width() && outXY.y < light.get_height()) {
            V sum = 0;
            for (uint j = 0; j < 4; j++)
                for (uint i = 0; i < 4; i++)
                    sum += tg[by + j][bx + i];
            light.write(float4(sum, 1), outXY);
        }
    }
}

kernel void effectsAllPanels(texture2d<float, access::read_write> plate [[texture(0)]],
                             texture2d<float, access::write> light [[texture(1)]],
                             constant AllPanels &all [[buffer(0)]],
                             uint2 xy [[thread_position_in_grid]],
                             uint2 lid [[thread_position_in_threadgroup]],
                             uint2 tgid [[threadgroup_position_in_grid]]) {
    threadgroup float3 tg[16][16];
    uint w = plate.get_width(), h = plate.get_height();
    V contrib = 0;
    if (xy.x < w && xy.y < h) {
        float2 size = float2(w, h);
        int k = panelIndex(float2(xy), size, all.p[0].reveal);
        constant Panel &t = all.p[k];
        float4 val = plate.read(xy);
        float2 uv = (float2(xy) - size * .5f) * float2(1, -1) / size.y;
        V c = effects(val.xyz, uv.x, uv.y, val.w > .5f, t);
        plate.write(float4(c, 1), xy);
        float thr = all.glowThreshold;
        contrib = c * (s(thr * .8f, thr * 1.24f, dot(c, V(.3, .53, .17))) * (1.f / 16.f));
    }
    storeHighlights(tg, contrib, lid, tgid, light);
}
