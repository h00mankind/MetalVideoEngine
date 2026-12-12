kernel void blur(texture2d<float, access::sample> src [[texture(0)]],
                 texture2d<float, access::write> dst [[texture(1)]], constant int2 &axis [[buffer(0)]],
                 uint2 xy [[thread_position_in_grid]]) {
    constexpr sampler lin(coord::pixel, address::clamp_to_edge, filter::linear);
    int r = max(axis.x, axis.y);
    float2 step = float2(axis / r);
    float2 base = float2(xy) + .5f;
    V total = src.sample(lin, base).xyz;
    int pairs = r >> 1;
    for (int k = 1; k <= pairs; k++) {
        float off = float(2 * k) - .5f;
        total += 2.f * (src.sample(lin, base + step * off).xyz + src.sample(lin, base - step * off).xyz);
    }
    if (r & 1)
        total += src.sample(lin, base + step * float(r)).xyz + src.sample(lin, base - step * float(r)).xyz;
    dst.write(float4(total / float(2 * r + 1), 1), xy);
}

struct DiffuseHighlightsParams {
    float strength;
    float threshold;
};

kernel void diffuseAndHighlights(texture2d<float, access::read_write> plate [[texture(0)]],
                                 texture2d<float, access::sample> glow [[texture(1)]],
                                 texture2d<float, access::write> nextLight [[texture(2)]],
                                 constant DiffuseHighlightsParams &p [[buffer(0)]],
                                 uint2 xy [[thread_position_in_grid]],
                                 uint2 lid [[thread_position_in_threadgroup]],
                                 uint2 tgid [[threadgroup_position_in_grid]]) {
    constexpr sampler linear(coord::pixel, address::clamp_to_edge, filter::linear);
    threadgroup float3 tg[16][16];
    uint w = plate.get_width(), h = plate.get_height();
    V contrib = 0;
    if (xy.x < w && xy.y < h) {
        V c = plate.read(xy).xyz + glow.sample(linear, (float2(xy) + .5f) * .25f).xyz * p.strength;
        plate.write(float4(c, 1), xy);
        contrib = c * (s(p.threshold * .8f, p.threshold * 1.24f, dot(c, V(.3, .53, .17))) * (1.f / 16.f));
    }
    storeHighlights(tg, contrib, lid, tgid, nextLight);
}

struct PrintParams {
    Panel t;
    float glowStrength;
    float pad0, pad1, pad2;
};

kernel void diffuseAndPrint(texture2d<float, access::read> plate [[texture(0)]],
                            texture2d<float, access::sample> glow [[texture(1)]],
                            texture2d<float, access::write> out [[texture(2)]],
                            constant PrintParams &p [[buffer(0)]],
                            uint2 xy [[thread_position_in_grid]]) {
    constexpr sampler linear(coord::pixel, address::clamp_to_edge, filter::linear);
    V c = plate.read(xy).xyz + glow.sample(linear, (float2(xy) + .5f) * .25f).xyz * p.glowStrength;
    float2 size = float2(plate.get_width(), plate.get_height());
    float2 uv = (float2(xy) - size * .5f) * float2(1, -1) / size.y;
    float2 dist = abs(uv.x - gutters(uv.y, p.t.reveal));
    c = mix(ink, c, s(.006f, .017f, min(dist.x, dist.y)));
    float2 d = float2(xy) / size - .5f;
    c *= 1 - .235f * dot(d, d);
    float grain = bipolar(xy.y * plate.get_width() + xy.x + uint(p.t.f) * HZ) * 2.65f;
    c = select(c, 220 + 35 * (1 - exp(-max(c - 220, 0.f) / 35)), c > 220);
    out.write(float4((c + grain) / 255, 1), xy);
}
