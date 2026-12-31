#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// The shaders behind Flood.swift, TapRipple.swift, LiquidFill.swift and Glow.swift. Positions and sizes are in points, colors are
// premultiplied. None of them keeps anything from one frame to the next: a frame is a function of its arguments.

/// Half a step of an 8-bit channel up or down, different for each pixel (points times 3), so that slow gradients do not band.
static half dither(float2 p) {
    return half(fract(52.9829189 * fract(dot(floor(p * 3), float2(0.06711056, 0.00583715)))) - 0.5) / 255;
}

static float reachFrom(float2 origin, float2 size) { return length(max(origin, size - origin)); }

/// 1 up to `from`, 0 past `to`. (`smoothstep` is not defined with its edges the other way around.)
static float fall(float from, float to, float x) { return 1 - smoothstep(from, to, x); }

// MARK: Flood

/// How far a point is outside the wave, in points; negative where the color has arrived.
/// At progress 0 nothing is inside, at 1 everything is, with the whole edge past the corners.
static float ahead(float2 v, float r, float reach, float progress) {
    float radius = mix(-24.0, reach + 90, progress);
    // A liquid edge is not a perfect circle. Whole multiples of the angle, so that it closes.
    float a = atan2(v.y, v.x);
    float lobes = 0.45 * sin(3 * a + 1.3 + progress * 2.4) + 0.33 * sin(7 * a - 0.7 - progress * 5.1) + 0.22 * sin(12 * a + 0.4 + progress * 7.3);
    return r - radius - lobes * 8 * smoothstep(0.0, 260.0, radius);
}

[[ stitchable ]] half4 flood(float2 p, SwiftUI::Layer layer, float2 size, float2 origin, float progress, half4 color, half4 depth,
                             float strength, float calm, float wave) {
    // The layer is a little larger than the view, for the lens.
    if (any(p < 0) || any(p > size)) return layer.sample(p);
    float2 v = p - origin;
    float r = length(v), reach = reachFrom(origin, size), d = ahead(v, r, reach, progress);
    // The edge gathers itself from nothing and has spent itself when it leaves the screen.
    float life = smoothstep(0.0, 0.1, progress) * (1 - 0.5 * smoothstep(0.6, 1.0, progress)) * strength;

    half4 paint = mix(color, depth, half(smoothstep(0.05, 1.05, r / reach)));
    // One trough behind the edge, only darker, so that white words keep their contrast. More of them would look like a target.
    float trough = (d + 62) / 34;
    paint.rgb *= half(1 - 0.16 * strength * fall(0.7, 1.0, progress) * exp(-trough * trough));
    // And one that runs out later, through the whole color. Its edge is as uneven as the first.
    if (wave > 0 && wave < 1) {
        float far = (ahead(v, r, reach, wave) + 40) / 60;
        paint.rgb *= half(1 - 0.15 * strength * sin(3.14159 * wave) * exp(-far * far));
    }

    // Full paint further in: nothing to look up.
    if (d < -72) return half4(paint.rgb + dither(p), 1);

    // Ahead of the edge the content is pushed outwards, as by a lens. Never by more than it is wide, or the picture would fold over.
    // Red goes a little further than blue.
    float2 out = v / max(r, 0.001);
    float x = max(d + 30, 0.0) / 46, push = 15 * x * exp(1 - x) * life * (1 - 0.7 * calm);
    half4 under;
    if (push > 0.3) {
        half4 mid = layer.sample(p - out * push);
        under = half4(layer.sample(p - out * push * 1.07).r, mid.g, layer.sample(p - out * push * 0.93).b, mid.a);
    } else {
        under = layer.sample(p);
    }
    // The color lights what it is about to reach.
    under.rgb = mix(under.rgb, color.rgb * under.a, half(0.55 * life * (1 - 0.5 * calm) * exp(-max(d, 0.0) / 48)));

    // Thin at the very edge, like shallow water, and dense within 70 points. What lies under it is lit too, so the two never mix to gray.
    float shallow = clamp(-d / 70, 0.0, 1.0);
    half cover = half((0.45 + 0.55 * shallow * (2 - shallow)) * fall(-1.0, 1.0, d));
    half3 rgb = mix(under.rgb, paint.rgb, cover);
    // The crest: a thin line of light with a soft inner side.
    float outer = d / 1.6, inner = d / 15;
    half shine = half(life * (1 - 0.6 * calm));
    if (d < 0) rgb = mix(rgb, mix(color.rgb, half3(1), 0.4h), shine * half(0.6 * exp(-inner * inner)));
    rgb = mix(rgb, mix(color.rgb, half3(1), 0.8h), shine * half(0.8 * exp(-outer * outer / (d > 0 ? 1 : 2.5))));
    return half4(rgb + dither(p), max(under.a, cover));
}

/// For what stands on the color: there where the color is dense.
[[ stitchable ]] half4 floodReveal(float2 p, half4 content, float2 size, float2 origin, float progress) {
    float2 v = p - origin;
    return content * half(fall(-76.0, -30.0, ahead(v, length(v), reachFrom(origin, size), progress)));
}

// MARK: Tap ripple

[[ stitchable ]] half4 tapRipple(float2 p, SwiftUI::Layer layer, float2 size, float2 origin, float progress, half4 tint, float strength) {
    float2 v = p - origin;
    float r = length(v), radius = (reachFrom(origin, size) + 16) * (1 - (1 - progress) * (1 - progress));
    float life = smoothstep(0.0, 0.08, progress) * pow(1 - progress, 1.1) * strength;
    float d = (r - radius) / 10, ring = exp(-d * d);
    // Steepest beside the crest, as in a round lens.
    half4 color = layer.sample(p + v / max(r, 0.001) * d * ring * 6 * life);
    // Behind the ring a wash of the same light that fades.
    float light = 0.55 * ring + 0.18 * fall(-1.2, 0.6, d);
    // On the surface, also one that is only a fifth white, but not on its shadow.
    half share = half(light * life * smoothstep(0.11, 0.17, float(color.a))) * tint.a;
    return mix(color, half4(tint.rgb, 1), share);
}

// MARK: Liquid

/// - front: Where the surface stands, in points from the left. `slant`: how far its top runs ahead of its bottom.
[[ stitchable ]] half4 liquid(float2 p, half4 content, float2 size, float front, float slant, float ripple, float time, half4 color, half4 deep) {
    float y = p.y / size.y;
    // No waves at the very start and end, where a level of nothing or all has to look like it.
    float room = smoothstep(0.0, 14.0, front) * smoothstep(0.0, 6.0, size.x - front);
    float surface = front + room * (slant * (0.5 - y) + ripple * (0.65 * sin(y * 4.2 + time * 2.3) + 0.35 * sin(y * 8.1 - time * 3.1)));
    float d = p.x - surface;
    half cover = half(fall(-0.35, 0.35, d));
    if (cover == 0) return half4(0);

    half3 rgb = mix(color.rgb, deep.rgb, half(smoothstep(0.45, 1.0, y) * 0.55));
    // Gloss under the upper edge, like the one on the rail's blocks.
    rgb = mix(rgb, half3(1), half(0.5 * fall(0.04, 0.52, y)));
    // Light that wanders through it, slowly.
    float drift = sin(p.x / 31 + y * 1.9 - time * 0.8) * sin(p.x / 47 - y * 1.3 + time * 0.55);
    rgb = mix(rgb, half3(1), half(0.16 * max(drift, 0.0)));
    // The surface itself.
    rgb = mix(rgb, half3(1), half(0.85 * smoothstep(-3.6, -1.2, d)));
    return half4(rgb + dither(p), 1) * cover * content.a;
}

// MARK: Sheen

/// - place: Of the band of light, 0 before the left edge to 1 past the right one.
[[ stitchable ]] half4 sheen(float2 p, half4 content, float2 size, float place, half4 tint, float strength) {
    float lean = 0.45 * size.y, span = size.x + lean, width = clamp(span * 0.16, 14.0, 60.0);
    float d = (p.x + lean * (p.y / size.y) - mix(-2.2 * width, span + 2.2 * width, place)) / width;
    float band = exp(-d * d) + 0.35 * exp(-(d + 1.7) * (d + 1.7) * 6);  // and a thin one after it
    // Less on what is dark, so that dark words stay dark.
    half bright = 0.3h + 0.7h * dot(content.rgb, half3(0.3h, 0.59h, 0.11h)) / max(content.a, 0.001h);
    content.rgb = mix(content.rgb, tint.rgb * content.a, half(band * strength) * bright * tint.a);
    content.rgb += dither(p) * content.a;
    return content;
}
