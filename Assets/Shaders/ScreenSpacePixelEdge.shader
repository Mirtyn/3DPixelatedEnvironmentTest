Shader "Custom/PixelOutline/SobelNMS_Lit"
{
    Properties
    {
        _OutlineColor ("Outline Color (Depth)", Color)      = (0,0,0,1)
        _EdgeColor    ("Edge Color (Normals)", Color)      = (1,1,1,1)

        _DepthWeight  ("Depth Weight", Range(0,1))         = 0.8
        _NormalWeight ("Normal Weight", Range(0,1))        = 0.6

        _GradientThreshold ("Gradient Threshold", Float)  = 0.02
        _NormalThreshold   ("Normal Threshold", Float)    = 0.15

        _OutlineStrength ("Outline Strength", Range(0,1)) = 1
        _EdgeStrength    ("Edge Strength", Range(0,1))    = 1

        _MainLightDirectionWS ("Main Light Direction (world)", Vector) = (0,1,0,0)
        _LightSteps           ("Light Steps (quantize)", Float)        = 4
        _EdgeLightInfluence   ("Edge Light Influence", Range(0,2))     = 1.0
        _EdgeLightTint        ("Edge Light Tint", Color)               = (1,0.98,0.85,1)
    }

    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "SobelNMS_Lit"
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            // Input textures (Blit.hlsl provides _BlitTexture in many URP setups, but declare explicitly)
            SAMPLER(sampler_BlitTexture);

            TEXTURE2D(_CameraDepthTexture);
            SAMPLER(sampler_CameraDepthTexture);

            TEXTURE2D(_CameraNormalsTexture);
            SAMPLER(sampler_CameraNormalsTexture);

            float4 _OutlineColor;
            float4 _EdgeColor;

            float _DepthWeight;
            float _NormalWeight;
            float _GradientThreshold;
            float _NormalThreshold;
            float _OutlineStrength;
            float _EdgeStrength;

            float3 _MainLightDirectionWS;
            float _LightSteps;
            float _EdgeLightInfluence;
            float4 _EdgeLightTint;

            // --- constants & helpers ---
            static const float FAR_DEPTH_RAW = 0.9999;
            static const float SKY_SENTINEL = 1e6;
            static const float DEPTH_EPS = 1e-5;

            // read linear eye depth; return SKY_SENTINEL for sky/cleared pixels
            float GetDepthSafe(float2 uv)
            {
                float raw = SAMPLE_TEXTURE2D(_CameraDepthTexture, sampler_CameraDepthTexture, uv).r;
                if (raw >= FAR_DEPTH_RAW) return SKY_SENTINEL;
                return LinearEyeDepth(raw, _ZBufferParams);
            }

            // read normal stored in texture (assumes normals encoded 0..1). Returns normalized view-space normal.
            float3 GetNormalSafe(float2 uv)
            {
                float3 n = SAMPLE_TEXTURE2D(_CameraNormalsTexture, sampler_CameraNormalsTexture, uv).xyz;
                // If normals texture returns near-zero for missing, this will still produce a stable vector
                return normalize(n * 2.0 - 1.0);
            }

            // Ownership: 1.0 if center is in front of neighbor (or neighbor is sky), else 0
            float OwnershipMask(float centerDepth, float neighborDepth)
            {
                if (neighborDepth >= SKY_SENTINEL) return (centerDepth < SKY_SENTINEL) ? 1.0 : 0.0;
                if (centerDepth >= SKY_SENTINEL) return 0.0;
                return step(centerDepth, neighborDepth + DEPTH_EPS);
            }

            // Sobel on scalar depth. Returns signed gx, gy.
            float2 SobelDepthGrad(float2 uv, float2 texel)
            {
                float d00 = GetDepthSafe(uv);
                float dL  = GetDepthSafe(uv - float2(texel.x, 0));
                float dR  = GetDepthSafe(uv + float2(texel.x, 0));
                float dU  = GetDepthSafe(uv + float2(0, texel.y));
                float dD  = GetDepthSafe(uv - float2(0, texel.y));
                float dUL = GetDepthSafe(uv + float2(-texel.x, texel.y));
                float dUR = GetDepthSafe(uv + float2(texel.x, texel.y));
                float dDL = GetDepthSafe(uv + float2(-texel.x, -texel.y));
                float dDR = GetDepthSafe(uv + float2(texel.x, -texel.y));

                float mL  = OwnershipMask(d00, dL);
                float mR  = OwnershipMask(d00, dR);
                float mU  = OwnershipMask(d00, dU);
                float mD  = OwnershipMask(d00, dD);
                float mUL = OwnershipMask(d00, dUL);
                float mUR = OwnershipMask(d00, dUR);
                float mDL = OwnershipMask(d00, dDL);
                float mDR = OwnershipMask(d00, dDR);

                float c = (d00 >= SKY_SENTINEL) ? 0 : d00;

                float L  = (dL  >= SKY_SENTINEL) ? 0 : (c - dL)  * mL;
                float R  = (dR  >= SKY_SENTINEL) ? 0 : (c - dR)  * mR;
                float U  = (dU  >= SKY_SENTINEL) ? 0 : (c - dU)  * mU;
                float D  = (dD  >= SKY_SENTINEL) ? 0 : (c - dD)  * mD;
                float UL = (dUL >= SKY_SENTINEL) ? 0 : (c - dUL) * mUL;
                float UR = (dUR >= SKY_SENTINEL) ? 0 : (c - dUR) * mUR;
                float DL = (dDL >= SKY_SENTINEL) ? 0 : (c - dDL) * mDL;
                float DR = (dDR >= SKY_SENTINEL) ? 0 : (c - dDR) * mDR;

                float gx = (-1.0*UL) + (-2.0*L) + (-1.0*DL) + (1.0*UR) + (2.0*R) + (1.0*DR);
                float gy = (-1.0*DL) + (-2.0*D) + (-1.0*DR) + (1.0*UL) + (2.0*U) + (1.0*UR);

                // scale to per-pixel gradient
                gx *= 0.5 / texel.x;
                gy *= 0.5 / texel.y;

                return float2(gx, gy);
            }

            // Sobel on normals: compute per-component sobel then combine magnitude
            float2 SobelNormalGrad(float2 uv, float2 texel)
            {
                float3 nC = GetNormalSafe(uv);
                float3 nL = GetNormalSafe(uv - float2(texel.x,0));
                float3 nR = GetNormalSafe(uv + float2(texel.x,0));
                float3 nU = GetNormalSafe(uv + float2(0,texel.y));
                float3 nD = GetNormalSafe(uv - float2(0,texel.y));
                float3 nUL = GetNormalSafe(uv + float2(-texel.x, texel.y));
                float3 nUR = GetNormalSafe(uv + float2(texel.x, texel.y));
                float3 nDL = GetNormalSafe(uv + float2(-texel.x, -texel.y));
                float3 nDR = GetNormalSafe(uv + float2(texel.x, -texel.y));

                float gx_x = (-1.0 * nUL.x) + (-2.0 * nL.x) + (-1.0 * nDL.x) + (1.0 * nUR.x) + (2.0 * nR.x) + (1.0 * nDR.x);
                float gy_x = (-1.0 * nDL.x) + (-2.0 * nD.x) + (-1.0 * nDR.x) + (1.0 * nUL.x) + (2.0 * nU.x) + (1.0 * nUR.x);

                float gx_y = (-1.0 * nUL.y) + (-2.0 * nL.y) + (-1.0 * nDL.y) + (1.0 * nUR.y) + (2.0 * nR.y) + (1.0 * nDR.y);
                float gy_y = (-1.0 * nDL.y) + (-2.0 * nD.y) + (-1.0 * nDR.y) + (1.0 * nUL.y) + (2.0 * nU.y) + (1.0 * nUR.y);

                float gx_z = (-1.0 * nUL.z) + (-2.0 * nL.z) + (-1.0 * nDL.z) + (1.0 * nUR.z) + (2.0 * nR.z) + (1.0 * nDR.z);
                float gy_z = (-1.0 * nDL.z) + (-2.0 * nD.z) + (-1.0 * nDR.z) + (1.0 * nUL.z) + (2.0 * nU.z) + (1.0 * nUR.z);

                float gx = gx_x*gx_x + gx_y*gx_y + gx_z*gx_z; // energy
                float gy = gy_x*gy_x + gy_y*gy_y + gy_z*gy_z;

                gx = sqrt(gx) * (0.5 / texel.x);
                gy = sqrt(gy) * (0.5 / texel.y);

                return float2(gx, gy);
            }

            // Non-maximum suppression (thin edges to 1px)
            float NonMaxSuppress(float mag, float gx, float gy, float2 uv, float2 texel)
            {
                if (mag <= 1e-6) return 0.0;
                float2 dir = float2(gx, gy);
                float dirLen = length(dir);
                if (dirLen < 1e-6) return 0.0;
                float2 unit = dir / dirLen;

                // sample neighbors along gradient direction
                float2 p1 = uv + unit * texel;
                float2 p2 = uv - unit * texel;

                float2 g1 = SobelDepthGrad(p1, texel);
                float2 g2 = SobelDepthGrad(p2, texel);

                float mag1 = length(g1);
                float mag2 = length(g2);

                // Keep if center >= both neighbors
                return step(mag1, mag) * step(mag2, mag);
            }

            half4 Frag(Varyings IN) : SV_Target
            {
                float2 uv = IN.texcoord;
                float2 texel = 1.0 / _ScreenParams.xy;

                // original image
                float3 original = SAMPLE_TEXTURE2D(_BlitTexture, sampler_BlitTexture, uv).rgb;

                // gradients
                float2 dGrad = SobelDepthGrad(uv, texel);
                float dMag = length(dGrad);

                float2 nGrad = SobelNormalGrad(uv, texel);
                float nMag = length(nGrad);

                // combined magnitude (weighted)
                float combined = saturate(_DepthWeight * dMag + _NormalWeight * nMag);

                if (combined <= _GradientThreshold)
                {
                    return float4(original, 1.0);
                }

                float2 gradDirWeighted = (_DepthWeight * dGrad + _NormalWeight * nGrad);
                float gx = gradDirWeighted.x;
                float gy = gradDirWeighted.y;
                float mag = length(gradDirWeighted);

                // NMS thinning
                float keep = NonMaxSuppress(mag, gx, gy, uv, texel);

                // fallback simple silhouette ownership check if NMS fails
                if (keep <= 0.0)
                {
                    float depthCenter = GetDepthSafe(uv);
                    float right = GetDepthSafe(uv + float2(texel.x, 0));
                    float left  = GetDepthSafe(uv - float2(texel.x, 0));
                    float up    = GetDepthSafe(uv + float2(0, texel.y));
                    float down  = GetDepthSafe(uv - float2(0, -texel.y));

                    float silhouette = 0;
                    silhouette += step(_GradientThreshold, abs(depthCenter - right) / max(depthCenter, 1e-4)) * OwnershipMask(depthCenter, right);
                    silhouette += step(_GradientThreshold, abs(depthCenter - left)  / max(depthCenter, 1e-4)) * OwnershipMask(depthCenter, left);
                    silhouette += step(_GradientThreshold, abs(depthCenter - up)    / max(depthCenter, 1e-4)) * OwnershipMask(depthCenter, up);
                    silhouette += step(_GradientThreshold, abs(depthCenter - down)  / max(depthCenter, 1e-4)) * OwnershipMask(depthCenter, down);

                    if (silhouette <= 0.0)
                        return float4(original, 1.0);
                    keep = 1.0;
                }

                // compute separate edge values
                float depthEdgeVal = step(_GradientThreshold, dMag) * _OutlineStrength * keep;
                float normalEdgeVal = step(_NormalThreshold, nMag) * _EdgeStrength * keep;

                // Per-edge lighting: sample normal_center and compute N·L in view space
                float3 normalCenterVS = GetNormalSafe(uv);
                float3 lightDirVS = normalize(TransformWorldToViewDir(_MainLightDirectionWS));
                // Use -lightDirVS if your light convention uses forward vector; test if you need to invert
                float NdotL = saturate(dot(normalCenterVS, -lightDirVS));

                // quantize lighting to match clipped materials
                float q = (_LightSteps > 0.5) ? floor(NdotL * _LightSteps) / _LightSteps : NdotL;

                // lit edge colors (quantized)
                float3 edgeLitColor = lerp(_EdgeColor.rgb, _EdgeLightTint.rgb * (1.0 + q * _EdgeLightInfluence), q * _EdgeLightInfluence);
                float3 depthLitColor = lerp(_OutlineColor.rgb, _EdgeLightTint.rgb * (1.0 + q * _EdgeLightInfluence), q * _EdgeLightInfluence);

                // combine
                float3 col = original;
                col = lerp(col, edgeLitColor, normalEdgeVal);
                col = lerp(col, depthLitColor, depthEdgeVal);

                return float4(col, 1.0);
            }

            ENDHLSL
        }
    }
}
