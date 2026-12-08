#ifndef SINGULARITY_PASS_INCLUDED
#define SINGULARITY_PASS_INCLUDED

#include "SingularitySampling.cginc"

inline half4 ShadeBlackHole(
    float3 eyePos,
    float3 centerToEyeDir,
    float3 rayDir,
    float distToCenter,
    float meshRadius,
    float safeMeshRadius,
    float baseRs)
{
    float3 inDir = -centerToEyeDir;
    float cosTheta = clamp(dot(rayDir, inDir), -1.0, 1.0);
    float theta = acos(cosTheta);

    float3 perpVec = rayDir - inDir * cosTheta;
    float perpLen = length(perpVec);
    float3 perp = (perpLen > 1e-5) ? (perpVec / perpLen) : float3(1.0, 0.0, 0.0);

    float kerrScale = ComputeKerrHorizonScale(rayDir, inDir, perp, GetSpinAxisWorld());
    float effRs = max(baseRs * kerrScale, 1e-4);
    float cosThetaH = ComputeBlackHoleHorizonCos(distToCenter, effRs);
    float thetaH = acos(clamp(cosThetaH, -1.0, 1.0));

    float thetaLimit = ComputeContinuousFieldLimit(distToCenter, safeMeshRadius, effRs);
    bool hasGrab = (SINGULARITY_HAS_GRABPASS != 0);
    float edgeFade = ComputeOuterMeshEdgeFade(theta, thetaH, thetaLimit, hasGrab);
    if (edgeFade <= 0.0005)
    {
        return half4(0.0, 0.0, 0.0, 0.0);
    }

    if (theta <= thetaH)
    {
        return half4(0.0, 0.0, 0.0, (half)edgeFade);
    }

    float meshDamp = ComputeGradualLensingDamping(theta, thetaH, thetaLimit);
    float deflection = 0.0;

#ifdef USE_GEODESIC_LUT
    // Outside photon sphere (r >= 1.5 Rs), query exact (r/effRs, theta).
    // Inside photon sphere & horizon (r < 1.5 Rs), map escape cone [thetaH, PI] smoothly onto [PI/2, PI] at r = 1.505 Rs.
    float rRatio = distToCenter / effRs;
    float lutTheta = (rRatio >= 1.505)
        ? theta
        : lerp(DR_HALF_PI + 0.003, DR_PI, saturate((theta - thetaH) / max(DR_PI - thetaH, 1e-4)));
    deflection = LookupLutAngle(max(rRatio, 1.505), lutTheta) * _DistortionStrength * meshDamp;
#else
    float distBase = thetaH / max(theta - thetaH * _HorizonLensingLimit, 1e-4);
    float oppositeFade = cos(theta * 0.5);
    deflection = thetaH * _DistortionStrength * pow(distBase, _DistortionPower) * oppositeFade * meshDamp;
#endif

    deflection = min(deflection, _MaxRings * DR_TWO_PI) * smoothstep(DR_PI, DR_PI - 0.04, theta);
    float thetaLensed = theta - deflection;
    float3 rayLensed = inDir * cos(thetaLensed) + perp * sin(thetaLensed);

    float grabFade = saturate((distToCenter - effRs * 1.35) / max(effRs * 0.55, 1e-4));
    LensingSampleInput sampleCtx;
    sampleCtx.eyePos = eyePos;
    sampleCtx.rayDir = rayDir;
    sampleCtx.lensedRay = rayLensed;
    sampleCtx.distToCenter = distToCenter;
    sampleCtx.meshRadius = meshRadius;
    sampleCtx.grabFade = grabFade;
    half3 col = SampleUniverseA(sampleCtx);

    float rawDoppler = ComputeBlackHoleRingDoppler(theta, thetaH, perp, inDir, distToCenter, effRs);
    float doppler = lerp(1.0, rawDoppler, meshDamp);
    col = ApplyRelativisticSpectrumShift(col, doppler, _BeamingIntensity * meshDamp);

    if (_FringeWidth > 0.0001 && _FringeStrength > 0.001)
    {
        float refAngle = min(thetaH, max(DR_PI - thetaH, 0.08));
        float fringeSpan = max(refAngle * _FringeWidth * 1.15, 0.006);
        float ringT = saturate(1.0 - (theta - thetaH) / fringeSpan);
        float photonRing = pow(ringT, 2.6) * (float)edgeFade;
        float ringBoost = clamp(pow(max(doppler, 0.25), 2.0), 0.25, 2.8);
        half3 ringTint = ApplyRelativisticSpectrumShift(half3(0.92, 0.95, 1.0), doppler, 0.65);
        col += (col * 0.45 + ringTint * 0.20) * (half)(photonRing * _FringeStrength * ringBoost * 0.40);
    }

    return half4(col, (half)edgeFade);
}

inline half4 ShadeWormhole(
    float3 eyePos,
    float3 centerToEyeDir,
    float3 rayDir,
    float distToCenter,
    float meshRadius,
    float safeMeshRadius,
    float throatRadius)
{
    float3 inDir = -centerToEyeDir;
    float cosIn = clamp(dot(rayDir, inDir), -1.0, 1.0);
    float thetaFromCenter = acos(cosIn);
    bool isInsideThroat = (distToCenter < throatRadius);
    float3 portalDir = isInsideThroat ? centerToEyeDir : inDir;

    // Exact Ellis wormhole radial metric r(l) = sqrt(b0^2 + l^2), C-infinity smooth across throat r = b0 (l = 0)
    float lInside = (throatRadius - distToCenter) * max(_WormholeDepth, 0.25);
    float rEff = isInsideThroat
        ? sqrt(throatRadius * throatRadius + lInside * lInside)
        : max(distToCenter, throatRadius);

    float cosPsi = clamp(dot(rayDir, portalDir), -1.0, 1.0);
    float psi = acos(cosPsi);
    float3 perpVec = rayDir - portalDir * cosPsi;
    float perpLen = length(perpVec);
    float3 perp = (perpLen > 1e-5) ? (perpVec / perpLen) : float3(1.0, 0.0, 0.0);

    float psiH = asin(saturate(throatRadius / max(rEff, 1e-4)));
    float thetaLimit = ComputeContinuousFieldLimit(distToCenter, safeMeshRadius, throatRadius);
    bool hasGrab = (SINGULARITY_HAS_GRABPASS != 0);
    float edgeFade = ComputeOuterMeshEdgeFade(thetaFromCenter, psiH, thetaLimit, hasGrab);
    if (edgeFade <= 0.0005)
    {
        return half4(0.0, 0.0, 0.0, 0.0);
    }

    float meshDamp = ComputeGradualLensingDamping(thetaFromCenter, psiH, thetaLimit);

    // Smoothly converge _InnerRefraction -> 1.0 at the throat (rEff -> b0) so crossing r = b0 is 100% seamless
    float throatDist01 = saturate((rEff - throatRadius) / max(throatRadius * 1.25, 1e-4));
    float effRefraction = lerp(1.0, _InnerRefraction, throatDist01);
    float maxAngle = max(_MaxRings, 0.5) * DR_TWO_PI;

    float extDeflection = 0.0;
    float transAngle = 0.0;

#ifdef USE_GEODESIC_LUT
    float rOverB0 = max(rEff / max(throatRadius, 1e-4), 1.001);
    float extQueryAngle = max(psi, psiH + 0.0025);
    float transQueryAngle = min(psi, max(psiH - 0.0025, 0.0));
    extDeflection = LookupLutAngle(rOverB0, extQueryAngle) * _DistortionStrength * meshDamp;
    transAngle = LookupLutAngle(rOverB0, transQueryAngle) * effRefraction;
#else
    float extBase = psiH / max(psi - psiH + 0.002, 1e-4);
    extDeflection = psiH * _DistortionStrength * pow(extBase, _DistortionPower) * cos(psi * 0.5) * meshDamp;

    float normPsi = saturate(psi / max(psiH, 1e-4));
    float innerBase = normPsi / max(1.0 - normPsi + 0.004, 1e-4);
    transAngle = normPsi * DR_HALF_PI * effRefraction + _InnerCurvePower * 0.25 * pow(innerBase, _DistortionPower);
#endif

    extDeflection = min(extDeflection, maxAngle);
    transAngle = min(transAngle, maxAngle);

    float psiExterior = psi - extDeflection;
    float3 rayExterior = portalDir * cos(psiExterior) + perp * sin(psiExterior);
    float3 rayPortal = portalDir * cos(transAngle) + perp * sin(transAngle);

    float blendHalf = clamp(_EdgeBlendWidth * 0.35, 0.002, 0.08);
    float portalFactor = 1.0 - smoothstep(psiH - blendHalf, psiH + blendHalf, psi);

    half3 colExterior = half3(0.0, 0.0, 0.0);
    half3 colPortal = half3(0.0, 0.0, 0.0);

    float extGrabFade = saturate((distToCenter - throatRadius * 1.05) / max(throatRadius * 0.45, 1e-4));
    if (portalFactor < 0.999)
    {
        LensingSampleInput extCtx;
        extCtx.eyePos = eyePos;
        extCtx.rayDir = rayDir;
        extCtx.lensedRay = rayExterior;
        extCtx.distToCenter = distToCenter;
        extCtx.meshRadius = meshRadius;
        extCtx.grabFade = extGrabFade;
        colExterior = isInsideThroat ? SampleUniverseB(rayExterior) : SampleUniverseA(extCtx);
    }
    if (portalFactor > 0.001)
    {
        // Rays crossing from Universe B back through the throat into Universe A sample the 360-degree probe cleanly (grabFade = 0)
        LensingSampleInput portalCtx;
        portalCtx.eyePos = eyePos;
        portalCtx.rayDir = rayDir;
        portalCtx.lensedRay = rayPortal;
        portalCtx.distToCenter = distToCenter;
        portalCtx.meshRadius = meshRadius;
        portalCtx.grabFade = 0.0;
        colPortal = isInsideThroat ? SampleUniverseA(portalCtx) : SampleUniverseB(rayPortal);
    }

    half3 finalRgb = lerp(colExterior, colPortal, (half)portalFactor);

    if (abs(_TimeDilationShift) > 0.001)
    {
        float rimDist = abs(psi - psiH) / max(psiH * 0.35, 0.04);
        float rimProfile = exp(-rimDist * rimDist);
        float doppler = exp(clamp(_TimeDilationShift, -2.5, 2.5) * 0.45 * rimProfile);
        finalRgb = ApplyRelativisticSpectrumShift(finalRgb, doppler, _BeamingIntensity * 0.65);
    }

    return half4(finalRgb, (half)edgeFade);
}

half4 frag(v2f i) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(i);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

    float3 eyePos = GetEyePos();
    float3 center = GetCenterWorld();
    float3 centerToEye = eyePos - center;
    float distToCenter = length(centerToEye);
    float meshRadius = GetMeshRadius();
    float safeMeshRadius = GetSafeMeshRadius();

    float3 normalWorld = normalize(i.normalWorld);
    float3 rayDir = normalize(i.worldPos - eyePos);

    if (distToCenter > meshRadius)
    {
        if (dot(normalWorld, rayDir) > 0.0) discard;
    }
    else
    {
        if (dot(normalWorld, rayDir) < 0.0) discard;
    }

    float3 centerToEyeDir = (distToCenter > 1e-4) ? (centerToEye / distToCenter) : float3(0.0, 0.0, -1.0);
    float baseRs = meshRadius * saturate(_RealRadius / 0.5);

    // Prevent a square 90-deg ReflectionProbe camera at the origin (0,0,0) from baking the black interior,
    // while keeping player / Scene View cameras fully occluded even at the exact singularity center
    bool isCubemapProbeCam = (abs(_ScreenParams.x - _ScreenParams.y) < 0.5)
        && (abs(abs(unity_CameraProjection._m00) - 1.0) < 0.01)
        && (abs(abs(unity_CameraProjection._m11) - 1.0) < 0.01);
    if (isCubemapProbeCam && distToCenter < max(baseRs * 0.08, 0.05))
    {
        discard;
    }

#if defined(_ANALYTICMETRIC_WORMHOLE)
    return ShadeWormhole(eyePos, centerToEyeDir, rayDir, distToCenter, meshRadius, safeMeshRadius, baseRs);
#else
    return ShadeBlackHole(eyePos, centerToEyeDir, rayDir, distToCenter, meshRadius, safeMeshRadius, baseRs);
#endif
}

#endif // SINGULARITY_PASS_INCLUDED
