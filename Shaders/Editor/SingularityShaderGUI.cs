using UnityEditor;
using UnityEngine;

namespace DarkRelativity
{
    public class SingularityShaderGUI : ShaderGUI
    {
        private bool showBakerFoldout;
        private bool showPairingFoldout;

        public override void OnGUI(MaterialEditor materialEditor, MaterialProperty[] props)
        {
            Material targetMat = materialEditor.target as Material;
            if (targetMat == null)
            {
                return;
            }

            MetricType metric = DrawHeaderAndMetricSelector(targetMat, props);
            SingularityInspectorSections.DrawPhysicsReadoutCard(targetMat, metric);
            DrawValidationWarnings(targetMat, metric);

            DrawCoreLensingSection(materialEditor, props);
            DrawMetricSpecificSection(materialEditor, props, metric);
            DrawEnvironmentSection(materialEditor, props, targetMat);
            DrawGeodesicLutSection(materialEditor, props, targetMat, metric);
            DrawPairedSingularitySection(materialEditor, props, targetMat);
        }

        private static MetricType DrawHeaderAndMetricSelector(Material targetMat, MaterialProperty[] props)
        {
            MaterialProperty analyticMetric = FindProperty("_AnalyticMetric", props);
            MetricType metric = (MetricType)Mathf.RoundToInt(analyticMetric.floatValue);

            SingularityInspectorSections.DrawQuickPresets(targetMat, ref metric);
            EditorGUILayout.Space(4);

            EditorGUI.BeginChangeCheck();
            metric = (MetricType)EditorGUILayout.EnumPopup(
                new GUIContent("Singularity Metric", "Schwarzschild/Kerr Black Hole or traversable Ellis-Bronnikov Wormhole."),
                metric);
            if (EditorGUI.EndChangeCheck())
            {
                analyticMetric.floatValue = (float)metric;
                SingularityInspectorSections.ApplyMetricKeywords(targetMat, metric);
                SingularityInspectorSections.AutoAssignDefaultLut(targetMat, metric);
            }

            return metric;
        }

        private static void DrawValidationWarnings(Material targetMat, MetricType metric)
        {
            bool isQuest = targetMat.shader != null && targetMat.shader.name.Contains("Quest");
            if (isQuest && targetMat.GetTexture("_ManualEnvironmentMap") == null)
            {
                EditorGUILayout.HelpBox(
                    "Quest Mode: GrabPass is disabled on mobile VR for framerate. Assign a baked Reflection Probe cubemap to 'Environment Cubemap (Universe A)'.",
                    MessageType.Warning);
            }

            if (metric == MetricType.Wormhole_Ellis && targetMat.GetTexture("_WormholeSkybox") == null)
            {
                EditorGUILayout.HelpBox(
                    "Wormhole Mode: Assign a Cubemap to 'Destination Skybox (Universe B)' to render the other side of the throat.",
                    MessageType.Info);
            }

            if (targetMat.GetFloat("_UseGeodesicLUT") > 0.5f && targetMat.GetTexture("_GeodesicLUT") == null)
            {
                EditorGUILayout.HelpBox("Ray-Traced Geodesic LUT is enabled, but no LUT texture is assigned.", MessageType.Warning);
                if (GUILayout.Button("Auto-Assign Default Baked LUT"))
                {
                    SingularityInspectorSections.AutoAssignDefaultLut(targetMat, metric);
                }
            }
        }

        private static void DrawCoreLensingSection(MaterialEditor ed, MaterialProperty[] props)
        {
            EditorGUILayout.Space(6);
            EditorGUILayout.LabelField("Geometry & Gravitational Lensing", EditorStyles.boldLabel);
            ed.ShaderProperty(FindProperty("_RealRadius", props), "Horizon / Throat Size");
            ed.ShaderProperty(FindProperty("_DistortionStrength", props), "Lensing Deflection Scale");
            ed.ShaderProperty(FindProperty("_MaxRings", props), "Max Photon Ring Orbits");
            ed.ShaderProperty(FindProperty("_OuterEdgeBlendWidth", props), "Outer Sphere Feather");

            MaterialProperty screenBlend = FindProperty("_ScreenBorderBlendWidth", props, false);
            if (screenBlend != null)
            {
                ed.ShaderProperty(screenBlend, "Screen-Edge Probe Feather");
            }
        }

        private static void DrawMetricSpecificSection(MaterialEditor ed, MaterialProperty[] props, MetricType metric)
        {
            EditorGUILayout.Space(6);
            if (metric == MetricType.BlackHole_Schwarzschild)
            {
                EditorGUILayout.LabelField("Kerr Spin & Photon Ring Corona", EditorStyles.boldLabel);
                ed.ShaderProperty(FindProperty("_SpeedOfLight", props), "Speed of Light Scale (c)");
                ed.ShaderProperty(FindProperty("_RotationVelocity", props), "Kerr Spin Velocity (<= c)");
                ed.ShaderProperty(FindProperty("_BeamingIntensity", props), "Doppler Beaming Intensity");
                ed.ShaderProperty(FindProperty("_FringeWidth", props), "Photon Ring Corona Width");
                ed.ShaderProperty(FindProperty("_FringeStrength", props), "Photon Ring Corona Glow");
                return;
            }

            EditorGUILayout.LabelField("Ellis Wormhole & Portal Interior", EditorStyles.boldLabel);
            ed.ShaderProperty(FindProperty("_WormholeSkybox", props), "Destination Skybox (Universe B)");
            ed.ShaderProperty(FindProperty("_SkyboxBrightness", props), "Destination Exposure");
            ed.ShaderProperty(FindProperty("_InnerRefraction", props), "Portal FOV Scale (1 = Exact GR)");
            ed.ShaderProperty(FindProperty("_WormholeDepth", props), "Interior Traversal Depth");
            ed.ShaderProperty(FindProperty("_EdgeBlendWidth", props), "Throat Rim Anti-Aliasing");
            ed.ShaderProperty(FindProperty("_TimeDilationShift", props), "Throat Time-Dilation Shift");
            ed.ShaderProperty(FindProperty("_BeamingIntensity", props), "Time-Dilation Beaming");
        }

        private static void DrawEnvironmentSection(MaterialEditor ed, MaterialProperty[] props, Material targetMat)
        {
            EditorGUILayout.Space(6);
            EditorGUILayout.LabelField("Environment Reflection Fallback", EditorStyles.boldLabel);
            MaterialProperty useManual = FindProperty("_UseManualProbe", props, false);
            if (useManual != null)
            {
                ed.ShaderProperty(useManual, "Override Unity Reflection Probe");
            }

            bool showCubemap = (useManual == null) || (targetMat.GetFloat("_UseManualProbe") > 0.5f);
            if (showCubemap)
            {
                ed.ShaderProperty(FindProperty("_ManualEnvironmentMap", props), "Environment Cubemap (Universe A)");
            }
        }

        private void DrawGeodesicLutSection(MaterialEditor ed, MaterialProperty[] props, Material targetMat, MetricType metric)
        {
            EditorGUILayout.Space(6);
            EditorGUILayout.LabelField("Ray-Traced Geodesic Solver", EditorStyles.boldLabel);
            MaterialProperty useLut = FindProperty("_UseGeodesicLUT", props);
            ed.ShaderProperty(useLut, "Use Ray-Traced Geodesic LUT");

            if (useLut.floatValue <= 0.5f)
            {
                ed.ShaderProperty(FindProperty("_DistortionPower", props), "Analytic Falloff Exponent");
                if (metric == MetricType.BlackHole_Schwarzschild)
                {
                    ed.ShaderProperty(FindProperty("_HorizonLensingLimit", props), "Analytic Horizon Tightness");
                }
                else
                {
                    ed.ShaderProperty(FindProperty("_InnerCurvePower", props), "Analytic Inner Ring Power");
                }
                return;
            }

            ed.ShaderProperty(FindProperty("_GeodesicLUT", props), "Baked Geodesic LUT");
            MaterialProperty lutMaxDist = FindProperty("_LUTMaxDistance", props);
            ed.ShaderProperty(lutMaxDist, "LUT Radial Extent (x Rs)");

            showBakerFoldout = EditorGUILayout.Foldout(showBakerFoldout, "Advanced RK4 Geodesic LUT Baker", true);
            if (showBakerFoldout)
            {
                DrawLutBakerBox(props, targetMat, metric, lutMaxDist.floatValue);
            }
        }

        private static void DrawLutBakerBox(MaterialProperty[] props, Material targetMat, MetricType metric, float maxDist)
        {
            MaterialProperty resProp = FindProperty("_BakerResolution", props);
            MaterialProperty stepsProp = FindProperty("_BakerMaxSteps", props);
            MaterialProperty stepSizeProp = FindProperty("_BakerStepSize", props);

            int res = Mathf.Max((int)resProp.floatValue, 256);
            int maxSteps = Mathf.Max((int)stepsProp.floatValue, 4000);
            float stepSize = (stepSizeProp.floatValue > 0f) ? stepSizeProp.floatValue : 0.004f;

            EditorGUILayout.BeginVertical(EditorStyles.helpBox);
            EditorGUI.BeginChangeCheck();
            res = EditorGUILayout.IntPopup("LUT Resolution", res, new[] { "256", "512", "1024", "2048" }, new[] { 256, 512, 1024, 2048 });
            maxSteps = EditorGUILayout.IntField("RK4 Max Integration Steps", maxSteps);
            stepSize = EditorGUILayout.FloatField("RK4 Step Size (rad)", stepSize);
            if (EditorGUI.EndChangeCheck())
            {
                resProp.floatValue = res;
                stepsProp.floatValue = maxSteps;
                stepSizeProp.floatValue = stepSize;
            }

            if (GUILayout.Button("Bake & Assign 16-bit Geodesic LUT", GUILayout.Height(26)))
            {
                LutBakeSettings cfg = new LutBakeSettings(metric, res, maxDist, maxSteps, stepSize);
                GeodesicLutBaker.BakeAndAssign(targetMat, cfg);
                GUIUtility.ExitGUI();
            }
            EditorGUILayout.EndVertical();
        }

        private void DrawPairedSingularitySection(MaterialEditor ed, MaterialProperty[] props, Material targetMat)
        {
            EditorGUILayout.Space(6);
            showPairingFoldout = EditorGUILayout.Foldout(showPairingFoldout, "Paired Singularity Mutual Lensing (Optional)", true);
            if (!showPairingFoldout)
            {
                return;
            }

            EditorGUILayout.BeginVertical(EditorStyles.helpBox);
            ed.ShaderProperty(FindProperty("_OtherSingularityType", props), "Paired Singularity Type");
            ed.ShaderProperty(FindProperty("_OtherSingularityPos", props), "Paired World Position");
            ed.ShaderProperty(FindProperty("_OtherSingularityRadius", props), "Paired Apparent Radius");

            EditorGUILayout.BeginHorizontal();
            if (GUILayout.Button("Sync Paired Singularity From Scene"))
            {
                SingularityInspectorSections.SyncPairedSingularityFromScene(targetMat);
            }
            if (GUILayout.Button("Clear"))
            {
                SingularityInspectorSections.ClearPairedSingularity(targetMat);
            }
            EditorGUILayout.EndHorizontal();
            EditorGUILayout.EndVertical();
        }
    }
}
