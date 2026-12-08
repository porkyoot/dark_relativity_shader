using UnityEngine;

namespace DarkRelativity
{
    public enum MetricType
    {
        BlackHole_Schwarzschild = 0,
        Wormhole_Ellis = 1
    }

    public readonly struct LutBakeSettings
    {
        public const float LutMaxAngle = 32.0f;
        public const float ThroatRadius = 1.0f;

        public readonly MetricType Metric;
        public readonly int Resolution;
        public readonly float MaxDistance;
        public readonly int MaxSteps;
        public readonly float StepSize;

        public LutBakeSettings(MetricType metric, int resolution, float maxDistance, int maxSteps, float stepSize)
        {
            Metric = metric;
            Resolution = Mathf.Clamp(resolution, 64, 4096);
            MaxDistance = Mathf.Max(maxDistance, 2.0f);
            MaxSteps = Mathf.Clamp(maxSteps, 500, 100000);
            StepSize = Mathf.Clamp(stepSize, 0.0005f, 0.05f);
        }
    }

    public static class GeodesicIntegrator
    {
        public static Vector2 EvaluateLutSample(LutBakeSettings settings, float r0, float theta0)
        {
            Vector2 raw = (settings.Metric == MetricType.BlackHole_Schwarzschild)
                ? IntegrateSchwarzschild(r0, theta0, settings)
                : IntegrateEllisWormhole(r0, theta0, settings);

            float normalizedAngle = Mathf.Clamp01(Mathf.Max(0f, raw.x) / LutBakeSettings.LutMaxAngle);
            return new Vector2(normalizedAngle, raw.y);
        }

        private static float GetAsymptoticCorrection(float impactParam, float rFinal)
        {
            return Mathf.Asin(Mathf.Clamp01(impactParam / Mathf.Max(rFinal, 1e-4f)));
        }

        // 4th-order Runge-Kutta integration of Schwarzschild null geodesic d^2u/dphi^2 + u = (3/2) Rs u^2
        private static Vector2 IntegrateSchwarzschild(float r0, float theta0, LutBakeSettings cfg)
        {
            float rs = LutBakeSettings.ThroatRadius;
            float sinTheta = Mathf.Sin(theta0);
            if (sinTheta < 1e-4f)
            {
                return (Mathf.Cos(theta0) > 0f) ? new Vector2(0f, 0.0f) : new Vector2(0f, 0.5f);
            }

            float u = 1.0f / r0;
            float metricFactor = Mathf.Sqrt(Mathf.Max(0f, 1.0f - rs * u));
            float v = u * (Mathf.Cos(theta0) / sinTheta) * metricFactor;
            float b = (r0 * sinTheta) / Mathf.Max(metricFactor, 1e-4f);

            float dphi = cfg.StepSize;
            float totalPhi = 0f;
            float uEscape = 1.0f / cfg.MaxDistance;
            float uHorizon = 1.0f / rs;

            for (int i = 0; i < cfg.MaxSteps; i++)
            {
                StepSchwarzschildRk4(ref u, ref v, rs, dphi);
                totalPhi += dphi;

                if (float.IsNaN(u) || u >= uHorizon)
                {
                    float capturedNet = Mathf.Max(0f, totalPhi - (Mathf.PI - theta0));
                    return new Vector2(capturedNet, 0.0f);
                }

                if (u <= uEscape)
                {
                    totalPhi += GetAsymptoticCorrection(b, 1.0f / Mathf.Max(u, 1e-6f));
                    float netDeflection = Mathf.Max(0f, totalPhi - (Mathf.PI - theta0));
                    return new Vector2(netDeflection, 0.5f);
                }
            }

            return new Vector2(Mathf.Max(0f, totalPhi - (Mathf.PI - theta0)), 0.0f);
        }

        private static void StepSchwarzschildRk4(ref float u, ref float v, float rs, float h)
        {
            float k1U = v;
            float k1V = 1.5f * rs * u * u - u;

            float u2 = u + 0.5f * h * k1U;
            float k2U = v + 0.5f * h * k1V;
            float k2V = 1.5f * rs * u2 * u2 - u2;

            float u3 = u + 0.5f * h * k2U;
            float k3U = v + 0.5f * h * k2V;
            float k3V = 1.5f * rs * u3 * u3 - u3;

            float u4 = u + h * k3U;
            float k4U = v + h * k3V;
            float k4V = 1.5f * rs * u4 * u4 - u4;

            u += (h / 6.0f) * (k1U + 2.0f * k2U + 2.0f * k3U + k4U);
            v += (h / 6.0f) * (k1V + 2.0f * k2V + 2.0f * k3V + k4V);
        }

        private struct EllisState
        {
            public float L;
            public float Vl;
            public float Phi;
        }

        // 4th-order Runge-Kutta integration of Ellis-Bronnikov wormhole null geodesic ds^2 = -dt^2 + dl^2 + (b0^2 + l^2) dOmega^2
        private static Vector2 IntegrateEllisWormhole(float r0, float theta0, LutBakeSettings cfg)
        {
            float b0 = LutBakeSettings.ThroatRadius;
            float b = r0 * Mathf.Sin(theta0);
            if (b < 1e-4f)
            {
                return (Mathf.Cos(theta0) > 0f) ? new Vector2(0f, 1.0f) : new Vector2(0f, 0.5f);
            }

            EllisState state = new EllisState
            {
                L = Mathf.Sqrt(Mathf.Max(0f, r0 * r0 - b0 * b0)),
                Vl = -Mathf.Cos(theta0),
                Phi = 0f
            };
            float h = cfg.StepSize;
            float b0Sq = b0 * b0;
            Vector3 constants = new Vector3(b0Sq, b * b, b);

            for (int i = 0; i < cfg.MaxSteps; i++)
            {
                float hAdapt = h * (1.0f + 0.35f * Mathf.Abs(state.L));
                StepEllisRk4(ref state, constants, hAdapt);

                if (state.L > cfg.MaxDistance)
                {
                    float rFinal = Mathf.Sqrt(b0Sq + state.L * state.L);
                    float total = state.Phi + GetAsymptoticCorrection(b, rFinal);
                    return new Vector2(Mathf.Max(0f, total - (Mathf.PI - theta0)), 0.5f);
                }

                if (state.L < -cfg.MaxDistance)
                {
                    float rFinal = Mathf.Sqrt(b0Sq + state.L * state.L);
                    float total = state.Phi + GetAsymptoticCorrection(b, rFinal);
                    return new Vector2(Mathf.Max(0f, total), 1.0f);
                }
            }

            float fallbackAngle = (state.L >= 0f)
                ? Mathf.Max(0f, state.Phi - (Mathf.PI - theta0))
                : Mathf.Max(0f, state.Phi);
            return new Vector2(fallbackAngle, (state.L >= 0f) ? 0.5f : 1.0f);
        }

        // constants = (b0^2, b^2, b)
        private static void StepEllisRk4(ref EllisState s, Vector3 constants, float h)
        {
            float b0Sq = constants.x;
            float bSq = constants.y;
            float b = constants.z;

            float rSq1 = b0Sq + s.L * s.L;
            float k1L = s.Vl;
            float k1V = (s.L * bSq) / (rSq1 * rSq1);
            float k1P = b / rSq1;

            float l2 = s.L + 0.5f * h * k1L;
            float rSq2 = b0Sq + l2 * l2;
            float k2L = s.Vl + 0.5f * h * k1V;
            float k2V = (l2 * bSq) / (rSq2 * rSq2);
            float k2P = b / rSq2;

            float l3 = s.L + 0.5f * h * k2L;
            float rSq3 = b0Sq + l3 * l3;
            float k3L = s.Vl + 0.5f * h * k2V;
            float k3V = (l3 * bSq) / (rSq3 * rSq3);
            float k3P = b / rSq3;

            float l4 = s.L + h * k3L;
            float rSq4 = b0Sq + l4 * l4;
            float k4L = s.Vl + h * k3V;
            float k4V = (l4 * bSq) / (rSq4 * rSq4);
            float k4P = b / rSq4;

            s.L += (h / 6.0f) * (k1L + 2.0f * k2L + 2.0f * k3L + k4L);
            s.Vl += (h / 6.0f) * (k1V + 2.0f * k2V + 2.0f * k3V + k4V);
            s.Phi += (h / 6.0f) * (k1P + 2.0f * k2P + 2.0f * k3P + k4P);
        }
    }
}
