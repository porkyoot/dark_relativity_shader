Shader "DarkRelativity/SpecialRelativityObject"
{
    Properties
    {
        [Header(Surface Appearance)]
        _MainTex("Base Texture", 2D) = "white" {}
        [HDR] _BaseColor("Base Color / Emission", Color) = (1, 1, 1, 1)

        [Header(Relativistic Motion)]
        _SpeedFraction("Speed Fraction (% of c)", Range(0.0, 0.995)) = 0.0
        _VelocityDir("Velocity Direction (World Space)", Vector) = (0, 0, 1, 0)
        _SpeedOfLight("Simulated Speed of Light (m/s)", Float) = 100.0
        _BeamingIntensity("Doppler Beaming Intensity", Range(0.0, 1.0)) = 0.75
        [Toggle(USE_TERRELL_EFFECT)] _UseTerrellEffect("Enable Optical Delay (Terrell-Penrose Rotation)", Float) = 1

        [Header(Rendering State)]
        [Enum(UnityEngine.Rendering.BlendMode)] _SrcBlend("Source Blend", Float) = 1.0
        [Enum(UnityEngine.Rendering.BlendMode)] _DstBlend("Destination Blend", Float) = 0.0
        [Enum(Off, 0, On, 1)] _ZWrite("ZWrite", Float) = 1.0
    }

    SubShader
    {
        Tags { "RenderType" = "Opaque" "Queue" = "Geometry" }
        LOD 100
        Cull Back

        Pass
        {
            Name "SpecialRelativityObject"
            Blend [_SrcBlend] [_DstBlend]
            ZWrite [_ZWrite]

            CGPROGRAM
            #pragma target 3.0
            #pragma vertex vert_sr
            #pragma fragment frag_sr
            #pragma shader_feature_local USE_TERRELL_EFFECT
            #pragma multi_compile_instancing

            #include "SingularityDoppler.cginc"

            sampler2D _MainTex;
            float4 _MainTex_ST;
            half4 _BaseColor;
            float _SpeedFraction;
            float4 _VelocityDir;

            struct appdata_sr
            {
                float4 vertex : POSITION;
                float2 uv : TEXCOORD0;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct v2f_sr
            {
                float4 pos : SV_POSITION;
                float2 uv : TEXCOORD0;
                float3 worldPos : TEXCOORD1;
                UNITY_VERTEX_INPUT_INSTANCE_ID
                UNITY_VERTEX_OUTPUT_STEREO
            };

            inline float3 GetNormalizedVelocityDir()
            {
                float len = length(_VelocityDir.xyz);
                return (len > 1e-5) ? (_VelocityDir.xyz / len) : float3(0.0, 0.0, 1.0);
            }

            v2f_sr vert_sr(appdata_sr v)
            {
                v2f_sr o;
                UNITY_SETUP_INSTANCE_ID(v);
                UNITY_INITIALIZE_OUTPUT(v2f_sr, o);
                UNITY_TRANSFER_INSTANCE_ID(v, o);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

                o.uv = TRANSFORM_TEX(v.uv, _MainTex);

                float beta = clamp(_SpeedFraction, 0.0, 0.995);
                float3 worldPos = mul(unity_ObjectToWorld, v.vertex).xyz;
                if (beta < 1e-4)
                {
                    o.worldPos = worldPos;
                    o.pos = UnityObjectToClipPos(v.vertex);
                    return o;
                }

                float3 pivot = GetCenterWorld();
                float3 vDir = GetNormalizedVelocityDir();

                // Lorentz length contraction along direction of motion: L = L0 / gamma
                float invGamma = sqrt(max(1.0 - beta * beta, 1e-4));
                float3 offset = worldPos - pivot;
                float parallelComp = dot(offset, vDir);
                float3 perpComp = offset - parallelComp * vDir;
                worldPos = pivot + (parallelComp * invGamma) * vDir + perpComp;

            #ifdef USE_TERRELL_EFFECT
                // Retarded time-of-flight delay delta_t = |x_ret - x_cam| / c produces Terrell-Penrose visual rotation
                float3 eyePos = GetEyePos();
                float distToCam = distance(eyePos, worldPos);
                worldPos -= vDir * (beta * distToCam);
            #endif

                o.worldPos = worldPos;
                o.pos = mul(UNITY_MATRIX_VP, float4(worldPos, 1.0));
                return o;
            }

            half4 frag_sr(v2f_sr i) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

                half4 texColor = tex2D(_MainTex, i.uv) * _BaseColor;
                float beta = clamp(_SpeedFraction, 0.0, 0.995);
                if (beta < 1e-4)
                {
                    return texColor;
                }

                float3 viewDir = normalize(GetEyePos() - i.worldPos);
                float3 vDir = GetNormalizedVelocityDir();
                float cosTheta = dot(viewDir, vDir);

                float invGamma = sqrt(max(1.0 - beta * beta, 1e-4));
                float doppler = invGamma / max(1.0 - beta * cosTheta, 1e-3);
                texColor.rgb = ApplyRelativisticSpectrumShift(texColor.rgb, doppler, _BeamingIntensity);
                return texColor;
            }
            ENDCG
        }
    }
    Fallback "Diffuse"
}
