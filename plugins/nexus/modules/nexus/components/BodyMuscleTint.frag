#version 440
// Shaded anatomical muscle tint + live organic idle breathing shader for BodyMannequin3DCanvas
// and ExerciseDemoStage. Preserves silver clay crevices & directional highlights while softly
// tinting active primary/secondary muscles from the lossless Voronoi/curvature mask, and adds
// subtle ankle-pinned thoracic breathing & relaxed sway when idleAnim.z > 0.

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
    vec4 params;   // x = 1/tileW, y = 1/tileH, z = strength (0.78), w = crease (0.08)
    vec4 maskTile; // x = col, y = row, z = cols, w = rows
    vec4 idleAnim; // x = breathSin (-1..1), y = swaySin (-1..1), z = idleStrength (0..1), w = tintEnabled (0 or 1)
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

vec2 applyIdleUv(vec2 uv) {
    float strength = clamp(idleAnim.z, 0.0, 1.0);
    if (strength <= 0.0001)
        return uv;
    float breath = idleAnim.x;
    float sway = idleAnim.y;
    // Feet stay 100% locked flat on ground (uv.y >= 0.86 => weight = 0)
    float anklePin = smoothstep(0.88, 0.48, uv.y);
    // Thoracic ribcage breathing band (uv.y in ~0.16..0.48, peaks around 0.29)
    float chestBand = exp(-pow((uv.y - 0.29) / 0.145, 2.0));
    // Gentle lateral chest expansion on inhale (sample slightly inward from center X=0.5)
    float dxBreath = -(uv.x - 0.5) * (0.022 * breath * chestBand * strength);
    // Gentle upward chest & shoulder lift on inhale (sample slightly lower uv.y)
    float upperLift = smoothstep(0.56, 0.16, uv.y);
    float dyBreath = (0.0072 * breath * upperLift * strength);
    // Subtle relaxed lateral weight-shift sway (0 at feet, gentle curve up to shoulders/head)
    float dxSway = -(0.0085 * sway * anklePin * strength);
    vec2 outUv = uv + vec2(dxBreath + dxSway, dyBreath);
    return clamp(outUv, vec2(0.001), vec2(0.999));
}

void main() {
    vec2 uv = applyIdleUv(qt_TexCoord0);
    vec4 bTex = texture(beauty, uv);
    float a = bTex.a;
    if (a <= 0.0001) {
        fragColor = vec4(0.0);
        return;
    }

    vec3 base = clamp(bTex.rgb / a, 0.0, 1.0);
    vec3 rgb = base;

    // Default tintEnabled = 1 when idleAnim.w is 0 or positive unless explicitly disabled (< -0.5)
    if (idleAnim.w >= -0.5) {
        vec2 stepUv = params.xy;

        float idx0 = sampleIdx(uv);
        float idx1 = sampleIdx(uv + vec2(stepUv.x, 0.0));
        float idx2 = sampleIdx(uv - vec2(stepUv.x, 0.0));
        float idx3 = sampleIdx(uv + vec2(0.0, stepUv.y));
        float idx4 = sampleIdx(uv - vec2(0.0, stepUv.y));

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

        if (m > 0.001) {
            vec3 tint = (colPrimary.rgb * mPri + colSecondary.rgb * mSec) / max(0.001, mPri + mSec);
            float lum = dot(base, vec3(0.3, 0.59, 0.11));
            vec3 shaded = tint * (0.30 + 0.95 * lum);
            rgb = mix(base, shaded, params.z * m);
        }
    }

    rgb = clamp(rgb, 0.0, 1.0);
    fragColor = vec4(rgb * a, a) * qt_Opacity;
}
