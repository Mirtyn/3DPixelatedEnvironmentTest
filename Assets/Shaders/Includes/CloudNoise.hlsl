#ifndef CLOUDS_NOISE_INCLUDED
#define CLOUDS_NOISE_INCLUDED

// CloudsNoise.hlsl
// Cheap 3D value-noise + FBM with translation (wind) + small time warp (slow morph).
// Exposed function for Shader Graph custom function usage:
//
// void CloudNoise_float(
//     float3 PositionWS,   // world-space position
//     float3 WindDir,      // normalized wind direction (world space)
//     float  WindSpeed,    // wind speed (world units/sec) -- tune relative to Scale
//     float  Time,         // time (seconds), feed _Time.y or a property
//     float  Scale,        // frequency scale (world-space units -> noise frequency)
//     float  OctavesF,     // octaves (float; cast to int, up to 8)
//     float  Lacunarity,   // frequency multiplier
//     float  Gain,         // amplitude multiplier
//     float  Bias,         // bias added to final fbm
//     float  MorphAmp,     // small amplitude for morphing (0..0.1 typical)
//     float  MorphFreq,    // morph frequency (low ~0.1)
//     out float Noise      // returned 0..1
// );

static float hash13(float3 p)
{
    return frac(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453123);
}

static float valueNoise3(float3 p)
{
    float3 i = floor(p);
    float3 f = frac(p);
    float3 u = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + float3(0, 0, 0));
    float n100 = hash13(i + float3(1, 0, 0));
    float n010 = hash13(i + float3(0, 1, 0));
    float n110 = hash13(i + float3(1, 1, 0));
    float n001 = hash13(i + float3(0, 0, 1));
    float n101 = hash13(i + float3(1, 0, 1));
    float n011 = hash13(i + float3(0, 1, 1));
    float n111 = hash13(i + float3(1, 1, 1));

    float nx00 = lerp(n000, n100, u.x);
    float nx10 = lerp(n010, n110, u.x);
    float nx01 = lerp(n001, n101, u.x);
    float nx11 = lerp(n011, n111, u.x);

    float nxy0 = lerp(nx00, nx10, u.y);
    float nxy1 = lerp(nx01, nx11, u.y);

    return lerp(nxy0, nxy1, u.z);
}

static float fbm3(float3 p, int octaves, float lacunarity, float gain)
{
    float value = 0.0;
    float amplitude = 0.5; // start small so normalized sum stays <= 1
    float totalAmp = 0.0;
    float freq = 1.0;

    [unroll]
    for (int i = 0; i < 8; ++i)
    {
        if (i >= octaves)
            break;
        value += amplitude * valueNoise3(p * freq);
        totalAmp += amplitude;
        freq *= lacunarity;
        amplitude *= gain;
    }

    return value / max(0.0001, totalAmp);
}

void CloudNoise_float(
    float3 PositionWS,
    float3 WindDir,
    float WindSpeed,
    float Time,
    float Scale,
    float OctavesF,
    float Lacunarity,
    float Gain,
    float Bias,
    float MorphAmp,
    float MorphFreq,
    out float Noise
)
{
    // clamp / cast octaves
    int octaves = (int) clamp(floor(OctavesF + 0.5), 1.0, 8.0);

    // movement: translate sample position by wind*Time (so clouds *translate*, not morph)
    float3 windOffset = WindDir * (WindSpeed * Time);

    // small slow morph: low-frequency animated warp added to position (keeps shape mostly stable)
    float3 morphOffset = float3(
        sin(Time * MorphFreq * 1.00),
        cos(Time * MorphFreq * 0.67),
        sin(Time * MorphFreq * 1.37)
    ) * MorphAmp;

    float3 p = (PositionWS + windOffset) * Scale + morphOffset;

    float v = fbm3(p, octaves, Lacunarity, Gain);

    // optional: bias to control coverage
    v = clamp(v + Bias, 0.0, 1.0);

    Noise = v;
}

#endif
