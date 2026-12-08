using System.IO;
using UnityEditor;
using UnityEngine;

namespace DarkRelativity
{
    public static class GeodesicLutBaker
    {
        public static string GetDefaultLutAssetPath(Shader shader, MetricType metric)
        {
            string shaderPath = (shader != null) ? AssetDatabase.GetAssetPath(shader) : string.Empty;
            string shaderDir = string.IsNullOrEmpty(shaderPath)
                ? "Packages/is.pig.dark-relativity/Shaders"
                : Path.GetDirectoryName(shaderPath);

            string filename = (metric == MetricType.BlackHole_Schwarzschild)
                ? "BlackHoleGeodesicLUT.png"
                : "WormholeGeodesicLUT.png";

            return Path.Combine(shaderDir ?? "Assets", "LUTs", filename).Replace('\\', '/');
        }

        public static Texture2D BakeAndAssign(Material targetMat, LutBakeSettings settings, bool showProgress = true)
        {
            Shader shader = (targetMat != null) ? targetMat.shader : Shader.Find("DarkRelativity/Singularity");
            string assetPath = GetDefaultLutAssetPath(shader, settings.Metric);
            Texture2D loaded = BakeToAssetPath(assetPath, settings, showProgress);

            if (loaded != null && targetMat != null && targetMat.HasProperty("_GeodesicLUT"))
            {
                targetMat.SetTexture("_GeodesicLUT", loaded);
                targetMat.SetFloat("_LUTMaxDistance", settings.MaxDistance);
                EditorUtility.SetDirty(targetMat);
            }

            return loaded;
        }

        public static Texture2D BakeToAssetPath(string assetPath, LutBakeSettings settings, bool showProgress)
        {
            int res = settings.Resolution;
            Texture2D lut = new Texture2D(res, res, TextureFormat.RGBA32, false, true)
            {
                filterMode = FilterMode.Point,
                wrapMode = TextureWrapMode.Clamp
            };

            Color32[] pixels = EvaluateLutGrid(settings, showProgress);
            lut.SetPixels32(pixels);
            lut.Apply(false, false);

            byte[] pngBytes = lut.EncodeToPNG();
            Object.DestroyImmediate(lut);
            if (showProgress)
            {
                EditorUtility.ClearProgressBar();
            }

            WriteAndConfigureImporter(assetPath, pngBytes);
            Texture2D imported = AssetDatabase.LoadAssetAtPath<Texture2D>(assetPath);
            Debug.Log($"[DarkRelativity] Baked 16-bit packed Geodesic LUT ({res}x{res}, maxDist={settings.MaxDistance}) -> {assetPath}");
            return imported;
        }

        private static Color32[] EvaluateLutGrid(LutBakeSettings settings, bool showProgress)
        {
            int res = settings.Resolution;
            Color32[] pixels = new Color32[res * res];
            float invDenom = 1.0f / Mathf.Max(res - 1, 1);

            for (int y = 0; y < res; y++)
            {
                float theta0 = (y * invDenom) * Mathf.PI;
                if (showProgress && (y % 16 == 0))
                {
                    EditorUtility.DisplayProgressBar("Baking Geodesic LUT", $"Integrating row {y}/{res}", y / (float)res);
                }

                for (int x = 0; x < res; x++)
                {
                    float u = x * invDenom;
                    float r0 = Mathf.Lerp(LutBakeSettings.ThroatRadius * 1.001f, settings.MaxDistance, u * u);
                    Vector2 sample = GeodesicIntegrator.EvaluateLutSample(settings, r0, theta0);
                    int q16 = Mathf.Clamp(Mathf.RoundToInt(sample.x * 65535.0f), 0, 65535);
                    byte hi = (byte)(q16 >> 8);
                    byte lo = (byte)(q16 & 0xFF);
                    byte uni = (byte)Mathf.Clamp(Mathf.RoundToInt(sample.y * 255.0f), 0, 255);
                    pixels[y * res + x] = new Color32(hi, uni, lo, 255);
                }
            }

            return pixels;
        }

        private static void WriteAndConfigureImporter(string assetPath, byte[] pngBytes)
        {
            string dir = Path.GetDirectoryName(assetPath);
            if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
            {
                Directory.CreateDirectory(dir);
            }

            File.WriteAllBytes(assetPath, pngBytes);
            AssetDatabase.ImportAsset(assetPath, ImportAssetOptions.ForceSynchronousImport);

            TextureImporter importer = AssetImporter.GetAtPath(assetPath) as TextureImporter;
            if (importer == null)
            {
                return;
            }

            importer.textureType = TextureImporterType.Default;
            importer.sRGBTexture = false;
            importer.mipmapEnabled = false;
            importer.alphaSource = TextureImporterAlphaSource.FromInput;
            importer.alphaIsTransparency = false;
            importer.npotScale = TextureImporterNPOTScale.None;
            importer.textureCompression = TextureImporterCompression.Uncompressed;
            importer.wrapMode = TextureWrapMode.Clamp;
            importer.filterMode = FilterMode.Point;
            importer.maxTextureSize = 4096;

            ConfigurePlatformRgba32(importer, "DefaultTexturePlatform");
            ConfigurePlatformRgba32(importer, "Standalone");
            ConfigurePlatformRgba32(importer, "Android");
            importer.SaveAndReimport();
        }

        private static void ConfigurePlatformRgba32(TextureImporter importer, string platformName)
        {
            TextureImporterPlatformSettings ps = importer.GetPlatformTextureSettings(platformName);
            ps.overridden = (platformName != "DefaultTexturePlatform");
            ps.maxTextureSize = 4096;
            ps.textureCompression = TextureImporterCompression.Uncompressed;
            ps.format = TextureImporterFormat.RGBA32;
            importer.SetPlatformTextureSettings(ps);
        }

        // Batchmode CLI entrypoint to bake both canonical package LUTs at 1024x1024 (maxDist = 100 Rs)
        public static void BakeDefaultPackageLuts()
        {
            Shader s = Shader.Find("DarkRelativity/Singularity");
            LutBakeSettings bhCfg = new LutBakeSettings(MetricType.BlackHole_Schwarzschild, 512, 100f, 12000, 0.004f);
            LutBakeSettings whCfg = new LutBakeSettings(MetricType.Wormhole_Ellis, 512, 100f, 12000, 0.004f);

            BakeToAssetPath(GetDefaultLutAssetPath(s, MetricType.BlackHole_Schwarzschild), bhCfg, showProgress: false);
            BakeToAssetPath(GetDefaultLutAssetPath(s, MetricType.Wormhole_Ellis), whCfg, showProgress: false);
            AssetDatabase.SaveAssets();
        }
    }
}
