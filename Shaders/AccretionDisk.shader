Shader "DarkRelativity/AccretionDisk"
{
    Properties
    {
        [Header(Accretion Disk Texture and Glow)]
        [NoScaleOffset] _MainTex("Disk Plasma Texture (RGBA)", 2D) = "white" {}
        [HDR] _Color("Plasma Tint", Color) = (1.0, 0.92, 0.80, 1.0)
        _Emission("Emission Brightness", Range(0.1, 8.0)) = 1.65

        [Header(Relativistic Orbital Physics)]
        _RotationSpeed("Keplerian Swirl Speed", Range(-3.0, 3.0)) = 0.45
        _VelocityScale("Orbital Speed at ISCO (% of c)", Range(0.0, 0.90)) = 0.55
        _RedshiftFactor("Doppler Color & Beaming Strength", Range(0.0, 1.5)) = 0.85

        [Header(Geometry and Horizon Split)]
        [KeywordEnum(Full, BackgroundOnly, ForegroundOnly)] _DiskPass("Lensing Pass Split", Float) = 0
        _InnerRadius("Inner ISCO Radius (UV)", Range(0.03, 0.50)) = 0.045
        _TexInnerStart("Texture Hole Radius (UV)", Range(0.0, 0.40)) = 0.255
        _FadeWidth("Edge Softness", Range(0.01, 0.35)) = 0.025
        _SeamBlend("Foreground / Background Seam Softness", Range(0.005, 0.25)) = 0.08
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
            float _TexInnerStart;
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

                float2 centered = (i.uv - 0.5) * 2.0;
                float r = length(centered);
                if (r > 1.0 || r < _InnerRadius * 0.65)
                {
                    discard;
                }

                float innerMask = smoothstep(_InnerRadius - _FadeWidth * 0.35, _InnerRadius + _FadeWidth, r);
                float outerMask = 1.0 - smoothstep(1.0 - _FadeWidth * 2.5, 1.0, r);
                float radialMask = innerMask * outerMask;

                float3 center = GetCenterWorld();
                float3 eyePos = GetEyePos();
                float3 centerToFrag = i.worldPos - center;
                float3 viewToCenter = normalize(center - eyePos);

                // Azimuthal cosine along line of sight: < 0 is foreground (in front of shadow), > 0 is background (lensed by GrabPass)
                float fragDist = max(length(centerToFrag), 1e-4);
                float signedDepth = dot(centerToFrag / fragDist, viewToCenter);
                float passMask = 1.0;

            #if defined(_DISKPASS_BACKGROUNDONLY)
                passMask = smoothstep(-_SeamBlend, _SeamBlend, signedDepth);
            #elif defined(_DISKPASS_FOREGROUNDONLY)
                passMask = 1.0 - smoothstep(-_SeamBlend, _SeamBlend, signedDepth);
            #endif

                if (passMask * radialMask <= 0.001)
                {
                    discard;
                }

                // Differential Keplerian orbital rotation and radial remap from physical ISCO to texture hole
                float keplerFactor = pow(max(_InnerRadius / max(r, 0.04), 0.05), 0.55);
                float swirlAngle = _Time.y * _RotationSpeed * (0.65 + 0.65 * keplerFactor);
                float sA = sin(swirlAngle);
                float cA = cos(swirlAngle);
                float texR = lerp(_TexInnerStart, 1.0, saturate((r - _InnerRadius) / max(1.0 - _InnerRadius, 1e-3)));
                float2 unitDir = (r > 1e-5) ? (centered / r) : float2(1.0, 0.0);
                float2 rotDir = float2(unitDir.x * cA - unitDir.y * sA, unitDir.x * sA + unitDir.y * cA);
                float2 sampleUV = (rotDir * texR) * 0.5 + 0.5;

                half4 texCol = tex2D(_MainTex, sampleUV);
                half alpha = saturate(texCol.a * (half)(radialMask * passMask) * _Color.a);

                // Local orbital velocity tangent vector in world space around disk normal (local Y)
                float3 diskNormal = GetSpinAxisWorld();
                float3 radialDir = normalize(centerToFrag + float3(1e-5, 0.0, 0.0));
                float spinSign = (_RotationSpeed >= 0.0) ? 1.0 : -1.0;
                float3 tangentVelDir = normalize(cross(diskNormal, radialDir)) * spinSign;

                // Relativistic Doppler factor D = 1 / (gamma * (1 - beta * cosTheta))
                float3 fragToEye = normalize(eyePos - i.worldPos);
                float beta = clamp(_VelocityScale * keplerFactor, 0.0, 0.88);
                float invGamma = sqrt(max(1.0 - beta * beta, 0.02));
                float cosEmit = dot(tangentVelDir, fragToEye);
                float rawDoppler = invGamma / max(1.0 - beta * cosEmit, 0.08);
                float doppler = lerp(1.0, rawDoppler, saturate(_RedshiftFactor));

                // Gravitational redshift near ISCO (sqrt(1 - Rs / r_orb))
                float gravDim = lerp(1.0, sqrt(saturate(1.0 - (_InnerRadius * 0.55) / max(r, 0.1))), 0.45 * saturate(_RedshiftFactor));

                half3 plasma = texCol.rgb * _Color.rgb * (half)(_Emission * gravDim);
                plasma = ApplyRelativisticSpectrumShift(plasma, doppler, saturate(_RedshiftFactor * 0.85));

                return half4(plasma, alpha);
            }
            ENDCG
        }
    }
    Fallback Off
}
