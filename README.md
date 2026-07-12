# Wesker — A Real-Time Sagittarius A* Simulation (Unreal Engine 5.8)

Wesker is a physically-based, real-time black hole simulation built entirely in Unreal Engine 5.8 — not a pre-rendered clip, not an offline Python script. Every frame, a custom HLSL shader solves the actual Kerr geodesic equations per-pixel to bend camera rays around a spinning black hole, live, at interactive framerates.

It's modeled after **Sagittarius A\***, the supermassive black hole at the center of our own galaxy — the one the Event Horizon Telescope actually photographed in May 2022, roughly 27,000 light-years from Earth.

## The physics, explained

A black hole doesn't pull light with a force — General Relativity says mass curves spacetime itself, and light just travels the straightest possible path through that curve. Close enough to a black hole, that curve becomes so extreme that "straight" paths loop around it entirely. There's no shortcut formula for how a given ray bends; you have to step through the curvature numerically, a tiny bit at a time. That's what this simulation does, for roughly a million pixels, every single frame:

1. **Fire a ray backwards** from the camera, out into space, for every pixel on screen.
2. **Bend it** by numerically integrating the real Kerr geodesic equations (RK4 integration, up to 300 steps per ray) — the *spinning* black hole solution Roy Kerr solved in 1963, as opposed to the simpler non-spinning case Schwarzschild solved in 1916. Real black holes spin, so this is the equation that actually describes Sgr A*.
3. **See where it lands.** If the ray grazes the disk, that pixel shows disk light. If it escapes to infinity, that pixel shows the sky. If it crosses the point of no return, that pixel is black.

Nothing about the resulting image is hand-drawn. The photon ring, the warped image of the disk's far side arcing over the top of the shadow, the asymmetric brightness across the disk — all of it emerges directly from the ray-bending math, the same way it does in the real EHT reconstructions.

### The key numbers actually computed live

- **Event horizon radius** — the true point of no return, `r+ = 1 + sqrt(1 - a²)` in units of the black hole's mass, where `a` is spin (0 = not spinning, 1 = spinning as fast as physics allows).
- **ISCO (innermost stable circular orbit)** — the closest a stable orbit can exist before matter is forced to plunge in. This is where the disk's visible inner edge actually sits, and it moves inward as spin increases — a direct, real prediction of the Kerr metric, not a stylistic choice.
- **The "g factor"** — one number per ray that folds together gravitational redshift (climbing out of the gravity well drains a photon's energy) and the relativistic Doppler effect (gas racing toward you looks brighter and bluer, gas racing away looks dimmer and redder — the same physics as an ambulance siren changing pitch as it passes). Brightness scales as g⁴; color shifts by g. This one number is doing most of the actual Einstein in the simulation.
- **Blackbody disk color** — the disk isn't painted orange. Its temperature is computed at every radius from a real accretion-disk temperature profile, hottest near the ISCO and cooling outward, and that temperature is converted to color the same way a physical blackbody radiator's color is derived (an object glowing white-hot, then orange, then red as it cools).
- **Time dilation and redshift**, read live off the HUD as the camera moves — both blow up without bound as you approach the horizon, exactly as GR predicts.

### On spin, and why we're not pretending precision we don't have

*Interstellar*'s Gargantua used a fictional, deliberately near-maximal spin (a ≈ 0.9999) because the plot needed an extreme time-dilation ratio. The real Sgr A* is different: its spin has **not** been precisely measured. Stellar-orbit studies (Fragione & Loeb, 2020/2022) and the EHT's own metric tests only place loose bounds on it — there is no confidently known number the way there is for its mass. Rather than quietly borrowing Gargantua's fictional certainty, this simulation treats spin as a live, adjustable parameter and is upfront that any single value shown is a plausible illustration, not a settled measurement — which is itself the more scientifically honest position to take.

## What's exact vs. approximated

**Exact:** Kerr geodesic ray bending via RK4 numerical integration, the combined gravitational-redshift-plus-Doppler g-factor (and its g⁴ brightness law), blackbody disk temperature-to-color conversion, event horizon and ISCO radius as real functions of spin.

**Approximated, and disclosed rather than hidden:**
- The disk is rendered as infinitely thin and smoothly continuous. The real EHT image of Sgr A* is patchy, lumpy, and visibly changes shape within minutes, because gas this close to the hole completes an orbit in roughly 30 minutes — this simulation trades that real turbulent variability for a stable, readable, cinematic disk.
- Disk turbulence is procedural noise, not modeled fluid dynamics or magnetohydrodynamics.
- Background stars are not gravitationally redshifted.
- The dust layer is stylized volumetric scattering for visual depth, not a modeled accretion-flow density field.
- Spin is a tunable artistic parameter rather than a fixed, precisely-measured value, for the honest reason explained above.
- **Hawking Radiation visualization:** Physically, Sgr A*'s Hawking temperature is an undetectable $1.5 \times 10^{-14}$ K. The shader renders a mathematically exaggerated, faint violet/blue quantum fringe localized at the event horizon edge to visually represent this quantum horizon effect.

## Interactive controls

Mass, spin, size, and dust density are all live parameters on the `BlackHoleActor`, pushed into the shader every frame — not baked-in constants. A live on-screen HUD reports distance from the horizon (in Schwarzschild radii), gravitational redshift, and time dilation relative to Earth, recalculated continuously as the camera moves.

## How to view it

This is a real-time Unreal Engine project rather than a runnable script — the linked video is the primary way to see it in motion. If you have Unreal Engine 5.8 installed, you can also open the `.uproject` file and press Play to fly through it yourself.

## Built with

Unreal Engine 5.8 · a custom Kerr-metric raymarching shader (HLSL, Custom material node) · a C++ actor for live parameter control
