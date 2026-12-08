Shader "DarkRelativity/CameraRelativity"
{
    Properties
    {
        [HideInInspector] _MainTex("Screen Source", 2D) = "white" {}
        [Header(Observer Relativistic Motion)]
        _PlayerSpeed("Forward Speed (m/s)", Float) = 0.0
        _SpeedOfLight("Simulated Speed of Light (m/s)", Float) = 10.0
        _CameraFOV("Camera Vertical FOV (deg)", Range(30.0, 130.0)) = 75.0
        _BeamingIntensity("Searchlight Beaming Intensity", Range(0.0, 1.0)) = 0.65
    }

    SubShader
    {
        Tags { "RenderType" = "Opaque" "PreviewType" = "Plane" }
        Cull Off
        ZWrite Off
        ZTest Always

        Pass
        {
            Name "CameraRelativityAberration"
            CGPROGRAM
            #pragma target 3.0
            #pragma vertex vert_cam
            #pragma fragment frag_cam
            #pragma multi_compile_instancing

            #include "SingularityDoppler.cginc"

            UNITY_DECLARE_SCREENSPACE_TEXTURE(_MainTex);
            float4 _MainTex_TexelSize;
            float _PlayerSpeed;
            float _CameraFOV;

            struct appdata_cam
            {
                float4 vertex : POSITION;
                float2 uv : TEXCOORD0;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct v2f_cam
            {
                float4 pos : SV_POSITION;
                float2 uv : TEXCOORD0;
                UNITY_VERTEX_INPUT_INSTANCE_ID
                UNITY_VERTEX_OUTPUT_STEREO
            };

            inline float EvaluateAberrationTangentRatio(float rPlane, float beta, float invGamma)
            {
                float invLen = rsqrt(1.0 + rPlane * rPlane);
                float cosPrime = invLen;
                float sinPrime = rPlane * invLen;
                float cosRest = (cosPrime - beta) / max(1.0 - beta * cosPrime, 1e-4);
                float sinRest = (invGamma * sinPrime) / max(1.0 - beta * cosPrime, 1e-4);
                float tanRest = sinRest / max(cosRest, 0.22);
                return (rPlane > 1e-4) ? (tanRest / rPlane) : (invGamma / max(1.0 - beta, 1e-4));
            }

            v2f_cam vert_cam(appdata_cam v)
            {
                v2f_cam o;
                UNITY_SETUP_INSTANCE_ID(v);
                UNITY_INITIALIZE_OUTPUT(v2f_cam, o);
                UNITY_TRANSFER_INSTANCE_ID(v, o);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv = v.uv;
                return o;
            }

            half4 frag_cam(v2f_cam i) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

                float c = max(_SpeedOfLight, 0.001);
                float beta = clamp(_PlayerSpeed / c, -0.985, 0.985);
                if (abs(beta) < 1e-4)
                {
                    return UNITY_SAMPLE_SCREENSPACE_TEXTURE(_MainTex, i.uv);
                }

                float aspect = (_MainTex_TexelSize.w > 0.0) ? (_MainTex_TexelSize.z / _MainTex_TexelSize.w) : 1.7778;
                float tanHalfFov = tan(radians(clamp(_CameraFOV, 30.0, 130.0)) * 0.5);
                float2 ndc = (i.uv - 0.5) * 2.0;
                float2 viewPlane = float2(ndc.x * aspect, ndc.y) * tanHalfFov;
                float rPrime = length(viewPlane);
                float cosThetaPrime = rsqrt(1.0 + rPrime * rPrime);
                float invGamma = sqrt(max(1.0 - beta * beta, 1e-4));

                // Smooth C-infinity radially symmetric Einstein relativistic aberration normalized to vertical frustum
                float refRadius = tanHalfFov * 1.15;
                float localRatio = EvaluateAberrationTangentRatio(rPrime, beta, invGamma);
                float refRatio = EvaluateAberrationTangentRatio(refRadius, beta, invGamma);
                float warpScale = clamp(localRatio / max(refRatio, 1e-4), 0.35, 1.65);

                float2 warpedUV = (ndc * warpScale) * 0.5 + 0.5;
                half4 srcCol = UNITY_SAMPLE_SCREENSPACE_TEXTURE(_MainTex, clamp(warpedUV, 0.001, 0.999));

                // Exact angle-dependent relativistic Doppler shift: forward blueshift searchlight -> neutral ring -> peripheral redshift
                float doppler = invGamma / max(1.0 - beta * cosThetaPrime, 0.08);
                half3 shifted = ApplyRelativisticSpectrumShift(srcCol.rgb, doppler, _BeamingIntensity);
                return half4(shifted, srcCol.a);
            }
            ENDCG
        }
    }
    Fallback Off
}
