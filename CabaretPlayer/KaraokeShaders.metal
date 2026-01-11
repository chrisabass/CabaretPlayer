#include <metal_stdlib>
using namespace metal;

// Smooth noise function
float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

float noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float a = hash(i);
    float b = hash(i + float2(1.0, 0.0));
    float c = hash(i + float2(0.0, 1.0));
    float d = hash(i + float2(1.0, 1.0));

    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Fractal Brownian Motion for smoother noise
float fbm(float2 p, int octaves) {
    float value = 0.0;
    float amplitude = 0.5;
    float frequency = 1.0;

    for (int i = 0; i < octaves; i++) {
        value += amplitude * noise(p * frequency);
        amplitude *= 0.5;
        frequency *= 2.0;
    }

    return value;
}

// Aurora/wave background shader
[[ stitchable ]] half4 auroraBackground(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    float intensity
) {
    // Normalize coordinates
    float2 uv = position / size;

    // Create flowing aurora waves
    float wave1 = sin(uv.x * 3.0 + time * 0.5) * 0.1;
    float wave2 = sin(uv.x * 5.0 - time * 0.3) * 0.08;
    float wave3 = cos(uv.x * 2.0 + time * 0.4) * 0.12;

    // Vertical position with waves
    float y = uv.y + wave1 + wave2 + wave3;

    // Add noise for organic feel
    float n = fbm(float2(uv.x * 2.0 + time * 0.1, uv.y * 1.5), 4);
    y += n * 0.15;

    // Color bands (purple, blue, teal gradient)
    float3 color1 = float3(0.4, 0.1, 0.6);  // Purple
    float3 color2 = float3(0.1, 0.2, 0.5);  // Deep blue
    float3 color3 = float3(0.05, 0.3, 0.4); // Teal
    float3 color4 = float3(0.02, 0.02, 0.08); // Near black

    // Blend colors based on position
    float3 col;
    if (y < 0.3) {
        col = mix(color4, color3, smoothstep(0.0, 0.3, y));
    } else if (y < 0.5) {
        col = mix(color3, color2, smoothstep(0.3, 0.5, y));
    } else if (y < 0.7) {
        col = mix(color2, color1, smoothstep(0.5, 0.7, y));
    } else {
        col = mix(color1, color4, smoothstep(0.7, 1.0, y));
    }

    // Add subtle glow pulses
    float glow = sin(time * 0.8 + uv.x * 4.0) * 0.5 + 0.5;
    glow *= sin(time * 0.5 + uv.y * 3.0) * 0.5 + 0.5;
    col += float3(0.1, 0.05, 0.15) * glow * 0.3 * intensity;

    // Vignette effect for depth
    float2 center = uv - 0.5;
    float vignette = 1.0 - dot(center, center) * 0.5;
    col *= vignette;

    return half4(half3(col * intensity), 1.0);
}

// Subtle particle/star field shader
[[ stitchable ]] half4 starField(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    float density
) {
    float2 uv = position / size;

    // Start with the current color (aurora background)
    half4 col = currentColor;

    // Create multiple star layers with parallax
    for (int layer = 0; layer < 3; layer++) {
        float layerSpeed = 0.02 * float(layer + 1);
        float layerScale = 50.0 + float(layer) * 30.0;

        float2 starUV = uv * layerScale;
        starUV.y += time * layerSpeed;

        float2 starID = floor(starUV);
        float2 starPos = fract(starUV) - 0.5;

        // Random offset within cell
        float2 offset = float2(
            hash(starID) - 0.5,
            hash(starID + float2(1.0, 0.0)) - 0.5
        ) * 0.8;

        float dist = length(starPos - offset);

        // Star visibility based on hash
        float starVisible = step(1.0 - density * 0.1, hash(starID + float2(layer)));

        // Twinkle effect
        float twinkle = sin(time * 2.0 + hash(starID) * 6.28) * 0.5 + 0.5;

        // Star intensity
        float star = (1.0 - smoothstep(0.0, 0.03, dist)) * starVisible * (0.5 + twinkle * 0.5);

        // Add star with slight color variation
        float3 starColor = float3(0.8 + hash(starID) * 0.2);
        col.rgb += half3(starColor * star * 0.3);
    }

    return col;
}

// Floating orbs/bokeh effect
[[ stitchable ]] half4 floatingOrbs(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    float count
) {
    float2 uv = position / size;
    half4 col = currentColor;

    // Create floating orbs
    for (int i = 0; i < 8; i++) {
        if (float(i) >= count) break;

        float fi = float(i);

        // Unique movement per orb
        float2 orbPos = float2(
            0.5 + sin(time * 0.3 + fi * 1.5) * 0.4,
            0.5 + cos(time * 0.2 + fi * 2.0) * 0.4
        );

        // Add secondary motion
        orbPos.x += sin(time * 0.5 + fi) * 0.1;
        orbPos.y += cos(time * 0.4 + fi * 0.7) * 0.15;

        float dist = length(uv - orbPos);

        // Soft glow
        float orb = exp(-dist * 8.0) * 0.5;

        // Color based on orb index
        float3 orbColor;
        if (i % 3 == 0) {
            orbColor = float3(0.6, 0.2, 0.8); // Purple
        } else if (i % 3 == 1) {
            orbColor = float3(0.2, 0.4, 0.8); // Blue
        } else {
            orbColor = float3(0.2, 0.6, 0.7); // Teal
        }

        col.rgb += half3(orbColor * orb * 0.4);
    }

    return col;
}
