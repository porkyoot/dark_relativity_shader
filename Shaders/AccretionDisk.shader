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

                float3 center = GetCenterWorld();
                float3 eyePos = GetEyePos();
                float3 centerToFrag = i.worldPos - center;
                float3 viewToCenter = normalize(center - eyePos);

                // Azimuthal cosine along line of sight: < 0 is foreground (Queue 3020, in front of BH), > 0 is background (Queue 3000, lensed behind BH)
                float fragDist = max(length(centerToFrag), 1e-4);
                float signedDepth = dot(centerToFrag / fragDist, viewToCenter);
                float depthWorld = dot(centerToFrag, viewToCenter);
                float lateralDist = length(centerToFrag - viewToCenter * depthWorld);

                // Parent BlackHole sphere radius is ~0.48x the plane outer radius (scale 0.21 * 5 = 1.05 vs sphere 0.50)
                float planeOuterWorld = max(GetMeshRadius() * (5.0 / 0.5), 1e-3);
                float bhSphereRadius = planeOuterWorld * 0.48;
                float approxRs = bhSphereRadius * 0.163;
                float eyeDist = length(eyePos - center);
                float inLensingField = 1.0 - smoothstep(bhSphereRadius * 0.68, bhSphereRadius * 1.02, fragDist);
                float wingMask = smoothstep(bhSphereRadius * 0.22, bhSphereRadius * 0.48, lateralDist) * inLensingField;

                // Direct 1:1 planar UV mapping with counter-clockwise rigid, precision-safe rotation;
                // on the foreground pass inside the lensing field, gently curve the inner limb outward as signedDepth -> 0
                // so the front inner ring merges smoothly into the gravitationally magnified back Einstein arch
                float2 uvCentered = centered;
            #if defined(_DISKPASS_FOREGROUNDONLY)
                float limbT = smoothstep(-0.68, 0.12, signedDepth) * inLensingField;
                float innerWeight = 1.0 - smoothstep(0.20, 0.62, r);
                uvCentered *= (1.0 - 0.18 * limbT * innerWeight);
            #endif
                float rigidAngle = frac(_Time.y * _RotationSpeed * 0.02) * DR_TWO_PI;
                float sA = sin(rigidAngle);
                float cA = cos(rigidAngle);
                float2 sampleUV = float2(
                    uvCentered.x * cA + uvCentered.y * sA,
                    -uvCentered.x * sA + uvCentered.y * cA
                ) + 0.5;

                half4 texCol = tex2D(_MainTex, sampleUV);
                float baseAlpha = saturate((float)texCol.a * radialMask * (float)_Color.a);
                if (baseAlpha <= 0.001)
                {
                    discard;
                }

                float seamWidth = lerp(_SeamBlend, 0.36, inLensingField);
                float backWeight = smoothstep(-seamWidth, seamWidth, signedDepth);
                float outsideCavityMask = smoothstep(approxRs * 1.45, approxRs * 2.55, eyeDist);
                float finalAlpha = baseAlpha;

            #if defined(_DISKPASS_BACKGROUNDONLY)
                // Extend background pass smoothly under the limb seam inside the lensing field so lensed rays never hit an empty gap
                float backWingBoost = smoothstep(-0.48, 0.08, signedDepth) * wingMask;
                finalAlpha = baseAlpha * max(backWeight, backWingBoost) * outsideCavityMask;
            #elif defined(_DISKPASS_FOREGROUNDONLY)
                // Exact Porter-Duff Over complement outside the lensing sphere so Back + Front composite as a single seamless plane;
                // fade smoothly across the inner limb inside the lensing field and fade out inside the cavity (< 2.5 Rs)
                float backAlpha = baseAlpha * backWeight;
                float complementAlpha = (baseAlpha * (1.0 - backWeight)) / max(1.0 - backAlpha, 1e-4);
                float softLimbAlpha = baseAlpha * (1.0 - backWeight);
                finalAlpha = lerp(complementAlpha, softLimbAlpha, inLensingField) * outsideCavityMask;
            #endif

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
