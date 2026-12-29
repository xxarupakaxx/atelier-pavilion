export type ZoneId = "hall" | "ocean" | "surge" | "afterglow" | "lightroom";

export type ExhibitId = Exclude<ZoneId, "hall">;

export interface PortalZoneSpec {
  readonly index: number;
  readonly id: ExhibitId;
  readonly code: string;
  readonly title: string;
  readonly subtitle: string;
  readonly hint: string;
  readonly accent: string;
  // Must match portal_center() & portal_yaw() in src/shaders/zone-hall.wgsl
  readonly worldPos: readonly [number, number, number];
  readonly yaw: number;
  readonly halfWidth: number;
  readonly halfHeight: number;
}

export const PORTAL_ZONES: readonly PortalZoneSpec[] = [
  {
    index: 0,
    id: "ocean",
    code: "01",
    title: "DIVE TO BLUE",
    subtitle: "Deep-Sea Turtles · 32K",
    hint: "CLICK TURTLE FOR CAUSTIC RIPPLE",
    accent: "#22d3ee",
    worldPos: [-3.12, 1.56, -2.02],
    yaw: 0.42,
    halfWidth: 0.78,
    halfHeight: 1.24,
  },
  {
    index: 1,
    id: "surge",
    code: "02",
    title: "32K SURGE",
    subtitle: "Glass Shatter · GPU Game",
    hint: "MOVE TO VORTEX · CLICK / SPACE TO PULSE",
    accent: "#38bdf8",
    worldPos: [-1.06, 1.56, -3.12],
    yaw: 0.12,
    halfWidth: 0.78,
    halfHeight: 1.24,
  },
  {
    index: 2,
    id: "afterglow",
    code: "03",
    title: "AFTERGLOW",
    subtitle: "Twilight Panorama",
    hint: "CLICK SKY OR OCEAN FOR OPTICAL WAVE",
    accent: "#f59e0b",
    worldPos: [1.06, 1.56, -3.12],
    yaw: -0.12,
    halfWidth: 0.78,
    halfHeight: 1.24,
  },
  {
    index: 3,
    id: "lightroom",
    code: "04",
    title: "LIGHT ROOM",
    subtitle: "WebAR SDF Relighting",
    hint: "DRAG DIVIDER TO COMPARE · PRESS L FOR DAY/2550K",
    accent: "#fb923c",
    worldPos: [3.12, 1.56, -2.02],
    yaw: -0.42,
    halfWidth: 0.78,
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
