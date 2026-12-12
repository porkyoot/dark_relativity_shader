#ifndef SINGULARITY_DEPTH_INCLUDED
#define SINGULARITY_DEPTH_INCLUDED

#include "UnityCG.cginc"

// Scene depth (Texture2DArray under Single-Pass Instanced). VRChat only renders it when the
// world has a realtime shadow-casting directional light, so presence is detected at runtime.
UNITY_DECLARE_DEPTH_TEXTURE(_CameraDepthTexture);
float4 _CameraDepthTexture_TexelSize;

inline bool HasSceneDepth()
{
    return _CameraDepthTexture_TexelSize.z > 16.0;
}

// 1 = the GrabPass pixel lies behind the singularity front (valid lensed background),
// 0 = foreground occluder (avatar, cabin) that light cannot reach the eye from around the hole.
inline float ComputeForegroundRejection(float4 clipPos, float centerEyeDepth, float coreRadius)
{
    // Own screen UV: GrabPass and depth texture follow different Y-flip conventions
    float4 screenPos = ComputeScreenPos(clipPos);
    float2 depthUV = screenPos.xy / max(abs(clipPos.w), 1e-4);
    float sceneEye = LinearEyeDepth(SAMPLE_DEPTH_TEXTURE(_CameraDepthTexture, depthUV));
    float soft = max(coreRadius * 0.5, 0.05);
    return saturate((sceneEye - (centerEyeDepth - coreRadius)) / soft);
}

#endif // SINGULARITY_DEPTH_INCLUDED
