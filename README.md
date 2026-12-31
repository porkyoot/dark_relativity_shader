# DarkRelativity — BlackHole & WormHole Shaders for VRChat

![DarkRelativity Hero — Schwarzschild Black Hole in Lil Starship v2](Documentation~/media/hero_blackhole.png)

[![VPM Repo](https://img.shields.io/badge/VCC%20%2F%20ALCOM-Add%20VPM%20Repo-6c5ce7?style=for-the-badge)](https://porkyoot.github.io/dark_relativity_shader/)
[![Unity 2022.3](https://img.shields.io/badge/Unity-2022.3%2B-000000?style=for-the-badge&logo=unity)](https://unity.com/)
[![VRChat SDK3](https://img.shields.io/badge/VRChat-PC%20%26%20Quest-1f8ef1?style=for-the-badge)](https://creators.vrchat.com/)
[![Latest Release](https://img.shields.io/github/v/release/porkyoot/dark_relativity_shader?style=for-the-badge&color=f39c12)](https://github.com/porkyoot/dark_relativity_shader/releases)

**Real-time General & Special Relativity shaders, 16-bit RK4 Geodesic LUT baker, relativistic Doppler-beamed accretion disks, traversable wormholes, and UdonSharp scripts for VRChat worlds and avatars.**

> Black Hole and cabin window captures were rendered live in Unity from the **Lil Starship v2** VRChat world. Wormhole and Relativistic SpaceShuttle captures were rendered from a showcase copy of the scene (`Lil Starship_DarkRelativity_Showcase.unity`) with `WormHole.prefab` and `DarkRelativity/SpecialRelativityObject` added.

---

## Live Motion Showcase

| Black Hole Orbital Lensing (Lil Starship v2) | Cabin Panoramic Window (Lil Starship v2) |
| :---: | :---: |
| ![Black Hole orbital gravitational lensing and spinning accretion disk](Documentation~/media/blackhole_orbit.gif) | ![View of the Black Hole through the Lil Starship v2 radial cabin window](Documentation~/media/starship_window.gif) |
| *Real-time RK4 geodesic lensing, photon ring corona, and Doppler-beamed plasma* | *Depth-aware foreground occlusion through the Lil Starship v2 cabin window* |

| Ellis Wormhole Flyby (Showcase Scene) | Parabolic Black Hole Slingshot (Showcase Scene) |
| :---: | :---: |
| ![Traversable Ellis Wormhole flyby parallax against the nebula](Documentation~/media/wormhole_flyby.gif) | ![SpaceShuttle on a parabolic gravitational slingshot orbit around the Black Hole showing gravitational lensing and Doppler shift](Documentation~/media/relativistic_shuttle.gif) |
| *Unobstructed Ellis throat refracting Universe B with baked reflection probe* | *Parabolic slingshot around the Black Hole with real-time gravitational lensing & Doppler shift* |

| Black Hole Interior Descent (Inside-Out) | Wormhole Throat Descent (Inside-Out) |
| :---: | :---: |
| ![Descent into the Black Hole photon sphere looking left, right, and backward out](Documentation~/media/blackhole_descent.gif) | ![Descent through the Ellis Wormhole throat into Universe B looking left, right, and backward out](Documentation~/media/wormhole_descent.gif) |
| *Diving inside the photon sphere, panning left/right, and looking 180° backward out* | *Crossing the Ellis throat into Universe B, panning left/right, and looking backward out* |

---

## Gallery

| Lil Starship v2 Cabin Window | Grazing Accretion Disk |
| :---: | :---: |
| ![Lil Starship v2 cabin looking through the intact radial window at the Black Hole](Documentation~/media/starship_window.png) | ![Low-angle grazing view across the warped relativistic accretion disk](Documentation~/media/accretion_grazing.png) |

| Ellis Wormhole Portal (Showcase) | Parabolic Slingshot & Lensing Duplication (Showcase) |
| :---: | :---: |
| ![Ellis Wormhole portal refracting Universe B against the cosmic nebula](Documentation~/media/wormhole_showcase.png) | ![SpaceShuttle on a parabolic slingshot around the Black Hole duplicated into primary and secondary Einstein-ring lensed images](Documentation~/media/relativistic_shuttle.png) |

---

## Installation

### Option 1 — VRChat Creator Companion (VCC) / ALCOM (Recommended)

1. Open the **[DarkRelativity VPM Repository Page](https://porkyoot.github.io/dark_relativity_shader/)** and click **Add to VCC / ALCOM**, or add the listing URL directly in VCC / ALCOM Settings:

   ```text
   https://porkyoot.github.io/dark_relativity_shader/index.json
   ```

2. In your VRChat project, locate **Etoile: DarkRelativity (BlackHole & WormHole Shaders)** (`is.pig.dark-relativity`) and click **Install**.

### Option 2 — `.unitypackage` Release

1. Download the latest `is.pig.dark-relativity-*.unitypackage` from [GitHub Releases](https://github.com/porkyoot/dark_relativity_shader/releases).
2. Drag and drop the `.unitypackage` into your Unity `2022.3` project (`Assets/is.pig.dark-relativity/`).

---

## Key Features

- **Schwarzschild Black Hole & Ellis Wormhole (`DarkRelativity/Singularity`)**:
  - Physically grounded **16-bit RK4 Geodesic LUT** ray deflection with analytic fallback.
  - **Depth-aware `GrabPass`** foreground occlusion (`_DarkRelativityGrab`) so nearby ships, windows, and avatars sit cleanly in front of the singularity.
  - **Photon ring corona**, multi-orbit Einstein rings, paired singularity mutual lensing, and **Single-Pass Instanced VR stereo** support.
- **Quest / Mobile Variant (`DarkRelativity/Singularity_Quest`)**:
  - Zero-`GrabPass` reflection-probe pipeline tailored for standalone Meta Quest worlds and avatars.
- **Relativistic Accretion Disk (`DarkRelativity/AccretionDisk`)**:
  - Planar front/back split lensing passes, rigid/differential rotation, and physical **Doppler beaming** (approaching blueshift / receding redshift).
- **Special Relativity & Camera Aberration**:
  - `DarkRelativity/SpecialRelativityObject` — Lorentz length contraction, **Terrell-Penrose optical rotation**, and relativistic beaming.
  - `DarkRelativity/CameraRelativity` — smooth Einstein relativistic aberration and searchlight beaming driven by `CameraRelativityEffect.cs` / `PlayerRelativityUdon.cs`.
- **Custom Editor & LUT Baker**:
  - `SingularityShaderGUI` inspector with integrated `GeodesicLutBaker` to bake custom Schwarzschild and Wormhole geodesic LUTs right inside Unity.

---

## Package Contents

| Asset / Folder | Purpose |
| :--- | :--- |
| `BlackHole.prefab` / `BlackHole_QUEST.prefab` | Drop-in Schwarzschild Black Hole with split accretion disk and lights (PC & Quest) |
| `WormHole.prefab` / `WormHole_QUEST.prefab` | Drop-in traversable Ellis Wormhole portal with destination cubemap (PC & Quest) |
| `DepthTextureEnabler.prefab` | Enables `_CameraDepthTexture` in VRChat worlds for crisp foreground occlusion |
| `Reflexion_Probes/` | Preconfigured reflection probe & avatar ring prefabs for PC and Quest |
| `Shaders/` | Singularity, Quest Singularity, AccretionDisk, SpecialRelativity, CameraRelativity, UdonSharp & Editor tools |
| `Shaders/LUTs/` | Pre-baked 16-bit `BlackHoleGeodesicLUT.png` and `WormholeGeodesicLUT.png` |
| `Materials/` & `Textures/` | Ready-to-use BlackHole, Wormhole, AccretionDisk, and SlowerSpeedOfLight materials |

---

## Quick Start in Unity

1. Drag **`BlackHole.prefab`** or **`WormHole.prefab`** into your scene and scale to fit your world.
2. Add **`DepthTextureEnabler.prefab`** to your world so Unity's camera renders `_CameraDepthTexture` for clean foreground object occlusion.
3. For **Quest** builds, swap in **`BlackHole_QUEST.prefab`** / **`WormHole_QUEST.prefab`** paired with a baked Reflection Probe from `Reflexion_Probes/`.
4. Tweak spin velocity, Doppler beaming, photon ring glow, or bake a new geodesic LUT directly from the material's custom **DarkRelativity** inspector.

---

## Automated Releases & VPM Distribution

This repository uses GitHub Actions to:

- Build and validate a deterministic **`.unitypackage`** and **VPM `.zip`** archive on every push and version tag (`v*`).
- Publish release artifacts automatically to [GitHub Releases](https://github.com/porkyoot/dark_relativity_shader/releases).
- Generate and deploy the **VCC / ALCOM VPM repository** (`index.json`, package zips, and landing page) to **GitHub Pages**.
