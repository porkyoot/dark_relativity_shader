using UnityEngine;

namespace DarkRelativity
{
    [ExecuteAlways]
    public class RelativisticObject : MonoBehaviour
    {
        private const string ShaderName = "DarkRelativity/SpecialRelativityObject";
        private static readonly Bounds ExpandedBounds = new Bounds(Vector3.zero, Vector3.one * 10000f);

        [Tooltip("World-space direction of relativistic motion.")]
        public Vector3 velocityDirection = Vector3.forward;

        [Range(0f, 0.995f)]
        [Tooltip("Object velocity as a fraction of the speed of light (beta = v / c).")]
        public float speedFractionOfC = 0.8f;

        [Tooltip("Simulated speed of light (m/s) controlling Terrell-Penrose optical delay.")]
        public float speedOfLight = 100.0f;

        private Renderer cachedRenderer;
        private MeshFilter cachedMeshFilter;
        private Material originalMaterial;
        private Material relativisticMaterial;
        private Mesh originalMesh;
        private Bounds originalSkinnedBounds;

        private void OnEnable()
        {
            cachedRenderer = GetComponent<Renderer>();
            cachedMeshFilter = GetComponent<MeshFilter>();
            SetupMaterials();
        }

        private void OnDisable()
        {
            RestoreMaterials();
        }

        private void Update()
        {
            if (cachedRenderer == null || relativisticMaterial == null)
            {
                return;
            }

            if (originalMaterial != null)
            {
                SyncSourceTexture(originalMaterial, relativisticMaterial);
                SyncSourceColor(originalMaterial, relativisticMaterial);
            }

            ApplyMotionUniforms(relativisticMaterial);
        }

        private static string ResolveSourceTextureProperty(Material src)
        {
            if (src.HasProperty("_BaseMap")) return "_BaseMap";
            if (src.HasProperty("_MainTex")) return "_MainTex";
            return null;
        }

        private static void SyncSourceTexture(Material src, Material dst)
        {
            string texProp = ResolveSourceTextureProperty(src);
            Texture srcTex = src.mainTexture;
            if (srcTex == null && texProp != null)
            {
                srcTex = src.GetTexture(texProp);
            }

            if (srcTex == null)
            {
                return;
            }

            dst.mainTexture = srcTex;
            if (texProp != null)
            {
                dst.mainTextureScale = src.GetTextureScale(texProp);
                dst.mainTextureOffset = src.GetTextureOffset(texProp);
            }
        }

        private static void SyncSourceColor(Material src, Material dst)
        {
            if (!dst.HasProperty("_BaseColor"))
            {
                return;
            }

            if (src.HasProperty("_Color"))
            {
                dst.SetColor("_BaseColor", src.color);
            }
            else if (src.HasProperty("_BaseColor"))
            {
                dst.SetColor("_BaseColor", src.GetColor("_BaseColor"));
            }
        }

        private void ApplyMotionUniforms(Material dst)
        {
            Vector3 dir = (velocityDirection.sqrMagnitude > 1e-6f) ? velocityDirection.normalized : Vector3.forward;
            dst.SetVector("_VelocityDir", new Vector4(dir.x, dir.y, dir.z, 0f));
            dst.SetFloat("_SpeedFraction", Mathf.Clamp(speedFractionOfC, 0f, 0.995f));
            dst.SetFloat("_SpeedOfLight", Mathf.Max(speedOfLight, 0.001f));
        }

        private void ExpandBoundsForTerrellSkew()
        {
            cachedRenderer.allowOcclusionWhenDynamic = false;
            if (cachedRenderer is SkinnedMeshRenderer smr)
            {
                originalSkinnedBounds = smr.localBounds;
                smr.localBounds = ExpandedBounds;
                return;
            }

            if (cachedMeshFilter != null && cachedMeshFilter.sharedMesh != null)
            {
                originalMesh = cachedMeshFilter.sharedMesh;
                Mesh instancedMesh = cachedMeshFilter.mesh;
                instancedMesh.bounds = ExpandedBounds;
            }
        }

        private void SetupMaterials()
        {
            if (cachedRenderer == null)
            {
                return;
            }

            ExpandBoundsForTerrellSkew();

            Material[] mats = cachedRenderer.sharedMaterials;
            if (mats == null || mats.Length == 0 || mats[0] == null)
            {
                return;
            }

            if (mats[0].shader != null && mats[0].shader.name == ShaderName)
            {
                relativisticMaterial = mats[0];
                return;
            }

            Shader relativisticShader = Shader.Find(ShaderName);
            if (relativisticShader == null)
            {
                return;
            }

            originalMaterial = mats[0];
            relativisticMaterial = new Material(relativisticShader)
            {
                name = originalMaterial.name + " (Relativistic)"
            };
            cachedRenderer.sharedMaterials = new[] { relativisticMaterial };
        }

        private void RestoreMaterials()
        {
            if (cachedRenderer == null)
            {
                return;
            }

            cachedRenderer.allowOcclusionWhenDynamic = true;
            if (cachedRenderer is SkinnedMeshRenderer smr)
            {
                smr.localBounds = originalSkinnedBounds;
            }
            else if (cachedMeshFilter != null && originalMesh != null)
            {
                cachedMeshFilter.sharedMesh = originalMesh;
            }

            if (originalMaterial != null)
            {
                cachedRenderer.sharedMaterials = new[] { originalMaterial };
            }

            originalMesh = null;
            originalMaterial = null;
            relativisticMaterial = null;
        }
    }
}
