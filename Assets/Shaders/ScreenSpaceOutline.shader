Shader "Custom/ScreenSpaceOutline"
{
    Properties
    {
        _ShadowColor ("Shadow Color", Color) = (0,0,0,1)
        _HighlightColor ("Highlight Color", Color) = (1,1,1,1)
        _ShadowStrength ("Shadow Strength", Range(0,1)) = 0.4
        _HighlightStrength ("Highlight Strength", Range(0,1)) = 0.1
        _DepthThreshold ("Depth Threshold", Float) = 0.2
        _NormalThreshold ("Normal Threshold", Float) = 0.2
        _ColorThreshold ("Color Threshold", Float) = 0.25
        _Thickness ("Edge Thickness", Range(0.5, 4)) = 1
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

            float4 _ShadowColor;
            float4 _HighlightColor;
            float _ShadowStrength;
            float _HighlightStrength;
            float _DepthThreshold;
            float _NormalThreshold;
            float _ColorThreshold;
            float _Thickness;

            float GetDepth(float2 uv)
            {
                float raw = SAMPLE_TEXTURE2D(_CameraDepthTexture, sampler_CameraDepthTexture, uv).r;
                return LinearEyeDepth(raw, _ZBufferParams);
            }

            float3 GetNormal(float2 uv)
            {
                float3 n = SAMPLE_TEXTURE2D(_CameraNormalsTexture, sampler_CameraNormalsTexture, uv).xyz;
                return normalize(n * 2.0 - 1.0);
            }

            float DepthEdge(float2 uv, float2 texelSize)
            {
                float center = GetDepth(uv);

                float d1 = GetDepth(uv + float2(0, texelSize.y));
                float d2 = GetDepth(uv - float2(0, texelSize.y));
                float d3 = GetDepth(uv + float2(texelSize.x, 0));
                float d4 = GetDepth(uv - float2(texelSize.x, 0));

                float diff = 0;
                diff += saturate(d1 - center);
                diff += saturate(d2 - center);
                diff += saturate(d3 - center);
                diff += saturate(d4 - center);

                float scaledThreshold = _DepthThreshold * center;
                return smoothstep(scaledThreshold, scaledThreshold + 0.01, diff);
            }

            float NormalEdge(float2 uv, float2 texelSize)
            {
                float3 center = GetNormal(uv);

                float3 n1 = GetNormal(uv + float2(0, texelSize.y));
                float3 n2 = GetNormal(uv - float2(0, texelSize.y));
                float3 n3 = GetNormal(uv + float2(texelSize.x, 0));
                float3 n4 = GetNormal(uv - float2(texelSize.x, 0));

                float diff = 0;
                diff += (1 - dot(center, n1));
                diff += (1 - dot(center, n2));
                diff += (1 - dot(center, n3));
                diff += (1 - dot(center, n4));

                return smoothstep(_NormalThreshold, _NormalThreshold + 0.2, diff);
            }

            // float ColorEdge(float2 uv, float2 texelSize)
            // {
            //     float3 center = SAMPLE_TEXTURE2D(_BlitTexture, sampler_LinearClamp, uv).rgb;

            //     float3 c1 = SAMPLE_TEXTURE2D(_BlitTexture, sampler_LinearClamp, uv + float2(0, texelSize.y)).rgb;
            //     float3 c2 = SAMPLE_TEXTURE2D(_BlitTexture, sampler_LinearClamp, uv - float2(0, texelSize.y)).rgb;
            //     float3 c3 = SAMPLE_TEXTURE2D(_BlitTexture, sampler_LinearClamp, uv + float2(texelSize.x, 0)).rgb;
            //     float3 c4 = SAMPLE_TEXTURE2D(_BlitTexture, sampler_LinearClamp, uv - float2(texelSize.x, 0)).rgb;

            //     float centerLum = dot(center, float3(0.299, 0.587, 0.114));

            //     float diff = 0;
            //     diff = max(diff, abs(dot(c1, float3(0.299,0.587,0.114)) - centerLum));
            //     diff = max(diff, abs(dot(c2, float3(0.299,0.587,0.114)) - centerLum));
            //     diff = max(diff, abs(dot(c3, float3(0.299,0.587,0.114)) - centerLum));
            //     diff = max(diff, abs(dot(c4, float3(0.299,0.587,0.114)) - centerLum));

            //     return smoothstep(_ColorThreshold, _ColorThreshold + 0.05, diff);
            // }

            half4 Frag(Varyings input) : SV_Target
            {
                float2 uv = input.texcoord;
                // uv = floor(uv * _ScreenParams.xy) / _ScreenParams.xy;
                float2 texelSize = _Thickness / _ScreenParams.xy;

                // _BlitTexture comes from Blit.hlsl automatically
                float3 original = SAMPLE_TEXTURE2D(_BlitTexture, sampler_LinearClamp, uv).rgb;

                float depthEdge = DepthEdge(uv, texelSize);
                float normalEdge = NormalEdge(uv, texelSize);
                // float colorEdge = ColorEdge(uv, texelSize);

                float luminance = dot(original, float3(0.299, 0.587, 0.114));

                // suppress highlight in dark areas
                normalEdge *= smoothstep(0.2, 0.4, luminance);

                normalEdge *= (1 - depthEdge);

                // normalEdge *= step(0.5, luminance);

                float3 finalColor = original;

                finalColor = lerp(finalColor,
                    _HighlightColor.rgb,
                    normalEdge * _HighlightStrength);

                // float combinedShadow = max(depthEdge, colorEdge);

                finalColor = lerp(finalColor,
                    _ShadowColor.rgb,
                    depthEdge * _ShadowStrength);

                return float4(GetDepth(uv),GetDepth(uv),GetDepth(uv), 1);

                // return float4(normalEdge.xxx, 1);
            }

            ENDHLSL
        }
    }
}
