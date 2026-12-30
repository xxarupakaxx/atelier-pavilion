export type ZoneId = "prism" | "hall" | "ocean" | "surge" | "afterglow" | "lightroom" | "chronicle";

export type ExhibitId = Exclude<ZoneId, "hall">;

export type ChronicleMode = 0 | 1 | 2; // 0 = 360° Monitor Theater, 1 = Rail Coaster, 2 = Cylinder Dive

export interface ChronicleModeSpec {
  readonly mode: ChronicleMode;
  readonly code: string;
  readonly label: string;
  readonly shortLabel: string;
}

export const CHRONICLE_MODES: readonly ChronicleModeSpec[] = [
  { mode: 0, code: "01", label: "360° THEATER", shortLabel: "360°" },
  { mode: 1, code: "02", label: "RAIL COASTER", shortLabel: "RAIL" },
  { mode: 2, code: "03", label: "CYLINDER DIVE", shortLabel: "DIVE" },
] as const;

export const CHRONICLE_ERAS: readonly string[] = [
  "2020 · TOKYO TECH / traP",
  "2022 · ISUCON 12 FINALIST",
  "2024 · ex-DeNA",
  "NOW · LAYERX",
  "LAB · WEBGPU × AI",
] as const;

export interface PortalZoneSpec {
  readonly index: number;
  readonly id: ExhibitId;
  readonly code: string;
  readonly title: string;
  readonly subtitle: string;
  readonly hint: string;
  readonly accent: string;
  // Must match PORTAL_POS & PORTAL_CS in src/shaders/zone-hall.wgsl
  readonly worldPos: readonly [number, number, number];
  readonly yaw: number;
  readonly halfWidth: number;
  readonly halfHeight: number;
}

export const PORTAL_ZONES: readonly PortalZoneSpec[] = [
  {
    index: 0,
    id: "prism",
    code: "00",
    title: "PRISM ARUPAKA",
    subtitle: "RGB Light Sculpture",
    hint: "DRAG OR ←→↑↓ TO ALIGN RGB LAYERS",
    accent: "#a3e635",
    worldPos: [-4.95, 1.65, -2.02],
    yaw: -0.44,
    halfWidth: 0.70,
    halfHeight: 1.24,
  },
  {
    index: 1,
    id: "ocean",
    code: "01",
    title: "DIVE TO BLUE",
    subtitle: "Ocean Ecosystem · 32K",
    hint: "↑↓←→ SWIM · DRAG LOOK · CLICK FOR RIPPLE",
    accent: "#22d3ee",
    worldPos: [-3.12, 1.65, -3.52],
    yaw: -0.26,
    halfWidth: 0.70,
    halfHeight: 1.24,
  },
  {
    index: 2,
    id: "surge",
    code: "02",
    title: "32K SURGE",
    subtitle: "Glass Shatter · GPU Game",
    hint: "MOVE TO VORTEX · CLICK / SPACE TO PULSE",
    accent: "#38bdf8",
    worldPos: [-1.08, 1.65, -4.25],
    yaw: -0.09,
    halfWidth: 0.70,
    halfHeight: 1.24,
  },
  {
    index: 3,
    id: "afterglow",
    code: "03",
    title: "AFTERGLOW",
    subtitle: "Twilight Panorama",
    hint: "CLICK SKY OR OCEAN FOR OPTICAL WAVE",
    accent: "#f59e0b",
    worldPos: [1.08, 1.65, -4.25],
    yaw: 0.09,
    halfWidth: 0.70,
    halfHeight: 1.24,
  },
  {
    index: 4,
    id: "lightroom",
    code: "04",
    title: "LIGHT ROOM",
    subtitle: "WebAR SDF Relighting",
    hint: "DRAG DIVIDER TO COMPARE · PRESS L FOR DAY/2550K",
    accent: "#fb923c",
    worldPos: [3.12, 1.65, -3.52],
    yaw: 0.26,
    halfWidth: 0.70,
    halfHeight: 1.24,
  },
  {
    index: 5,
    id: "chronicle",
    code: "05",
    title: "CHRONICLE",
    subtitle: "360° Theater · Coaster · Dive",
    hint: "DRAG 360° LOOK · 1 / 2 / 3 SWITCH MODE",
    accent: "#38e8ff",
    worldPos: [4.95, 1.65, -2.02],
    yaw: 0.44,
    halfWidth: 0.70,
    halfHeight: 1.24,
  },
] as const;

export const CREATOR_INFO = {
  monogram: "YOSHIKI / arupaka",
  pavilionTitle: "YOSHIKI ATELIER PAVILION",
  now: "LayerX",
  previously: "ex-DeNA",
  roots: "Tokyo Tech / traP",
  githubUrl: "https://github.com/xxarupakaxx",
  githubLabel: "github.com/xxarupakaxx",
  xUrl: "https://x.com/arupaka03254",
  xLabel: "@arupaka03254",
} as const;
