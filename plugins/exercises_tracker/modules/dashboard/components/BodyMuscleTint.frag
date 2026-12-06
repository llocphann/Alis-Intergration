#version 440
// Shaded anatomical muscle tint shader for BodyMannequin3DCanvas.
// Preserves silver clay crevices & directional highlights while softly tinting
// active primary/secondary muscles from the lossless Voronoi/curvature mask.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 pri0;
    vec4 pri1;
    vec4 sec0;
    vec4 sec1;
    vec4 colPrimary;
    vec4 colSecondary;
    vec4 params; // x = 1/tileW, y = 1/tileH, z = strength (0.78), w = crease (0.08)
    vec4 maskTile; // x = col, y = row, z = cols (10), w = rows (6)
};

layout(binding = 1) uniform sampler2D beauty;
layout(binding = 2) uniform sampler2D mask;

float sampleIdx(vec2 uv) {
    vec2 halfTex = params.xy * 0.5;
    vec2 tileUv = clamp(uv, halfTex, vec2(1.0) - halfTex);
    vec2 sheetUv = (maskTile.xy + tileUv) / max(maskTile.zw, vec2(1.0));
    float r = texture(mask, sheetUv).r;
    return floor(r * 255.0 / 12.0 + 0.5);
}

bool inSlotVec(vec4 v, float idx) {
    return (v.x > 0.5 && abs(v.x - idx) < 0.25)
        || (v.y > 0.5 && abs(v.y - idx) < 0.25)
        || (v.z > 0.5 && abs(v.z - idx) < 0.25)
        || (v.w > 0.5 && abs(v.w - idx) < 0.25);
}

bool isPrimary(float idx) {
    return idx > 0.5 && (inSlotVec(pri0, idx) || inSlotVec(pri1, idx));
}

bool isSecondary(float idx) {
    return idx > 0.5 && !isPrimary(idx) && (inSlotVec(sec0, idx) || inSlotVec(sec1, idx));
}

void main() {
    vec4 bTex = texture(beauty, qt_TexCoord0);
    float a = bTex.a;
    if (a <= 0.0001) {
        fragColor = vec4(0.0);
        return;
    }

    vec3 base = clamp(bTex.rgb / a, 0.0, 1.0);
    vec2 stepUv = params.xy;

    float idx0 = sampleIdx(qt_TexCoord0);
    float idx1 = sampleIdx(qt_TexCoord0 + vec2(stepUv.x, 0.0));
    float idx2 = sampleIdx(qt_TexCoord0 - vec2(stepUv.x, 0.0));
    float idx3 = sampleIdx(qt_TexCoord0 + vec2(0.0, stepUv.y));
    float idx4 = sampleIdx(qt_TexCoord0 - vec2(0.0, stepUv.y));

    float pHits = (isPrimary(idx0) ? 1.0 : 0.0)
                + (isPrimary(idx1) ? 1.0 : 0.0)
                + (isPrimary(idx2) ? 1.0 : 0.0)
                + (isPrimary(idx3) ? 1.0 : 0.0)
                + (isPrimary(idx4) ? 1.0 : 0.0);
    float sHits = (isSecondary(idx0) ? 1.0 : 0.0)
                + (isSecondary(idx1) ? 1.0 : 0.0)
                + (isSecondary(idx2) ? 1.0 : 0.0)
                + (isSecondary(idx3) ? 1.0 : 0.0)
                + (isSecondary(idx4) ? 1.0 : 0.0);

    float mPri = pHits * 0.2;
    float mSec = sHits * 0.2;
    float m = clamp(mPri + mSec, 0.0, 1.0);

    vec3 rgb = base;
    if (m > 0.001) {
        vec3 tint = (colPrimary.rgb * mPri + colSecondary.rgb * mSec) / max(0.001, mPri + mSec);
        float lum = dot(base, vec3(0.3, 0.59, 0.11));
        vec3 shaded = tint * (0.30 + 0.95 * lum);
        rgb = mix(base, shaded, params.z * m);
        float rim = 4.0 * m * (1.0 - m);
        rgb += (0.10 * rim) * tint;
        bool hasDiff = (idx0 > 0.5) && (
            (idx1 > 0.5 && abs(idx1 - idx0) > 0.5)
            || (idx2 > 0.5 && abs(idx2 - idx0) > 0.5)
            || (idx3 > 0.5 && abs(idx3 - idx0) > 0.5)
            || (idx4 > 0.5 && abs(idx4 - idx0) > 0.5)
        );
        if (hasDiff)
            rgb *= (1.0 - params.w);
    }

    rgb = clamp(rgb, 0.0, 1.0);
    fragColor = vec4(rgb * a, a) * qt_Opacity;
}
