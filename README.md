# YOSHIKI ATELIER PAVILION

Non-scrolling, first-person WebGPU digital art pavilion built with `vgpu@0.7.1`, `@vgpu/wgsl@0.7.1`, `@vgpu/wgsl-std@0.7.1`, Vite, and TypeScript — zero external 3D models, zero images, zero CDNs.

## Spaces
- **MAIN HALL**: Pure WGSL 3D SDF futuristic alabaster museum atrium with skylight caustics, planar marble reflections, WASD/drag look, and 4 live exhibition portals.
- **ZONE 01 — `DIVE TO BLUE`**: Seamless deep-ocean LED tunnel with pure WGSL 3D SDF raymarched green sea turtles (`Chelonia mydas`), animated wing-like front flippers, volumetric god-rays, projected underwater caustics, and 32,768 Compute Shader plankton/bubble particles.
- **ZONE 02 — `32K SURGE`**: Voronoi 3D glass shatter entry directly into a playable 32,768-particle WebGPU Compute vortex & crystalline light-core action arena.
- **ZONE 03 — `AFTERGLOW`**: Panoramic twilight horizon theater with volumetric rays, liquid ocean reflection, and optical click shockwaves.
- **ZONE 04 — `LIGHT ROOM`**: Zero-mesh pure WGSL SDF furniture ensemble with horizontal drag `RAW AR` vs `VGPU RELIGHT · 2550K` comparison and `L` key Day/Night switching.

## Local Development
```sh
pnpm install
pnpm dev
# Open http://127.0.0.1:5178/
```

## Verification
```sh
pnpm run check:wgsl
pnpm run build
pnpm run verify:node
```
