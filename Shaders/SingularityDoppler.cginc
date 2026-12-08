#ifndef SINGULARITY_DOPPLER_INCLUDED
#define SINGULARITY_DOPPLER_INCLUDED

#include "SingularityCommon.cginc"

// Energy-preserving relativistic spectral shift with soft-knee HDR beaming protection
inline half3 ApplyRelativisticSpectrumShift(half3 rgb, float doppler, float beamingWeight)
{
    half3 col = max(rgb, half3(0.0, 0.0, 0.0));
    half lumaIn = dot(col, half3(0.2126, 0.7152, 0.0722));

    if (doppler >= 1.0)
    {
        // Blueshift: smoothly shifts long wavelengths toward cyan, sapphire, and UV-white
        half s = (half)saturate(1.0 - 1.0 / max(doppler, 1.0));
        half3 shifted = half3(
            col.r * (1.0 - 0.55 * s) + col.g * (0.10 * s),
            col.g * (1.0 - 0.18 * s) + col.r * (0.45 * s),
            col.b + col.g * (0.55 * s) + col.r * (0.35 * s)
        );
        half lumaOut = max(dot(shifted, half3(0.2126, 0.7152, 0.0722)), 1e-4);
        col = shifted * (lumaIn / lumaOut);
        col = lerp(col, half3(lumaIn, lumaIn, lumaIn * 1.08), s * s * 0.45);
    }
    else
    {
        // Redshift: shifts short wavelengths into amber and deep ruby-infrared (never muddy olive)
        half s = (half)saturate(1.0 - max(doppler, 0.0));
        half3 shifted = half3(
            col.r + col.g * (0.62 * s) + col.b * (0.38 * s),
            col.g * (1.0 - 0.68 * s) + col.b * (0.32 * s),
            col.b * (1.0 - 0.88 * s)
        );
        half lumaOut = max(dot(shifted, half3(0.2126, 0.7152, 0.0722)), 1e-4);
        col = shifted * (lumaIn / lumaOut);
    }

    // Relativistic specific intensity beaming (D^3.5) with soft-knee HDR compression
    float dClamped = clamp(doppler, 0.15, 4.0);
    float rawBeam = pow(dClamped, 3.5);
    float softBeam = (rawBeam * 1.22) / (1.0 + 0.22 * rawBeam);
    float beaming = lerp(1.0, clamp(softBeam, 0.22, 3.2), saturate(beamingWeight));
    return col * (half)beaming;
}

// Localized Kerr frame-dragging & deep-potential Doppler factor around the photon ring.
// Distant background space (theta >> theta_H) has conserved Killing energy (D -> 1.0).
inline float ComputeBlackHoleRingDoppler(
    float theta,
    float theta_H,
    float3 perpendicular,
    float3 singularityDir,
    float distToCenter,
    float worldRs)
{
    float a = GetDimensionlessSpin();
    float3 spinAxis = GetSpinAxisWorld();
    float3 rawSpin = cross(singularityDir, spinAxis);
    float sinInc = length(rawSpin);
    float3 progradeDir = (sinInc > 1e-4) ? (rawSpin / sinInc) : float3(0.0, 0.0, 0.0);

    float deltaTheta = max(theta - theta_H, 0.0);
    float ringBand = max(theta_H * 0.45, 0.035);
    float ringProximity = exp(-deltaTheta / ringBand);

    float betaRot = clamp(a * sinInc * dot(perpendicular, progradeDir) * ringProximity * 0.72, -0.78, 0.78);
    float spinDoppler = sqrt((1.0 + betaRot) / max(1.0 - betaRot, 0.01));

    // Inside the photon sphere / horizon, incoming starlight around the escape-window rim is blueshifted
    float deepWell = saturate(1.0 - distToCenter / max(worldRs * 1.5, 1e-4));
    float rimBlueshift = 1.0 + deepWell * ringProximity * 0.85;

    return spinDoppler * rimBlueshift;
}

inline half3 SamplePairedSingularity(
    half3 baseColor,
    float3 eyePos,
    float3 lensedRay,
    float4 otherPos,
    float otherRadius,
    float otherType,
    samplerCUBE wormholeSkybox,
    half4 wormholeSkyboxHDR,
    float skyboxBrightness)
{
    if (otherType <= 0.5 || otherRadius <= 0.001)
    {
        return baseColor;
    }

    float3 offset = eyePos - otherPos.xyz;
    float b = dot(offset, lensedRay);
    float c = dot(offset, offset) - otherRadius * otherRadius;
    float disc = b * b - c;
    if (disc < 0.0)
    {
        return baseColor;
    }

    float rootD = sqrt(disc);
    float t1 = -b - rootD;
    float t2 = -b + rootD;
    float t = (c < 0.0) ? 0.0 : ((t1 > 0.0) ? t1 : t2);
    if (t <= 0.0)
    {
        return baseColor;
    }

    if (otherType < 1.5)
    {
        return half3(0.0, 0.0, 0.0);
    }

    half4 otherSky = texCUBElod(wormholeSkybox, float4(lensedRay, 0.0));
    half3 decodedSky = DecodeHDR(otherSky, wormholeSkyboxHDR) * (half)skyboxBrightness;
    return (dot(decodedSky, half3(1.0, 1.0, 1.0)) > 1e-4) ? decodedSky : baseColor;
}

#endif // SINGULARITY_DOPPLER_INCLUDED
