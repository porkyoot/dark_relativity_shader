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

// Smooth C2 interior blend factor: 0.0 at/outside the sphere surface (r >= safeMeshRadius),
// rising smoothly to 1.0 in the strong-field interior (r <= 2.2 * coreRadius) so falling inward
// while looking outward never hits a sudden distortion jump.
inline float ComputeInteriorLensingBlend(float distToCenter, float safeMeshRadius, float coreRadius)
{
    if (distToCenter >= safeMeshRadius)
    {
        return 0.0;
    }

    float span = max(safeMeshRadius - coreRadius * 2.2, 1e-4);
    float s = saturate((safeMeshRadius - distToCenter) / span);
    return s * s * s * (s * (s * 6.0 - 15.0) + 10.0);
}

inline float ComputeSurfaceFieldLimit(float distToCenter, float safeMeshRadius)
{
    return (distToCenter >= safeMeshRadius)
        ? asin(saturate(safeMeshRadius / max(distToCenter, 1e-4)))
        : DR_HALF_PI;
}

// C3-smooth gradual radial falloff from strong-field core out to the sphere surface,
// smoothly blending to 1.0 as the observer falls inward toward the photon sphere / throat.
inline float ComputeGradualLensingDamping(float theta, float thetaCore, float distToCenter, float safeMeshRadius, float coreRadius)
{
    float thetaLimit = ComputeSurfaceFieldLimit(distToCenter, safeMeshRadius);
    float u = saturate((theta - thetaCore) / max(thetaLimit - thetaCore, 1e-4));
    float cutoff = clamp(1.04 - _OuterEdgeBlendWidth * 0.40, 0.72, 0.96);
    float t = saturate(u / cutoff);
    float omT = 1.0 - t;
    float omT2 = omT * omT;
    float surfaceDamp = (omT2 * omT2) * (1.0 + 4.0 * t);

    float interiorBlend = ComputeInteriorLensingBlend(distToCenter, safeMeshRadius, coreRadius);
    return lerp(surfaceDamp, 1.0, interiorBlend);
}

inline float ComputeOuterMeshEdgeFade(float theta, float thetaCore, float distToCenter, float safeMeshRadius, float coreRadius, bool hasGrabPass)
{
    float interiorBlend = ComputeInteriorLensingBlend(distToCenter, safeMeshRadius, coreRadius);
    if (!hasGrabPass)
    {
        if (theta <= thetaCore * 1.05)
        {
            return 1.0;
        }
        float damp = ComputeGradualLensingDamping(theta, thetaCore, distToCenter, safeMeshRadius, coreRadius);
        return saturate(damp * 1.15);
    }

    float thetaLimit = ComputeSurfaceFieldLimit(distToCenter, safeMeshRadius);
    float u = saturate((theta - thetaCore) / max(thetaLimit - thetaCore, 1e-4));
    float s = saturate((1.0 - u) / 0.14);
    float surfaceFade = s * s * (3.0 - 2.0 * s);
    return lerp(surfaceFade, 1.0, interiorBlend);
}

// Smooth super-elliptical vignette for GrabPass -> ReflectionProbe transition, scaled by actual ray deflection
// so zero-deflection outer pixels always match the live on-screen background 1:1 even near screen borders
inline float ComputeScreenGrabBlend(float2 uv, float clipW, float borderWidth)
{
    if (clipW <= 0.0 || any(uv <= 0.0) || any(uv >= 1.0))
    {
        return 0.0;
    }

    float bw = clamp(borderWidth, 0.002, 0.48);
    float2 halfSpan = float2(0.5 - bw, 0.5 - bw);
    float2 excess = max(abs(uv - 0.5) - halfSpan, 0.0) / bw;
    float radial = saturate(1.0 - length(excess));
    return radial * radial * (3.0 - 2.0 * radial);
}

#endif // SINGULARITY_COMMON_INCLUDED
