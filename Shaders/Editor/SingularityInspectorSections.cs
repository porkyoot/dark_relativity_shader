using UnityEditor;
using UnityEngine;

namespace DarkRelativity
{
    internal static class SingularityInspectorSections
    {
        public static void ApplyMetricKeywords(Material mat, MetricType metric)
        {
            mat.SetFloat("_AnalyticMetric", (float)metric);
            if (metric == MetricType.BlackHole_Schwarzschild)
            {
                mat.EnableKeyword("_ANALYTICMETRIC_BLACKHOLE");
                mat.DisableKeyword("_ANALYTICMETRIC_WORMHOLE");
            }
            else
            {
                mat.DisableKeyword("_ANALYTICMETRIC_BLACKHOLE");
                mat.EnableKeyword("_ANALYTICMETRIC_WORMHOLE");
            }

            EditorUtility.SetDirty(mat);
        }

        public static void DrawQuickPresets(Material mat, ref MetricType metric)
        {
            EditorGUILayout.LabelField("Quick Relativistic Presets", EditorStyles.miniBoldLabel);
            EditorGUILayout.BeginHorizontal();
            if (GUILayout.Button("Gargantua (Kerr 0.8c)"))
            {
                metric = MetricType.BlackHole_Schwarzschild;
                ApplyBlackHolePreset(mat, spinFraction: 0.80f, fringeGlow: 3.2f, beaming: 0.85f);
            }
            if (GUILayout.Button("Schwarzschild (Static)"))
            {
                metric = MetricType.BlackHole_Schwarzschild;
                ApplyBlackHolePreset(mat, spinFraction: 0.0f, fringeGlow: 1.8f, beaming: 0.0f);
            }
            EditorGUILayout.EndHorizontal();

            EditorGUILayout.BeginHorizontal();
            if (GUILayout.Button("Ellis Wormhole (Exact GR)"))
            {
                metric = MetricType.Wormhole_Ellis;
                ApplyWormholePreset(mat, dilationShift: 0.15f, fovScale: 1.0f);
            }
            if (GUILayout.Button("Time-Dilated Portal"))
            {
                metric = MetricType.Wormhole_Ellis;
                ApplyWormholePreset(mat, dilationShift: 1.15f, fovScale: 0.90f);
            }
            EditorGUILayout.EndHorizontal();
        }

        private static void ApplyBlackHolePreset(Material mat, float spinFraction, float fringeGlow, float beaming)
        {
            Undo.RecordObject(mat, "Apply Black Hole Preset");
            ApplyMetricKeywords(mat, MetricType.BlackHole_Schwarzschild);
            float c = Mathf.Max(mat.GetFloat("_SpeedOfLight"), 1.0f);
            mat.SetFloat("_DistortionStrength", 1.0f);
            mat.SetFloat("_RotationVelocity", spinFraction * c);
            mat.SetFloat("_BeamingIntensity", beaming);
            mat.SetFloat("_FringeWidth", 0.12f);
            mat.SetFloat("_FringeStrength", fringeGlow);
            AutoAssignDefaultLut(mat, MetricType.BlackHole_Schwarzschild);
        }

        private static void ApplyWormholePreset(Material mat, float dilationShift, float fovScale)
        {
            Undo.RecordObject(mat, "Apply Wormhole Preset");
            ApplyMetricKeywords(mat, MetricType.Wormhole_Ellis);
            mat.SetFloat("_RealRadius", 0.15f);
            mat.SetFloat("_DistortionStrength", 1.0f);
            mat.SetFloat("_InnerRefraction", fovScale);
            mat.SetFloat("_EdgeBlendWidth", 0.025f);
            mat.SetFloat("_TimeDilationShift", dilationShift);
            mat.SetFloat("_WormholeDepth", 2.5f);
            mat.SetFloat("_BeamingIntensity", 0.45f);
            AutoAssignDefaultLut(mat, MetricType.Wormhole_Ellis);
        }

        public static void AutoAssignDefaultLut(Material mat, MetricType metric)
        {
            string path = GeodesicLutBaker.GetDefaultLutAssetPath(mat.shader, metric);
            Texture2D tex = AssetDatabase.LoadAssetAtPath<Texture2D>(path);
            if (tex != null)
            {
                mat.SetTexture("_GeodesicLUT", tex);
                mat.SetFloat("_UseGeodesicLUT", 1.0f);
                mat.EnableKeyword("USE_GEODESIC_LUT");
                EditorUtility.SetDirty(mat);
            }
        }

        public static void DrawPhysicsReadoutCard(Material mat, MetricType metric)
        {
            float realRad = mat.GetFloat("_RealRadius");
            float pct = Mathf.Clamp01(realRad / 0.5f) * 100f;

            EditorGUILayout.BeginVertical(EditorStyles.helpBox);
            if (metric == MetricType.BlackHole_Schwarzschild)
            {
                float c = Mathf.Max(mat.GetFloat("_SpeedOfLight"), 0.001f);
                float spin = Mathf.Clamp(mat.GetFloat("_RotationVelocity") / c, -0.99f, 0.99f);
                float shadowPct = Mathf.Min(pct * 2.598f, 100f);
                EditorGUILayout.LabelField("Live General Relativity Readout", EditorStyles.miniBoldLabel);
                EditorGUILayout.LabelField($"Event Horizon (Rs): {pct:F1}% of sphere  |  Photon Sphere: {pct * 1.5f:F1}%  |  Shadow: {shadowPct:F1}%", EditorStyles.miniLabel);
                EditorGUILayout.LabelField($"Dimensionless Kerr Spin (a/M): {spin:+0.00;-0.00;0.00} c", EditorStyles.miniLabel);
            }
            else
            {
                float depth = mat.GetFloat("_WormholeDepth");
                EditorGUILayout.LabelField("Live Ellis-Bronnikov Wormhole Readout", EditorStyles.miniBoldLabel);
                EditorGUILayout.LabelField($"Throat Radius (b0): {pct:F1}% of sphere  |  Critical Photon Sphere at r = b0", EditorStyles.miniLabel);
                EditorGUILayout.LabelField($"Interior Proper-Distance Scale: {depth:F2}x (C-infinity smooth throat traversal)", EditorStyles.miniLabel);
            }
            EditorGUILayout.EndVertical();
        }

        private readonly struct PairedTargetData
        {
            public readonly Vector4 Position;
            public readonly float Radius;
            public readonly float Type;

            public PairedTargetData(Vector4 position, float radius, float type)
            {
                Position = position;
                Radius = radius;
                Type = type;
            }
        }

        public static void SyncPairedSingularityFromScene(Material targetMat)
        {
            Undo.RecordObject(targetMat, "Sync Paired Singularity");
            Renderer[] renderers = Object.FindObjectsOfType<Renderer>();
            foreach (Renderer r in renderers)
            {
                if (TryExtractSingularityTarget(r, targetMat, out PairedTargetData target))
                {
                    targetMat.SetVector("_OtherSingularityPos", target.Position);
                    targetMat.SetFloat("_OtherSingularityRadius", target.Radius);
                    targetMat.SetFloat("_OtherSingularityType", target.Type);
                    EditorUtility.SetDirty(targetMat);
                    return;
                }
            }

            ClearPairedSingularity(targetMat);
        }

        private static bool TryExtractSingularityTarget(Renderer r, Material selfMat, out PairedTargetData target)
        {
            target = default;
            if (r == null || !r.gameObject.activeInHierarchy)
            {
                return false;
            }

            Material m = r.sharedMaterial;
            if (m == null || m == selfMat || m.shader == null || !m.shader.name.Contains("DarkRelativity/Singularity"))
            {
                return false;
            }

            Transform t = r.transform;
            Vector3 s = t.lossyScale;
            float minScale = Mathf.Min(Mathf.Abs(s.x), Mathf.Min(Mathf.Abs(s.y), Mathf.Abs(s.z)));
            float realRad = m.HasProperty("_RealRadius") ? m.GetFloat("_RealRadius") : 0.15f;
            bool isBh = m.IsKeywordEnabled("_ANALYTICMETRIC_BLACKHOLE") || (m.GetFloat("_AnalyticMetric") < 0.5f);

            float type = isBh ? 1.0f : 2.0f;
            float radius = minScale * realRad * (isBh ? 2.598076f : 1.0f);
            target = new PairedTargetData(t.position, radius, type);
            return true;
        }

        public static void ClearPairedSingularity(Material targetMat)
        {
            Undo.RecordObject(targetMat, "Clear Paired Singularity");
            targetMat.SetVector("_OtherSingularityPos", Vector4.zero);
            targetMat.SetFloat("_OtherSingularityRadius", 0f);
            targetMat.SetFloat("_OtherSingularityType", 0f);
            EditorUtility.SetDirty(targetMat);
        }
    }
}
