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
sampler2D _AccretionDiskTex;

float _LUTMaxDistance;
float _DiskOuterRadius;
float _DiskRotationSpeed;
float4 _OtherSingularityPos;
float _OtherSingularityRadius;
float _OtherSingularityType;

float _SkyboxBrightness;
float _InnerRefraction;
float _InnerCurvePower;
float _TimeDilationShift;
float _WormholeDepth;
float _EdgeBlendWidth;

inline float2 MirrorGrabUV(float2 uv)
{
    float2 period = frac(uv * 0.5) * 2.0;
    float2 tri = 1.0 - abs(period - 1.0);
    return clamp(tri, 0.01, 0.99);
}

inline float ComputeCubemapValidity(half3 sampleCol, half3 avgA, half3 avgB)
{
    half energy = dot(sampleCol + avgA + avgB, half3(1.0, 1.0, 1.0));
    return saturate((float)energy * 200.0);
}

inline half3 SampleEnvironmentProbe(float3 rayDir, out float probeValid)
{
    const float3 diagA = float3(0.57735, 0.57735, 0.57735);
    const float3 diagB = float3(-0.57735, -0.57735, -0.57735);

#if defined(USE_MANUAL_PROBE)
    half3 col = DecodeHDR(texCUBElod(_ManualEnvironmentMap, float4(rayDir, 0.0)), _ManualEnvironmentMap_HDR);
    half3 avgA = DecodeHDR(texCUBElod(_ManualEnvironmentMap, float4(diagA, 7.0)), _ManualEnvironmentMap_HDR);
    half3 avgB = DecodeHDR(texCUBElod(_ManualEnvironmentMap, float4(diagB, 7.0)), _ManualEnvironmentMap_HDR);
    probeValid = ComputeCubemapValidity(col, avgA, avgB);
    return col;
#elif !SINGULARITY_HAS_GRABPASS
    half3 manCol = DecodeHDR(texCUBElod(_ManualEnvironmentMap, float4(rayDir, 0.0)), _ManualEnvironmentMap_HDR);
    half3 manA = DecodeHDR(texCUBElod(_ManualEnvironmentMap, float4(diagA, 7.0)), _ManualEnvironmentMap_HDR);
    half3 manB = DecodeHDR(texCUBElod(_ManualEnvironmentMap, float4(diagB, 7.0)), _ManualEnvironmentMap_HDR);
    float manValid = ComputeCubemapValidity(manCol, manA, manB);
    if (manValid > 0.01)
    {
        probeValid = manValid;
        return manCol;
    }

    half3 specCol = DecodeHDR(UNITY_SAMPLE_TEXCUBE_LOD(unity_SpecCube0, rayDir, 0.0), unity_SpecCube0_HDR);
    half3 specA = DecodeHDR(UNITY_SAMPLE_TEXCUBE_LOD(unity_SpecCube0, diagA, 7.0), unity_SpecCube0_HDR);
    half3 specB = DecodeHDR(UNITY_SAMPLE_TEXCUBE_LOD(unity_SpecCube0, diagB, 7.0), unity_SpecCube0_HDR);
    probeValid = ComputeCubemapValidity(specCol, specA, specB);
    return specCol;
#else
    half3 col = DecodeHDR(UNITY_SAMPLE_TEXCUBE_LOD(unity_SpecCube0, rayDir, 0.0), unity_SpecCube0_HDR);
    half3 avgA = DecodeHDR(UNITY_SAMPLE_TEXCUBE_LOD(unity_SpecCube0, diagA, 7.0), unity_SpecCube0_HDR);
    half3 avgB = DecodeHDR(UNITY_SAMPLE_TEXCUBE_LOD(unity_SpecCube0, diagB, 7.0), unity_SpecCube0_HDR);
    probeValid = ComputeCubemapValidity(col, avgA, avgB);
    return col;
#endif
}

struct LensingSampleInput
{
    float3 eyePos;
    float3 rayDir;
    float3 lensedRay;
    float distToCenter;
    float meshRadius;
    float grabFade;
};

inline half3 SampleUniverseA(LensingSampleInput ctx)
{
    float probeValid = 1.0;
    half3 probeCol = SampleEnvironmentProbe(ctx.lensedRay, probeValid);
    half3 col = probeCol;

#if SINGULARITY_HAS_GRABPASS
    float projDist = max((ctx.distToCenter <= ctx.meshRadius) ? (ctx.meshRadius * 4.0) : ctx.distToCenter, 0.25);
    float3 projWorld = ctx.eyePos + ctx.lensedRay * projDist;
    float4 clipPos = UnityWorldToClipPos(projWorld);
    float4 grabProj = ComputeGrabScreenPos(clipPos);
    float2 grabUV = grabProj.xy / max(abs(clipPos.w), 1e-4);

    // Smooth C-infinity stereographic-mirrored GrabPass fallback when the scene ReflectionProbe is unbaked/black
    if (probeValid < 0.999)
    {
        float2 clipXY = grabProj.xy - clipPos.w * 0.5;
        float wFloor = projDist * 0.42;
        float safeW = 0.5 * (clipPos.w + sqrt(clipPos.w * clipPos.w + wFloor * wFloor)) + wFloor * 0.12;
        float2 stereoUV = (clipXY / max(safeW, 1e-3)) + 0.5;
        half3 mirrorGrabCol = UNITY_SAMPLE_SCREENSPACE_TEXTURE(_DarkRelativityGrab, MirrorGrabUV(stereoUV)).rgb;
        probeCol = lerp(mirrorGrabCol, probeCol, (half)probeValid);
    }

    col = probeCol;
    if (ctx.grabFade > 0.001)
    {
        float rayShift = saturate(length(ctx.lensedRay - ctx.rayDir) * 3.0);
        float effBorder = clamp(_ScreenBorderBlendWidth * rayShift, 0.002, 0.48);
        float grabBlend = ComputeScreenGrabBlend(grabUV, clipPos.w, effBorder) * lerp(1.0, ctx.grabFade, rayShift);
        if (grabBlend > 0.001)
        {
            half3 grabCol = UNITY_SAMPLE_SCREENSPACE_TEXTURE(_DarkRelativityGrab, saturate(grabUV)).rgb;
            col = lerp(probeCol, grabCol, (half)grabBlend);
        }
    }
#else
    if (probeValid < 0.999)
    {
        half3 shFallback = max(ShadeSH9(float4(ctx.lensedRay, 1.0)), half3(0.0, 0.0, 0.0));
        col = lerp(shFallback, probeCol, (half)probeValid);
    }
#endif

    return SamplePairedSingularity(
        col, ctx.eyePos, ctx.lensedRay,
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

inline half3 CompositeInteriorAccretionDisk(half3 bgCol, float3 eyePos, float3 lensedRay, float weight)
{
    if (weight <= 0.001 || _DiskOuterRadius <= 0.01)
    {
        return bgCol;
    }

    float3 eyeObj = mul(unity_WorldToObject, float4(eyePos, 1.0)).xyz;
    float3 dirObj = normalize(mul((float3x3)unity_WorldToObject, lensedRay));
    float diskOuter = max(_DiskOuterRadius, 0.25);

    // Intersect lensed ray with flared equatorial accretion disk (y = 0) in BlackHole local space
    float horizLen = max(length(dirObj.xz), 1e-4);
    float tMidCyl = clamp(0.45 * diskOuter / horizLen, 0.08, 4.0);
    float tHit = (eyeObj.y * dirObj.y < -1e-6) ? clamp(-eyeObj.y / dirObj.y, 0.05, 4.0) : tMidCyl;

    float3 pHit = eyeObj + dirObj * tHit;
    float rHit = length(pHit.xz);
    if (rHit > diskOuter)
    {
        return bgCol;
    }

    float hSlab = 0.018 + 0.038 * saturate(rHit / diskOuter);
    float slabMask = exp(-(pHit.y * pHit.y) / max(hSlab * hSlab, 1e-5));
    if (slabMask <= 0.002)
    {
        return bgCol;
    }

    float2 centered = -pHit.xz / (2.0 * diskOuter);
    float rigidAngle = frac(_Time.y * _DiskRotationSpeed * 0.02) * DR_TWO_PI;
    float sA = sin(rigidAngle);
    float cA = cos(rigidAngle);
    float2 sampleUV = float2(centered.x * cA + centered.y * sA, -centered.x * sA + centered.y * cA) + 0.5;

    half4 diskTex = tex2Dlod(_AccretionDiskTex, float4(sampleUV, 0.0, 0.0));
    half alpha = saturate(diskTex.a * (half)(slabMask * weight));
    return lerp(bgCol, diskTex.rgb * (half)1.15, alpha);
}

#endif // SINGULARITY_SAMPLING_INCLUDED
