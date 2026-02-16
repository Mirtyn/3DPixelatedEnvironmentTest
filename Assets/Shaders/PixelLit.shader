Shader "Custom/PixelLit"
{
    Properties
    {
        _BaseColor ("Base Color", Color) = (1,1,1,1)
        _PixelResolution ("Pixel Resolution", Float) = 360
        _LightSteps ("Light Steps", Float) = 4
        _OutlineThickness ("Outline Thickness", Float) = 0.02
        _OutlineColor ("Outline Color", Color) = (0,0,0,1)
    }

    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" }

        Pass
        {
            Name "MainPass"
            Cull Back

            HLSLPROGRAM
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS_CASCADE
            #pragma multi_compile _ _SHADOWS_SOFT
            #pragma vertex vert
            #pragma fragment frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS   : NORMAL;
            };

            struct Varyings
            {
                float4 positionHCS : SV_POSITION;
                float3 normalWS    : TEXCOORD0;
            };

            float4 _BaseColor;
            float _PixelResolution;
            float _LightSteps;

            Varyings vert (Attributes v)
            {
                Varyings o;

                float3 positionWS = TransformObjectToWorld(v.positionOS.xyz);
                float4 clipPos = TransformWorldToHClip(positionWS);

                // --- Pixel Snapping ---
                float2 screenUV = clipPos.xy / clipPos.w;
                screenUV = floor(screenUV * _PixelResolution) / _PixelResolution;
                clipPos.xy = screenUV * clipPos.w;

                o.positionHCS = clipPos;
                o.normalWS = TransformObjectToWorldNormal(v.normalOS);

                return o;
            }

            half4 frag (Varyings i) : SV_Target
            {
                Light mainLight = GetMainLight();

                float NdotL = saturate(dot(i.normalWS, mainLight.direction));

                // Quantize lighting
                NdotL = floor(NdotL * _LightSteps) / _LightSteps;

                float3 finalColor = _BaseColor.rgb * NdotL;

                return float4(finalColor, 1);
            }

            ENDHLSL
        }

        // ---------- Outline Pass ----------
        Pass
        {
            Name "Outline"
            Cull Front

            HLSLPROGRAM
            #pragma vertex vertOutline
            #pragma fragment fragOutline
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            float _OutlineThickness;
            float4 _OutlineColor;

            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS   : NORMAL;
            };

            struct Varyings
            {
                float4 positionHCS : SV_POSITION;
            };

            Varyings vertOutline (Attributes v)
            {
                Varyings o;

                float3 pos = v.positionOS.xyz + v.normalOS * _OutlineThickness;
                float3 positionWS = TransformObjectToWorld(pos);

                o.positionHCS = TransformWorldToHClip(positionWS);
                return o;
            }

            half4 fragOutline (Varyings i) : SV_Target
            {
                return _OutlineColor;
            }

            ENDHLSL
        }
    }
}