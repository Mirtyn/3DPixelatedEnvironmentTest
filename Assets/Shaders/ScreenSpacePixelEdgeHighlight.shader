Shader "Custom/ScreenSpacePixelEdgeHighlight"
{
    Properties
    {
        _OutlineColor ("Outline Color (Depth)", Color) = (0,0,0,1)
        _EdgeColor ("Edge Color (Normals)", Color) = (1,1,1,1)

        _OutlineStrength ("Outline Strength", Range(0,1)) = 1
        _EdgeStrength ("Edge Strength", Range(0,1)) = 1

        _DepthThreshold ("Depth Threshold", Float) = 0.01
        _NormalThreshold ("Normal Threshold", Float) = 0.2

        // _Thickness ("Thickness (pixels)", Range(0.5, 4)) = 1
    }

    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalRenderPipeline"}

        Pass
        {
            Name "ScreenSpaceOutline"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend Off

            HLSLPROGRAM

            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            TEXTURE2D(_CameraDepthTexture);
            SAMPLER(sampler_CameraDepthTexture);

            TEXTURE2D(_CameraNormalsTexture);
            SAMPLER(sampler_CameraNormalsTexture);

            float4 _OutlineColor;
            float4 _EdgeColor;

            float _OutlineStrength;
            float _EdgeStrength;

            float _DepthThreshold;
            float _NormalThreshold;
            // float _Thickness;

            // --------------------------------------------------
            // Depth
            // --------------------------------------------------

            float GetDepth(float2 uv)
            {
                float raw = SAMPLE_TEXTURE2D(_CameraDepthTexture, sampler_CameraDepthTexture, uv).r;
                if (raw >= 0.9999) return 1e6; // big value, treated as "far"
                return LinearEyeDepth(raw, _ZBufferParams);
            }

            float DepthEdge(float2 uv)
            {
                float center = GetDepth(uv);

                float2 texel = 1.0 / _ScreenParams.xy;

                float right = GetDepth(uv + float2(texel.x, 0));
                float left  = GetDepth(uv - float2(texel.x, 0));
                float up    = GetDepth(uv + float2(0, texel.y));
                float down  = GetDepth(uv - float2(0, texel.y));

                // Compare relative depth difference
                float r = abs(right - center) / max(center, 0.0001);
                float l = abs(left  - center) / max(center, 0.0001);
                float u = abs(up    - center) / max(center, 0.0001);
                float d = abs(down  - center) / max(center, 0.0001);

                float edge =
                    step(_DepthThreshold, r) +
                    step(_DepthThreshold, l) +
                    step(_DepthThreshold, u) +
                    step(_DepthThreshold, d);

                // Important: only mark if THIS pixel is closer than at least one neighbor
                float silhouette =
                    (center < right ? step(_DepthThreshold, r) : 0) +
                    (center < left  ? step(_DepthThreshold, l) : 0) +
                    (center < up    ? step(_DepthThreshold, u) : 0) +
                    (center < down  ? step(_DepthThreshold, d) : 0);

                if (center > 1e5) return 0; // sky / no geometry -> no outline
                return step(0.5, silhouette);
            }

            // --------------------------------------------------
            // Normals
            // --------------------------------------------------

            float3 GetNormal(float2 uv)
            {
                float3 n = SAMPLE_TEXTURE2D(_CameraNormalsTexture, sampler_CameraNormalsTexture, uv).xyz;
                return normalize(n * 2.0 - 1.0);
            }

            float NormalEdge(float2 uv)
            {
                float2 texel = 1.0 / _ScreenParams.xy;
                float3 c = GetNormal(uv);
                float cd = GetDepth(uv);

                // neighbor offsets: right, left, down, up
                float2 offs[4] = {
                    float2(texel.x, 0),
                    float2(-texel.x, 0),
                    float2(0, texel.y),
                    float2(0, -texel.y)
                };

                // small epsilon to break depth ties consistently
                const float depthEps = 1e-5;

                float bestScore = 0.0;

                // Evaluate each neighbour. Score = normal-difference, but only if center is closer (ownership).
                [unroll]
                for (int i = 0; i < 4; ++i)
                {
                    float2 nUV = uv + offs[i];
                    float3 nN = GetNormal(nUV);
                    float nD  = GetDepth(nUV);

                    // normal difference (0..2)
                    float diff = 1.0 - dot(c, nN);

                    // ownership: only consider this neighbour if center is in front (or equal within eps)
                    // the "+ depthEps" makes ties deterministic (use <= semantics)
                    if (cd <= nD + depthEps)
                    {
                        // accumulate candidate score
                        if (diff > bestScore) bestScore = diff;
                    }
                }

                // If the best score across owned neighbours exceeds the normal threshold -> mark edge
                return step(_NormalThreshold, bestScore);
            }

            // --------------------------------------------------
            // Fragment
            // --------------------------------------------------

            half4 Frag(Varyings input) : SV_Target
            {
                float2 uv = input.texcoord;
                float2 texelSize = 1.0 / _ScreenParams.xy;

                float3 original = SAMPLE_TEXTURE2D(_BlitTexture, sampler_LinearClamp, uv).rgb;

                float outline = DepthEdge(uv);
                float edge = NormalEdge(uv);

                float outlineNeighbor =
                    DepthEdge(uv + float2(texelSize.x, 0)) +
                    DepthEdge(uv - float2(texelSize.x, 0)) +
                    DepthEdge(uv + float2(0, texelSize.y)) +
                    DepthEdge(uv - float2(0, texelSize.y)) +

                    // diagonals
                    DepthEdge(uv + float2(texelSize.x, texelSize.y)) +
                    DepthEdge(uv + float2(-texelSize.x, texelSize.y)) +
                    DepthEdge(uv + float2(texelSize.x, -texelSize.y)) +
                    DepthEdge(uv + float2(-texelSize.x, -texelSize.y));

                outlineNeighbor = step(0.5, outlineNeighbor);

                // suppress internal edges near silhouette (same as before)
                edge *= (1 - max(outline, outlineNeighbor));

                float3 finalColor = original;

                finalColor = lerp(finalColor, _EdgeColor.rgb, edge * _EdgeStrength);
                finalColor = lerp(finalColor, _OutlineColor.rgb, outline * _OutlineStrength);

                return float4(finalColor, 1);
            }

            ENDHLSL
        }
    }
}
