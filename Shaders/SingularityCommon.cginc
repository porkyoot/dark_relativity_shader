#ifndef SINGULARITY_COMMON_INCLUDED
#define SINGULARITY_COMMON_INCLUDED

#include "UnityCG.cginc"

#define DR_PI 3.14159265359
#define DR_HALF_PI 1.57079632679
#define DR_TWO_PI 6.28318530718
#define DR_LUT_MAX_ANGLE 32.0

struct appdata
{
    float4 vertex : POSITION;
    float3 normal : NORMAL;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct v2f
{
    float4 pos : SV_POSITION;
    float3 worldPos : TEXCOORD0;
    float3 normalWorld : TEXCOORD1;
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

float _RealRadius;
float _DistortionStrength;
float _DistortionPower;
float _SpeedOfLight;
float _RotationVelocity;
float _BeamingIntensity;
float _FringeWidth;
float _FringeStrength;
float _HorizonLensingLimit;
float _ScreenBorderBlendWidth;
float _OuterEdgeBlendWidth;
float _MaxRings;

inline float3 GetEyePos()
{
    return _WorldSpaceCameraPos;
}

inline float3 GetCenterWorld()
{
    return unity_ObjectToWorld._m03_m13_m23;
}

inline float3 GetSpinAxisWorld()
{
    float3 axis = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21);
    float len = length(axis);
    return (len > 1e-5) ? (axis / len) : float3(0.0, 1.0, 0.0);
}

inline float GetMeshRadius()
{
    float sx = length(float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20));
    float sy = length(float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21));
    float sz = length(float3(unity_ObjectToWorld._m02, unity_ObjectToWorld._m12, unity_ObjectToWorld._m22));
    return min(sx, min(sy, sz)) * 0.5;
}

inline float GetSafeMeshRadius()
{
    // Inscribed radius inside Unity's built-in 24-segment sphere chords to eliminate polygon faceting
    return GetMeshRadius() * 0.960;
}

inline float GetDimensionlessSpin()
{
    return clamp(_RotationVelocity / max(_SpeedOfLight, 0.001), -0.99, 0.99);
}

inline v2f vert_common(appdata v)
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

// Bardeen / Kerr D-shaped shadow asymmetry and slight polar oblateness
inline float ComputeKerrHorizonScale(float3 rayDir, float3 singularityDir, float3 perpendicular, float3 spinAxis)
{
    float a = GetDimensionlessSpin();
    float absA = abs(a);
    if (absA < 1e-4)
    {
        return 1.0;
    }

    float polarCos = dot(rayDir, spinAxis);
    float polarSqueeze = 1.0 - (polarCos * polarCos) * absA * 0.14;

    float3 rawSpin = cross(singularityDir, spinAxis);
    float sinInc = length(rawSpin);
    float3 progradeDir = (sinInc > 1e-4) ? (rawSpin / sinInc) : float3(0.0, 0.0, 0.0);

    // Prograde photons orbit closer to the horizon (flattening the approaching side into a D-shadow)
    float eqAlign = dot(perpendicular, progradeDir) * sign(a);
    float progradeFlatten = max(eqAlign, 0.0) * 0.19;
    float retrogradeBulge = max(-eqAlign, 0.0) * 0.05;
    float dShadow = 1.0 + (-progradeFlatten + retrogradeBulge) * sinInc * absA;

    return clamp(polarSqueeze * dShadow, 0.62, 1.20);
}

// Exact Perlick & Tsupko (2022) Schwarzschild shadow cosine outside photon sphere (r >= 1.5 Rs),
// with C1-continuous Painleve-Gullstrand infalling-observer continuation across r = 1.5 Rs and r = Rs.
inline float ComputeBlackHoleHorizonCos(float distToCenter, float effRs)
{
    float rs = max(effRs, 1e-5);
    if (distToCenter >= rs * 1.5)
    {
        float x = rs / distToCenter;
        return (1.0 - 1.5 * x) * sqrt(1.0 + 3.0 * x);
    }

    // t in [0, 1] for r in [0, 1.5 Rs]; matches value 0 and slope 2/sqrt(3) at r = 1.5 Rs
    float t = saturate(distToCenter / (rs * 1.5));
    return -(1.0 - t) * (1.0 + 0.7320508 * t);
}

inline float ComputeOuterMeshEdgeFade(float distToCenter, float safeMeshRadius, float cosViewToCenter)
{
    if (distToCenter <= safeMeshRadius)
    {
        return 1.0;
    }

    float sinMesh = saturate(safeMeshRadius / max(distToCenter, 1e-4));
    float cosMesh = sqrt(max(0.0, 1.0 - sinMesh * sinMesh));
    float blendRange = max(_OuterEdgeBlendWidth, 0.005) * (1.0 - cosMesh);
    float t = saturate((cosViewToCenter - cosMesh) / max(blendRange, 1e-5));
    return t * t * (3.0 - 2.0 * t);
}

inline float ComputeMeshDeflectionDamping(float distToCenter, float safeMeshRadius, float thetaFromCenter)
{
    if (distToCenter <= safeMeshRadius)
    {
        return 1.0;
    }

    float sinMesh = saturate(safeMeshRadius / max(distToCenter, 1e-4));
    float thetaMesh = asin(sinMesh);
    float fadeBand = max(thetaMesh * max(_OuterEdgeBlendWidth * 1.8, 0.12), 1e-4);
    float t = saturate((thetaMesh - thetaFromCenter) / fadeBand);
    return t * t * (3.0 - 2.0 * t);
}

// Smooth super-elliptical vignette for GrabPass -> ReflectionProbe transition (no diagonal corner box)
inline float ComputeScreenGrabBlend(float2 uv, float clipW, float borderWidth)
{
    if (clipW <= 0.0 || any(uv <= 0.0) || any(uv >= 1.0))
    {
        return 0.0;
    }

    float bw = clamp(borderWidth, 0.02, 0.48);
    float2 halfSpan = float2(0.5 - bw, 0.5 - bw);
    float2 excess = max(abs(uv - 0.5) - halfSpan, 0.0) / bw;
    float radial = saturate(1.0 - length(excess));
    return radial * radial * (3.0 - 2.0 * radial);
}

#endif // SINGULARITY_COMMON_INCLUDED
