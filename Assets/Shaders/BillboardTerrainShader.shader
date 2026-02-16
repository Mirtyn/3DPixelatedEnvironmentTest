Shader "Custom/Billboard_Unlit_Inherit"
{
    Properties
    {
        _MainTex ("Grayscale Mask", 2D) = "white" {}
        _PlaneY ("Plane Y", Float) = 0
        _Cutoff ("Alpha Cutoff", Range(0,1)) = 0.5
    }

    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "Queue"="Transparent" }

        Pass
        {
            Blend SrcAlpha OneMinusSrcAlpha
            Cull Off
            ZWrite On

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_instancing
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            TEXTURE2D(_MainTex);
            SAMPLER(sampler_MainTex);

            TEXTURE2D(_SceneColorCopy);
            SAMPLER(sampler_SceneColorCopy);

            float _PlaneY;
            float _Cutoff;

            struct Attributes
            {
                float3 positionOS : POSITION;
                float2 uv : TEXCOORD0;
            };

            struct Varyings
            {
                float4 positionHCS : SV_POSITION;
                float2 uv : TEXCOORD0;
                float3 posWS : TEXCOORD1;
            };

            Varyings Vert(Attributes v)
            {
                Varyings o;
                o.positionHCS = TransformObjectToHClip(v.positionOS);
                o.uv = v.uv;
                o.posWS = mul(unity_ObjectToWorld, float4(v.positionOS,1)).xyz;
                return o;
            }

            float2 WorldToScreenUV(float3 worldPos)
            {
                float4 clip = TransformWorldToHClip(worldPos);
                float2 ndc = clip.xy / clip.w;
                return ndc * 0.5 + 0.5;
            }

            half4 Frag(Varyings i) : SV_Target
            {
                float3 groundPos = float3(i.posWS.x, _PlaneY, i.posWS.z);

                float2 uv = WorldToScreenUV(groundPos);

                float3 inheritedColor =
                    SAMPLE_TEXTURE2D(_SceneColorCopy, sampler_SceneColorCopy, uv).rgb;

                float4 mask = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, i.uv);

                float3 finalColor = inheritedColor * mask.r;

                clip(mask.a - _Cutoff);

                return float4(finalColor, mask.a);
            }

            ENDHLSL
        }
    }
}
