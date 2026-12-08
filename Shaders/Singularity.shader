Shader "DarkRelativity/Singularity"
{
    Properties
    {
        [KeywordEnum(BlackHole, Wormhole)] _AnalyticMetric("Singularity Type", Float) = 0

        // Core Geometry & Lensing
        _RealRadius("Horizon / Throat Radius (Fraction of Mesh)", Range(0.01, 0.45)) = 0.15
        _DistortionStrength("Gravitational Lensing Scale", Range(0.1, 5.0)) = 1.0
        _DistortionPower("Analytic Falloff Exponent", Range(0.5, 3.0)) = 1.2
        _MaxRings("Max Photon Ring Orbits", Range(0.5, 6.0)) = 3.0
        _OuterEdgeBlendWidth("Outer Sphere Feather", Range(0.01, 0.5)) = 0.18
        _ScreenBorderBlendWidth("Screen-Edge Probe Feather", Range(0.02, 0.45)) = 0.18

        // Relativistic Spin & Beaming
        _SpeedOfLight("Simulated Speed of Light (c)", Float) = 100.0
        _RotationVelocity("Spin Velocity (fraction of c)", Float) = 60.0
        _BeamingIntensity("Doppler Beaming Intensity", Range(0.0, 1.0)) = 0.65

        // Black Hole Specific
        _FringeWidth("Photon Ring Corona Width", Range(0.0, 0.5)) = 0.10
        _FringeStrength("Photon Ring Corona Glow", Range(0.0, 10.0)) = 2.5
        _HorizonLensingLimit("Analytic Horizon Tightness", Range(0.5, 0.99)) = 0.85
        [NoScaleOffset] _AccretionDiskTex("Interior Accretion Disk Texture", 2D) = "black" {}
        _DiskOuterRadius("Interior Disk Radius (Local)", Range(0.0, 3.0)) = 1.05
        _DiskRotationSpeed("Interior Disk CCW Speed", Range(-3.0, 3.0)) = 0.25

        // Wormhole Specific
        [NoScaleOffset] _WormholeSkybox("Destination Skybox (Universe B)", Cube) = "_Skybox" {}
        _SkyboxBrightness("Destination Exposure", Range(0.0, 5.0)) = 1.0
        _InnerRefraction("Portal Field-of-View Scale", Range(0.25, 2.5)) = 1.0
        _InnerCurvePower("Analytic Inner Ring Strength", Range(0.5, 8.0)) = 2.5
        _EdgeBlendWidth("Throat Rim Anti-Aliasing", Range(0.002, 0.15)) = 0.025
        _TimeDilationShift("Throat Time-Dilation Shift", Range(-2.5, 2.5)) = 0.20
        _WormholeDepth("Interior Traversal Depth Scale", Range(0.5, 10.0)) = 2.5

        // Geodesic Ray-Traced LUT
        [Toggle(USE_GEODESIC_LUT)] _UseGeodesicLUT("Use Ray-Traced Geodesic LUT", Float) = 1
        [NoScaleOffset] _GeodesicLUT("Baked Geodesic LUT", 2D) = "black" {}
        _LUTMaxDistance("LUT Max Radial Extent (x Rs)", Float) = 50.0

        // Environment Probe Fallback
        [Toggle(USE_MANUAL_PROBE)] _UseManualProbe("Override Reflection Probe", Float) = 0
        [NoScaleOffset] _ManualEnvironmentMap("Custom Environment Cubemap", Cube) = "black" {}

        // Paired Singularity Mutual Lensing
        _OtherSingularityPos("Paired Singularity World Position", Vector) = (0, 0, 0, 0)
        _OtherSingularityRadius("Paired Singularity Apparent Radius", Float) = 0.0
        [KeywordEnum(None, BlackHole, Wormhole)] _OtherSingularityType("Paired Singularity Type", Float) = 0

        // Persisted Baker Settings
        [HideInInspector] _BakerResolution("Baker Resolution", Float) = 1024
        [HideInInspector] _BakerMaxSteps("Baker Max Steps", Float) = 12000
        [HideInInspector] _BakerStepSize("Baker Step Size", Float) = 0.004
    }

    SubShader
    {
        Tags
        {
            "Queue" = "Transparent+10"
            "RenderType" = "Transparent"
            "IgnoreProjector" = "True"
            "DisableBatching" = "True"
        }

        GrabPass
        {
            "_DarkRelativityGrab"
        }

        Pass
        {
            Name "SingularityLensing"
            Tags { "LightMode" = "Always" }

            ZWrite Off
            Cull Front
            Blend SrcAlpha OneMinusSrcAlpha

            CGPROGRAM
            #pragma target 3.0
            #pragma vertex vert
            #pragma fragment frag
            #pragma multi_compile_instancing
            #pragma shader_feature_local USE_MANUAL_PROBE
            #pragma shader_feature_local USE_GEODESIC_LUT
            #pragma shader_feature_local _ANALYTICMETRIC_BLACKHOLE _ANALYTICMETRIC_WORMHOLE

            #define SINGULARITY_HAS_GRABPASS 1
            #include "SingularityPass.cginc"

            // UNITY_VERTEX_INPUT_INSTANCE_ID and UNITY_VERTEX_OUTPUT_STEREO declared in appdata/v2f
            v2f vert(appdata v)
            {
                v2f o;
                UNITY_SETUP_INSTANCE_ID(v);
                UNITY_INITIALIZE_OUTPUT(v2f, o);
                UNITY_TRANSFER_INSTANCE_ID(v, o);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
                o.pos = UnityObjectToClipPos(v.vertex);
                o.worldPos = mul(unity_ObjectToWorld, v.vertex).xyz;
                o.normalWorld = UnityObjectToWorldNormal(v.normal);
                return o;
            }
            ENDCG
        }
    }

    CustomEditor "DarkRelativity.SingularityShaderGUI"
    Fallback Off
}
