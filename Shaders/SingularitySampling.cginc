#ifndef SINGULARITY_SAMPLING_INCLUDED
#define SINGULARITY_SAMPLING_INCLUDED

#include "SingularityDoppler.cginc"

#if SINGULARITY_HAS_GRABPASS
UNITY_DECLARE_SCREENSPACE_TEXTURE(_DarkRelativityGrab);
#endif

samplerCUBE _WormholeSkybox;
half4 _WormholeSkybox_HDR;
samplerCUBE _ManualEnvironmentMap;
half4 _ManualEnvironmentMap_HDR;
sampler2D _GeodesicLUT;

float _LUTMaxDistance;
float4 _OtherSingularityPos;
float _OtherSingularityRadius;
float _OtherSingularityType;

float _SkyboxBrightness;
float _InnerRefraction;
float _InnerCurvePower;
float _TimeDilationShift;
float _WormholeDepth;
float _EdgeBlendWidth;

inline half3 SampleEnvironmentProbe(float3 rayDir)
{
#if !SINGULARITY_HAS_GRABPASS || defined(USE_MANUAL_PROBE)
    half4 rawCube = texCUBElod(_ManualEnvironmentMap, float4(rayDir, 0.0));
    return DecodeHDR(rawCube, _ManualEnvironmentMap_HDR);
#else
    half4 rawCube = UNITY_SAMPLE_TEXCUBE_LOD(unity_SpecCube0, rayDir, 0.0);
    return DecodeHDR(rawCube, unity_SpecCube0_HDR);
#endif
}

inline half3 SampleUniverseA(float3 eyePos, float3 lensedRay, float distToCenter, float meshRadius, float grabFade)
{
    half3 probeCol = SampleEnvironmentProbe(lensedRay);
    half3 col = probeCol;

#if SINGULARITY_HAS_GRABPASS
    if (grabFade > 0.001)
    {
        float projDist = (distToCenter <= meshRadius) ? (meshRadius * 4.0) : distToCenter;
        float3 projWorld = eyePos + lensedRay * projDist;
        float4 clipPos = UnityWorldToClipPos(projWorld);
        float2 grabUV = ComputeGrabScreenPos(clipPos).xy / max(abs(clipPos.w), 1e-4);
        float grabBlend = ComputeScreenGrabBlend(grabUV, clipPos.w, _ScreenBorderBlendWidth) * grabFade;
        if (grabBlend > 0.001)
        {
            half3 grabCol = UNITY_SAMPLE_SCREENSPACE_TEXTURE(_DarkRelativityGrab, saturate(grabUV)).rgb;
            col = lerp(probeCol, grabCol, (half)grabBlend);
        }
    }
#endif

    return SamplePairedSingularity(
        col, eyePos, lensedRay,
        _OtherSingularityPos, _OtherSingularityRadius, _OtherSingularityType,
        _WormholeSkybox, _WormholeSkybox_HDR, _SkyboxBrightness);
}

inline half3 SampleUniverseB(float3 rayDir)
{
    half4 rawSky = texCUBElod(_WormholeSkybox, float4(rayDir, 0.0));
    return DecodeHDR(rawSky, _WormholeSkybox_HDR) * (half)_SkyboxBrightness;
}

float4 _GeodesicLUT_TexelSize;

inline float DecodeLut16(float4 texel)
{
    return ((texel.r * 255.0 * 256.0) + (texel.b * 255.0)) * (DR_LUT_MAX_ANGLE / 65535.0);
}

inline float LookupLutAngle(float rOverRadius, float angleRad)
{
    float rNorm = (rOverRadius - 1.0) / max(_LUTMaxDistance - 1.0, 1e-4);
    float2 uv = float2(sqrt(saturate(rNorm)), saturate(angleRad / DR_PI));

    float2 res = (_GeodesicLUT_TexelSize.zw > 1.0) ? _GeodesicLUT_TexelSize.zw : float2(512.0, 512.0);
    float2 invRes = 1.0 / res;
    float2 pixel = uv * (res - 1.0);
    float2 idx0 = floor(pixel);
    float2 fracUV = pixel - idx0;

    float2 uv00 = (idx0 + 0.5) * invRes;
    float2 uv10 = (min(idx0 + float2(1.0, 0.0), res - 1.0) + 0.5) * invRes;
    float2 uv01 = (min(idx0 + float2(0.0, 1.0), res - 1.0) + 0.5) * invRes;
    float2 uv11 = (min(idx0 + float2(1.0, 1.0), res - 1.0) + 0.5) * invRes;

    float a00 = DecodeLut16(tex2Dlod(_GeodesicLUT, float4(uv00, 0.0, 0.0)));
    float a10 = DecodeLut16(tex2Dlod(_GeodesicLUT, float4(uv10, 0.0, 0.0)));
    float a01 = DecodeLut16(tex2Dlod(_GeodesicLUT, float4(uv01, 0.0, 0.0)));
    float a11 = DecodeLut16(tex2Dlod(_GeodesicLUT, float4(uv11, 0.0, 0.0)));

    return lerp(lerp(a00, a10, fracUV.x), lerp(a01, a11, fracUV.x), fracUV.y);
}

#endif // SINGULARITY_SAMPLING_INCLUDED
