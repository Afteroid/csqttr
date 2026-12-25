// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2  u_size;
uniform float u_opacity;
uniform float u_max_radius;
uniform vec4  u_tint;
uniform vec4  u_rect; // x, y, width, height in physical pixels

uniform sampler2D u_texture_input;

out vec4 frag_color;

vec2 toTexUv(vec2 fragCoord) {
    vec2 uv = clamp(fragCoord / max(u_size, vec2(1.0)), vec2(0.001), vec2(0.999));
#ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
#endif
    return uv;
}

void main() {
    vec2 fc = FlutterFragCoord().xy;
    float localY = (abs(u_size.y - u_rect.w) <= 8.0) ? fc.y : (fc.y - u_rect.y);
    float bandH = max(u_rect.w, 1.0);

    // progress: 1.0 at top edge -> 0.0 at bottom edge
    float t = clamp(1.0 - (localY / bandH), 0.0, 1.0);
    float blurCurve = smoothstep(0.0, 0.85, t);
    float radiusPx = u_max_radius * blurCurve;

    vec4 baseSample = texture(u_texture_input, toTexUv(fc));
    if (u_opacity <= 0.001 || t <= 0.001) {
        frag_color = baseSample;
        return;
    }

    vec3 blurred = baseSample.rgb;
    if (radiusPx > 0.35) {
        // 10-tap golden-angle Vogel disk blur (smooth, zero ring ghosts)
        const float GOLDEN_ANGLE = 2.39996323;
        vec3 sum = baseSample.rgb;
        float wSum = 1.0;

        for (int i = 1; i <= 9; i++) {
            float rNorm = sqrt((float(i) + 0.5) / 10.0);
            float theta = float(i) * GOLDEN_ANGLE;
            vec2 ofs = vec2(cos(theta), sin(theta)) * (rNorm * radiusPx);
            float w = 1.0 - 0.45 * rNorm;
            sum += texture(u_texture_input, toTexUv(fc + ofs)).rgb * w;
            wSum += w;
        }
        blurred = sum / wSum;
    }

    float tintAlpha = clamp(u_tint.a * smoothstep(0.0, 0.92, t), 0.0, 1.0);
    vec3 composed = mix(blurred, u_tint.rgb, tintAlpha);
    frag_color = vec4(mix(baseSample.rgb, composed, clamp(u_opacity, 0.0, 1.0)), 1.0);
}
