#ifndef QUANTIZE_LIGHT_INCLUDED
#define QUANTIZE_LIGHT_INCLUDED

// QuantizeLighting_Simple.hlsl
// Single-pass mapping: direct * shadow * (1-cloud) + ambient -> quantize into N bands -> remap Min/Max
//
// Shader Graph signature:
//
// void QuantizeLightingSimple_float(
//     float3 NormalWS,
//     float3 LightDirWS,
//     float  LightSteps,           // number of bands (N), e.g. 3
//     float3 PositionWS,
//     float  MinLight,             // remap bottom (0..1)
//     float  MaxLight,             // remap top (0..1)
//     float  AmbientStrength,      // ambient floor (0..1)
//     float  CloudDensity,         // 0..1 mask (smoothed noise)
//     float  CloudShadowStrength,  // 0..1 how strongly clouds occlude sun
//     out float Lighting           // returned remapped light scalar
// )

void QuantizeLighting_float(
    float3 NormalWS,
    float3 LightDirWS,
    float LightSteps,
    float3 PositionWS,
    float MinLight,
    float MaxLight,
    float AmbientStrength,
    float CloudDensity,
    float CloudShadowStrength,
    out float Lighting
)
{
    float shadow = 1.0;
#if !defined(SHADERGRAPH_PREVIEW)
    shadow = MainLightRealtimeShadow(TransformWorldToShadowCoord(PositionWS));
#endif
    
    float cloudOcclusion = saturate(CloudDensity * CloudShadowStrength);
    
    float NdotL = saturate(dot(NormalWS, LightDirWS));
    float directAfter = NdotL * shadow * (1.0 - cloudOcclusion);

    // --- combine ambient BEFORE quantization ---
    float rawLight = saturate(directAfter + AmbientStrength);

    // --- optional: guarantee darkest band under full cloud ---
    // uncomment if you want 100% cloud coverage to force rawLight -> 0
    //rawLight = lerp(rawLight, 0.0, cloudOcclusion);

    // --- quantize into N bands where bands are k/(N-1) for k=0..N-1 ---
    float N = max(1.0, LightSteps);
    // compute integer index in [0 .. N-1]
    float idx = floor(rawLight * N + 0.5);
    idx = min(idx, N - 1.0); // clamp case when rawLight==1
    float denom = max(1.0, N - 1.0);
    float band = idx / denom;
    band = saturate(band);

    // remap band to Min/Max
    Lighting = lerp(MinLight, MaxLight, band);
}

#endif
