Shader "DarkRelativity/AccretionDisk"
{
    Properties
    {
        [Header(Planar Disk Texture and Glow)]
        [NoScaleOffset] _MainTex("Accretion Disk Texture (RGBA)", 2D) = "white" {}
        [HDR] _Color("Plasma Tint", Color) = (1.0, 1.0, 1.0, 1.0)
        _Emission("Emission Brightness", Range(0.1, 6.0)) = 1.10

        [Header(Rigid Rotation and Relativistic Beaming)]
        _RotationSpeed("Disk Rotation Speed", Range(-3.0, 3.0)) = 0.25
        _VelocityScale("Orbital Velocity (% of c)", Range(0.0, 0.85)) = 0.45
        _RedshiftFactor("Doppler Beaming Strength", Range(0.0, 1.5)) = 0.35

        [Header(Planar Mask and Lensing Split)]
        [KeywordEnum(Full, BackgroundOnly, ForegroundOnly)] _DiskPass("Lensing Pass Split", Float) = 0
        _InnerRadius("Inner Hole Cutoff (UV)", Range(0.0, 0.45)) = 0.16
        _FadeWidth("Edge Feather Width", Range(0.005, 0.25)) = 0.03
        _SeamBlend("Foreground / Background Seam Width", Range(0.005, 0.20)) = 0.035
    }

    SubShader
    {
        Tags
        {
            "Queue" = "Transparent"
            "RenderType" = "Transparent"
            "IgnoreProjector" = "True"
            "DisableBatching" = "True"
        }

        Pass
        {
            Name "RelativisticAccretionDisk"
            Cull Off
            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha

            CGPROGRAM
            #pragma target 3.0
            #pragma vertex vert_disk
            #pragma fragment frag_disk
            #pragma multi_compile_instancing
            #pragma shader_feature_local _DISKPASS_FULL _DISKPASS_BACKGROUNDONLY _DISKPASS_FOREGROUNDONLY

            #include "SingularityDoppler.cginc"

            sampler2D _MainTex;
            half4 _Color;
            float _Emission;
            float _RotationSpeed;
            float _VelocityScale;
            float _RedshiftFactor;
            float _InnerRadius;
            float _FadeWidth;
            float _SeamBlend;

            struct appdata_disk
            {
                float4 vertex : POSITION;
                float2 uv : TEXCOORD0;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct v2f_disk
            {
                float4 pos : SV_POSITION;
                float2 uv : TEXCOORD0;
                float3 worldPos : TEXCOORD1;
                UNITY_VERTEX_INPUT_INSTANCE_ID
                UNITY_VERTEX_OUTPUT_STEREO
            };

            v2f_disk vert_disk(appdata_disk v)
            {
                v2f_disk o;
                UNITY_SETUP_INSTANCE_ID(v);
                UNITY_INITIALIZE_OUTPUT(v2f_disk, o);
                UNITY_TRANSFER_INSTANCE_ID(v, o);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv = v.uv;
                o.worldPos = mul(unity_ObjectToWorld, v.vertex).xyz;
                return o;
            }

            half4 frag_disk(v2f_disk i) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

                float2 centered = i.uv - 0.5;
                float r = length(centered) * 2.0;
                if (r > 1.0 || r < _InnerRadius * 0.80)
                {
                    discard;
                }

                float innerMask = (_InnerRadius > 0.001)
                    ? smoothstep(_InnerRadius - _FadeWidth * 0.5, _InnerRadius + _FadeWidth, r)
                    : 1.0;
                float outerMask = 1.0 - smoothstep(1.0 - _FadeWidth, 1.0, r);
                float radialMask = innerMask * outerMask;

                // Direct 1:1 planar UV mapping with counter-clockwise rigid, precision-safe rotation (zero differential winding rings)
                float rigidAngle = frac(_Time.y * _RotationSpeed * 0.02) * DR_TWO_PI;
                float sA = sin(rigidAngle);
                float cA = cos(rigidAngle);
                float2 sampleUV = float2(
                    centered.x * cA + centered.y * sA,
                    -centered.x * sA + centered.y * cA
                ) + 0.5;

                half4 texCol = tex2D(_MainTex, sampleUV);
                float baseAlpha = saturate((float)texCol.a * radialMask * (float)_Color.a);
                if (baseAlpha <= 0.001)
                {
                    discard;
                }

                float3 center = GetCenterWorld();
                float3 eyePos = GetEyePos();
                float3 centerToFrag = i.worldPos - center;
                float3 viewToCenter = normalize(center - eyePos);

                // Azimuthal cosine along line of sight: < 0 is foreground (Queue 3020, in front of BH), > 0 is background (Queue 3000, lensed behind BH)
                float fragDist = max(length(centerToFrag), 1e-4);
                float signedDepth = dot(centerToFrag / fragDist, viewToCenter);
                float depthWorld = dot(centerToFrag, viewToCenter);
                float lateralDist = length(centerToFrag - viewToCenter * depthWorld);

                // Parent BlackHole sphere radius is ~0.476x the plane outer radius (scale 0.21 * 5 = 1.05 vs sphere 0.50);
                // bridge the lateral wings inside the lensing field smoothly while keeping front/back strictly split across the shadow
                float planeOuterWorld = max(GetMeshRadius() * (5.0 / 0.5), 1e-3);
                float bhSphereRadius = planeOuterWorld * 0.48;
                float approxRs = bhSphereRadius * 0.163;
                float eyeDist = length(eyePos - center);
                float inLensingField = 1.0 - smoothstep(bhSphereRadius * 0.72, bhSphereRadius * 1.02, fragDist);
                float wingMask = smoothstep(bhSphereRadius * 0.38, bhSphereRadius * 0.62, lateralDist) * inLensingField;

                float seamWidth = lerp(_SeamBlend, 0.26, wingMask);
                float backWeight = smoothstep(-seamWidth, seamWidth, signedDepth);
                float finalAlpha = baseAlpha;

            #if defined(_DISKPASS_BACKGROUNDONLY)
                // Extend background pass slightly under the lateral wing seam inside the lensing sphere so lensed rays never hit an empty gap
                float backWingBoost = smoothstep(-0.42, 0.05, signedDepth) * wingMask;
                finalAlpha = baseAlpha * max(backWeight, backWingBoost);
            #elif defined(_DISKPASS_FOREGROUNDONLY)
                // Exact Porter-Duff Over complement outside the lensing sphere so Back + Front composite as a single seamless plane
                float backAlpha = baseAlpha * backWeight;
                float complementAlpha = (baseAlpha * (1.0 - backWeight)) / max(1.0 - backAlpha, 1e-4);
                // Once the camera enters the inner cavity (< 2.5 Rs), the disk is no longer in front of the black hole;
                // fade out the unlensed foreground pass so it never cuts undeformed across the interior shadow or escape window
                float outsideCavityMask = smoothstep(approxRs * 1.45, approxRs * 2.55, eyeDist);
                finalAlpha = complementAlpha * outsideCavityMask;
            #endif

                // Inside the photon sphere, enforce the Schwarzschild escape cone so no unlensed disk light leaks into the black shadow
                if (eyeDist < approxRs * 1.75)
                {
                    float3 rayDir = normalize(i.worldPos - eyePos);
                    float cosTheta = clamp(dot(rayDir, viewToCenter), -1.0, 1.0);
                    float theta = acos(cosTheta);
                    float thetaH = acos(clamp(ComputeBlackHoleHorizonCos(eyeDist, approxRs), -1.0, 1.0));
                    float escapeMask = smoothstep(thetaH, thetaH + 0.06, theta);
                    float interiorBlend = 1.0 - smoothstep(approxRs * 1.35, approxRs * 1.75, eyeDist);
                    finalAlpha *= lerp(1.0, escapeMask, interiorBlend);
                }

                if (finalAlpha <= 0.001)
                {
                    discard;
                }

                // Local orbital velocity tangent vector in world space around disk normal (counter-clockwise for +RotationSpeed)
                float3 diskNormal = GetSpinAxisWorld();
                float3 radialDir = centerToFrag / fragDist;
                float spinSign = (_RotationSpeed >= 0.0) ? 1.0 : -1.0;
                float3 tangentVelDir = normalize(cross(radialDir, diskNormal) + float3(1e-5, 0.0, 0.0)) * spinSign;

                // Relativistic Doppler factor D = 1 / (gamma * (1 - beta * cosTheta))
                float keplerProfile = pow(saturate(0.24 / max(r, 0.18)), 0.5);
                float3 fragToEye = normalize(eyePos - i.worldPos);
                float beta = clamp(_VelocityScale * keplerProfile, 0.0, 0.85);
                float invGamma = sqrt(max(1.0 - beta * beta, 0.04));
                float cosEmit = dot(tangentVelDir, fragToEye);
                float rawDoppler = invGamma / max(1.0 - beta * cosEmit, 0.12);
                float doppler = lerp(1.0, rawDoppler, saturate(_RedshiftFactor));

                half3 plasma = texCol.rgb * _Color.rgb * (half)_Emission;
                plasma = ApplyRelativisticSpectrumShift(plasma, doppler, saturate(_RedshiftFactor * 0.70));

                return half4(plasma, saturate((half)finalAlpha));
            }
            ENDCG
        }
    }
    Fallback Off
}
