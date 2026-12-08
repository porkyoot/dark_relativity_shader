using UnityEngine;

namespace DarkRelativity
{
    [ExecuteAlways]
    [RequireComponent(typeof(Camera))]
    public class CameraRelativityEffect : MonoBehaviour
    {
        public Material relativityMaterial;

        [Header("Relativistic Observer Settings")]
        [Tooltip("Simulated speed of light (m/s). Lower values (4-15) let walking or running trigger strong relativistic aberration and Doppler shift.")]
        public float speedOfLight = 10.0f;

        [Tooltip("Optional player root (Transform, Rigidbody, or CharacterController). Defaults to this Camera transform.")]
        public Transform playerTransform;

        [Tooltip("Manual forward speed override (m/s) used when stationary in Edit Mode or cutscenes.")]
        public float manualPlayerSpeed = 0.0f;

        [Range(0.0f, 1.0f)]
        [Tooltip("Controls relativistic searchlight brightness boosting.")]
        public float beamingIntensity = 0.65f;

        private Camera cachedCamera;
        private Transform cachedTarget;
        private Rigidbody cachedRigidbody;
        private CharacterController cachedController;
        private Vector3 lastPosition;
        private Vector3 calculatedVelocity;

        private void OnEnable()
        {
            cachedCamera = GetComponent<Camera>();
            RefreshTargetComponents();
        }

        private void RefreshTargetComponents()
        {
            Transform target = (playerTransform != null) ? playerTransform : transform;
            if (cachedTarget == target)
            {
                return;
            }

            cachedTarget = target;
            cachedRigidbody = (playerTransform != null) ? playerTransform.GetComponent<Rigidbody>() : null;
            cachedController = (playerTransform != null) ? playerTransform.GetComponent<CharacterController>() : null;
            lastPosition = target.position;
            calculatedVelocity = Vector3.zero;
        }

        private Vector3 ResolveObserverVelocity()
        {
            RefreshTargetComponents();

            if (cachedRigidbody != null)
            {
                lastPosition = cachedTarget.position;
                return cachedRigidbody.velocity;
            }

            if (cachedController != null)
            {
                lastPosition = cachedTarget.position;
                return cachedController.velocity;
            }

            float dt = Time.deltaTime;
            if (dt > 0.0001f)
            {
                Vector3 currentPos = cachedTarget.position;
                calculatedVelocity = (currentPos - lastPosition) / dt;
                lastPosition = currentPos;
            }

            return calculatedVelocity;
        }

        private void OnRenderImage(RenderTexture source, RenderTexture destination)
        {
            if (relativityMaterial == null)
            {
                Graphics.Blit(source, destination);
                return;
            }

            Vector3 velocity = ResolveObserverVelocity();
            float measuredForward = Vector3.Dot(velocity, transform.forward);
            float forwardSpeed = (Mathf.Abs(manualPlayerSpeed) > 0.0001f) ? manualPlayerSpeed : measuredForward;

            relativityMaterial.SetFloat("_PlayerSpeed", forwardSpeed);
            relativityMaterial.SetFloat("_SpeedOfLight", Mathf.Max(speedOfLight, 0.001f));
            relativityMaterial.SetFloat("_BeamingIntensity", beamingIntensity);
            if (cachedCamera != null)
            {
                relativityMaterial.SetFloat("_CameraFOV", cachedCamera.fieldOfView);
            }

            Graphics.Blit(source, destination, relativityMaterial);
        }
    }
}
