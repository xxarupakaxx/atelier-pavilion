// On-demand high-resolution Canvas2D texture atlas for Zone 05: CHRONICLE
// Strictly allocated only when CHRONICLE is precompiled or entered (0 startup cost / 0 initial VRAM).
//
// Atlas layout (logical 2048 x 2048; scaled 0.5x on compact mobile touch -> 1024 x 1024):
// - Top 75%  (y = 0..1536, v = 0.00..0.75): 4 seamless vertical cinema data-stream strips (512 x 1536 each)
//     Strip 0 (CYAN):    2020 TOKYO TECH / traP  +  Waveform/Topology  +  LAB WEBGPU / WGSL
//     Strip 1 (BLUE):    2022 ISUCON 12 FINALIST +  Flamegraph/Trace   +  NOW LAYERX AI
//     Strip 2 (AMBER):   2024 DeNA               +  Radar/Signal Matrix + 2020 GRAPHICS
//     Strip 3 (EMERALD): NOW LAYERX (Hero)       +  LAB AI AGENTS       + 2022 BENCHMARKS
// - Bottom 25% (y = 1536..2048, v = 0.75..1.00): 6 wide ultra-crisp Milestone Banners (2 cols x 3 rows, 1024 x 170 each)
//     Used directly on Pattern 2 RAIL COASTER glowing arches & Pattern 3 CYLINDER DIVE era rings!

interface BannerSpec {
  readonly era: string;
  readonly title: string;
  readonly subtitle: string;
  readonly accent: string;
  readonly accentSoft: string;
  readonly badge: string;
}

const ARCH_BANNERS: readonly BannerSpec[] = [
  {
    era: "2020",
    title: "2020 · TOKYO TECH / traP",
    subtitle: "COMPUTER SCIENCE & SYSAD · SYSTEMS INFRASTRUCTURE",
    accent: "#22d3ee",
    accentSoft: "rgba(34, 211, 238, 0.22)",
    badge: "ERA 01",
  },
  {
    era: "2022",
    title: "2022 · ISUCON 12 FINALIST",
    subtitle: "PERFORMANCE TUNING & BOTTLENECK ANALYSIS",
    accent: "#38bdf8",
    accentSoft: "rgba(56, 189, 248, 0.22)",
    badge: "ERA 02",
  },
  {
    era: "2024",
    title: "2024 · ex-DeNA",
    subtitle: "LARGE-SCALE PRODUCT ENGINEERING & RELIABILITY",
    accent: "#f59e0b",
    accentSoft: "rgba(245, 158, 11, 0.22)",
    badge: "ERA 03",
  },
  {
    era: "NOW",
    title: "NOW · LAYERX",
    subtitle: "AI-NATIVE SOFTWARE & SYSTEMS ARCHITECTURE",
    accent: "#2dd4bf",
    accentSoft: "rgba(45, 212, 191, 0.24)",
    badge: "ERA 04",
  },
  {
    era: "LAB",
    title: "LAB · WEBGPU × AI",
    subtitle: "ZERO-MESH SDF · 32K COMPUTE · AI AGENTS",
    accent: "#a3e635",
    accentSoft: "rgba(163, 230, 53, 0.22)",
    badge: "ERA 05",
  },
  {
    era: "05",
    title: "05 · CHRONICLE ARCHIVE",
    subtitle: "360° THEATER · RAIL COASTER · CYLINDER DIVE",
    accent: "#e2e8f0",
    accentSoft: "rgba(226, 232, 240, 0.16)",
    badge: "PAVILION",
  },
];

const FONT_SANS = '-apple-system, BlinkMacSystemFont, "Inter", "Segoe UI", "Helvetica Neue", Arial, sans-serif';
const FONT_MONO = 'ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace';

function drawGridBackground(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  accentRgb: string
): void {
  const grad = ctx.createLinearGradient(x, y, x, y + h);
  grad.addColorStop(0, "#030711");
  grad.addColorStop(0.5, "#060d1c");
  grad.addColorStop(1, "#030711");
  ctx.fillStyle = grad;
  ctx.fillRect(x, y, w, h);

  ctx.strokeStyle = `rgba(${accentRgb}, 0.075)`;
  ctx.lineWidth = 1;
  ctx.beginPath();
  for (let gx = x + 32; gx < x + w; gx += 32) {
    ctx.moveTo(gx, y);
    ctx.lineTo(gx, y + h);
  }
  for (let gy = y + 32; gy < y + h; gy += 32) {
    ctx.moveTo(x, gy);
    ctx.lineTo(x + w, gy);
  }
  ctx.stroke();

  // Subtle vertical border hairline
  ctx.strokeStyle = `rgba(${accentRgb}, 0.26)`;
  ctx.lineWidth = 2;
  ctx.strokeRect(x + 2, y + 2, w - 4, h - 4);
}

function drawSectionHeader(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  tag: string,
  channel: string,
  accent: string
): void {
  ctx.fillStyle = accent;
  ctx.fillRect(x + 24, y + 20, 4, 20);

  ctx.font = `700 16px ${FONT_MONO}`;
  ctx.fillStyle = accent;
  ctx.textAlign = "left";
  ctx.textBaseline = "middle";
  ctx.fillText(tag, x + 38, y + 30);

  ctx.font = `600 14px ${FONT_MONO}`;
  ctx.fillStyle = "rgba(148, 163, 184, 0.78)";
  ctx.textAlign = "right";
  ctx.fillText(channel, x + w - 24, y + 30);

  ctx.strokeStyle = "rgba(148, 163, 184, 0.24)";
  ctx.lineWidth = 1.5;
  ctx.beginPath();
  ctx.moveTo(x + 24, y + 48);
  ctx.lineTo(x + w - 24, y + 48);
  ctx.stroke();
}

function drawWaveform(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  accent: string,
  accent2: string,
  phase: number
): void {
  ctx.fillStyle = "rgba(2, 6, 16, 0.72)";
  ctx.fillRect(x, y, w, h);
  ctx.strokeStyle = "rgba(148, 163, 184, 0.22)";
  ctx.lineWidth = 1;
  ctx.strokeRect(x, y, w, h);

  // Center baseline
  ctx.strokeStyle = "rgba(148, 163, 184, 0.18)";
  ctx.beginPath();
  ctx.moveTo(x, y + h * 0.5);
  ctx.lineTo(x + w, y + h * 0.5);
  ctx.stroke();

  // Secondary harmonic envelope
  ctx.strokeStyle = accent2;
  ctx.lineWidth = 2;
  ctx.beginPath();
  for (let i = 0; i <= 80; i += 1) {
    const t = i / 80;
    const px = x + t * w;
    const env = Math.sin(t * Math.PI);
    const val =
      Math.sin(t * 16.0 + phase) * 0.45 +
      Math.cos(t * 31.0 - phase * 1.4) * 0.25 +
      Math.sin(t * 7.0 + phase * 0.5) * 0.22;
    const py = y + h * 0.5 + val * env * (h * 0.42);
    if (i === 0) ctx.moveTo(px, py);
    else ctx.lineTo(px, py);
  }
  ctx.stroke();

  // Primary luminous signal
  ctx.strokeStyle = accent;
  ctx.lineWidth = 2.8;
  ctx.beginPath();
  for (let i = 0; i <= 96; i += 1) {
    const t = i / 96;
    const px = x + t * w;
    const env = Math.pow(Math.sin(t * Math.PI), 0.75);
    const val =
      Math.sin(t * 22.0 + phase * 1.7) * 0.52 +
      Math.sin(t * 47.0 + phase * 0.6) * 0.22 +
      Math.cos(t * 11.0 - phase) * 0.24;
    const py = y + h * 0.5 + val * env * (h * 0.44);
    if (i === 0) ctx.moveTo(px, py);
    else ctx.lineTo(px, py);
  }
  ctx.stroke();
}

function drawTopologyGraph(
  ctx: CanvasRenderingContext2D,
  cx: number,
  cy: number,
  rx: number,
  ry: number,
  accent: string,
  accent2: string,
  nodeLabels: readonly string[]
): void {
  const n = nodeLabels.length;
  const pts: Array<[number, number]> = [];
  for (let i = 0; i < n; i += 1) {
    const a = (i / n) * Math.PI * 2 - Math.PI * 0.5;
    pts.push([cx + Math.cos(a) * rx, cy + Math.sin(a) * ry]);
  }

  // Concentric technical ring
  ctx.strokeStyle = "rgba(148, 163, 184, 0.22)";
  ctx.lineWidth = 1.2;
  ctx.setLineDash([4, 5]);
  ctx.beginPath();
  ctx.ellipse(cx, cy, rx, ry, 0, 0, Math.PI * 2);
  ctx.stroke();
  ctx.setLineDash([]);

  // Edges to hub & neighbors
  ctx.strokeStyle = accent2;
  ctx.lineWidth = 1.8;
  for (let i = 0; i < n; i += 1) {
    const [x1, y1] = pts[i];
    const [x2, y2] = pts[(i + 1) % n];
    ctx.beginPath();
    ctx.moveTo(x1, y1);
    ctx.lineTo(x2, y2);
    ctx.stroke();

    ctx.beginPath();
    ctx.moveTo(cx, cy);
    ctx.lineTo(x1, y1);
    ctx.stroke();
  }

  // Hub node
  ctx.fillStyle = "#06101f";
  ctx.strokeStyle = accent;
  ctx.lineWidth = 2.6;
  ctx.beginPath();
  ctx.arc(cx, cy, 16, 0, Math.PI * 2);
  ctx.fill();
  ctx.stroke();
  ctx.fillStyle = "#f8fafc";
  ctx.beginPath();
  ctx.arc(cx, cy, 5, 0, Math.PI * 2);
  ctx.fill();

  // Outer nodes + crisp labels
  ctx.font = `700 12px ${FONT_MONO}`;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  for (let i = 0; i < n; i += 1) {
    const [px, py] = pts[i];
    ctx.fillStyle = "#06101f";
    ctx.strokeStyle = accent;
    ctx.lineWidth = 2.2;
    ctx.beginPath();
    ctx.arc(px, py, 9, 0, Math.PI * 2);
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = "#e2e8f0";
    const offY = py < cy ? -20 : 20;
    ctx.fillText(nodeLabels[i], px, py + offY);
  }
}

function drawMetricRow(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  label: string,
  value: string,
  ratio: number,
  accent: string
): void {
  ctx.font = `600 14px ${FONT_MONO}`;
  ctx.fillStyle = "rgba(203, 213, 225, 0.85)";
  ctx.textAlign = "left";
  ctx.textBaseline = "alphabetic";
  ctx.fillText(label, x, y);

  ctx.font = `700 15px ${FONT_MONO}`;
  ctx.fillStyle = "#ffffff";
  ctx.textAlign = "right";
  ctx.fillText(value, x + w, y);

  ctx.fillStyle = "rgba(148, 163, 184, 0.18)";
  ctx.fillRect(x, y + 7, w, 5);
  ctx.fillStyle = accent;
  ctx.fillRect(x, y + 7, Math.max(8, w * ratio), 5);
}

function drawFlamegraph(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  accent: string,
  accentWarm: string
): void {
  ctx.fillStyle = "rgba(2, 6, 16, 0.78)";
  ctx.fillRect(x, y, w, h);
  ctx.strokeStyle = "rgba(148, 163, 184, 0.22)";
  ctx.lineWidth = 1;
  ctx.strokeRect(x, y, w, h);

  const rows: ReadonlyArray<ReadonlyArray<[number, number, string, string]>> = [
    [[0.02, 0.96, "HTTP_DISPATCH", accent]],
    [
      [0.02, 0.48, "SQL_INDEX_OPT", accent],
      [0.52, 0.44, "CACHE_PIPELINE", accentWarm],
    ],
    [
      [0.04, 0.26, "POOL_IO", "#38bdf8"],
      [0.32, 0.34, "BATCH_FETCH", accent],
      [0.68, 0.26, "SERIALIZE", accentWarm],
    ],
    [
      [0.06, 0.18, "TLS", "#2dd4bf"],
      [0.28, 0.24, "ZERO_COPY", "#38e8ff"],
      [0.56, 0.34, "MEM_REUSE", "#fbbf24"],
    ],
  ];

  const rowH = Math.floor((h - 24) / rows.length);
  ctx.font = `700 12px ${FONT_MONO}`;
  ctx.textAlign = "left";
  ctx.textBaseline = "middle";

  rows.forEach((row, rIdx) => {
    const ry = y + 12 + rIdx * rowH;
    for (const [start, span, label, color] of row) {
      const bx = x + 8 + start * (w - 16);
      const bw = span * (w - 16);
      ctx.fillStyle = color;
      ctx.globalAlpha = 0.28;
      ctx.fillRect(bx, ry, bw, rowH - 6);
      ctx.globalAlpha = 1.0;
      ctx.strokeStyle = color;
      ctx.lineWidth = 1.5;
      ctx.strokeRect(bx, ry, bw, rowH - 6);

      ctx.fillStyle = "#f8fafc";
      ctx.fillText(label, bx + 8, ry + (rowH - 6) * 0.5);
    }
  });
}

function drawHeroMilestoneBlock(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  spec: {
    tag: string;
    channel: string;
    year: string;
    headline: string;
    subline: string;
    accent: string;
    accentRgb: string;
    bullets: readonly string[];
  }
): void {
  drawSectionHeader(ctx, x, y, w, spec.tag, spec.channel, spec.accent);

  // Subtle glowing radial aura behind year headline
  const aura = ctx.createRadialGradient(x + 120, y + 118, 8, x + 120, y + 118, 210);
  aura.addColorStop(0, `rgba(${spec.accentRgb}, 0.24)`);
  aura.addColorStop(1, `rgba(${spec.accentRgb}, 0.0)`);
  ctx.fillStyle = aura;
  ctx.fillRect(x + 8, y + 52, w - 16, h - 64);

  // Large bold era year
  ctx.textAlign = "left";
  ctx.textBaseline = "top";
  ctx.font = `800 54px ${FONT_SANS}`;
  ctx.fillStyle = spec.accent;
  ctx.fillText(spec.year, x + 24, y + 66);

  // Main headline
  ctx.font = `800 34px ${FONT_SANS}`;
  ctx.fillStyle = "#ffffff";
  ctx.fillText(spec.headline, x + 24, y + 132);

  // Subline
  ctx.font = `600 17px ${FONT_MONO}`;
  ctx.fillStyle = "rgba(226, 232, 240, 0.88)";
  ctx.fillText(spec.subline, x + 24, y + 178);

  // Glowing horizontal accent divider
  const ruleGrad = ctx.createLinearGradient(x + 24, 0, x + w - 24, 0);
  ruleGrad.addColorStop(0, spec.accent);
  ruleGrad.addColorStop(0.65, `rgba(${spec.accentRgb}, 0.35)`);
  ruleGrad.addColorStop(1, "rgba(255,255,255,0)");
  ctx.fillStyle = ruleGrad;
  ctx.fillRect(x + 24, y + 210, w - 48, 2.5);

  // Crisp bullet telemetry lines
  ctx.font = `600 15px ${FONT_MONO}`;
  spec.bullets.forEach((line, idx) => {
    const ly = y + 230 + idx * 28;
    ctx.fillStyle = spec.accent;
    ctx.fillText("▸", x + 24, ly);
    ctx.fillStyle = "#e2e8f0";
    ctx.fillText(line, x + 44, ly);
  });
}

function drawStrip0(ctx: CanvasRenderingContext2D, x: number): void {
  const w = 512;
  drawGridBackground(ctx, x, 0, w, 1536, "34, 211, 238");

  // Module A (0..512): 2020 TOKYO TECH / traP
  drawHeroMilestoneBlock(ctx, x, 0, w, 512, {
    tag: "CHRONICLE // 01",
    channel: "CH-01 · ORIGIN",
    year: "2020",
    headline: "TOKYO TECH / traP",
    subline: "COMPUTER SCIENCE & SYSAD",
    accent: "#22d3ee",
    accentRgb: "34, 211, 238",
    bullets: [
      "SYSTEMS ARCHITECTURE & LINUX",
      "SYSAD INFRASTRUCTURE & NET",
      "REAL-TIME GRAPHICS & SHADERS",
    ],
  });
  drawTopologyGraph(ctx, x + 256, 404, 148, 56, "#22d3ee", "rgba(34, 211, 238, 0.42)", [
    "CS",
    "SYSAD",
    "NET",
    "GPU",
    "traP",
    "CORE",
  ]);

  // Module B (512..1024): Spectral Waveform + Matrix Telemetry
  drawSectionHeader(ctx, x, 512, w, "SIGNAL // TELEMETRY", "60-120 HZ SYNC", "#38e8ff");
  drawWaveform(ctx, x + 24, 574, w - 48, 132, "#22d3ee", "rgba(245, 158, 11, 0.62)", 0.6);

  // Equalizer spectrum bars
  const barBaseY = 824;
  const barCount = 24;
  const barW = (w - 56) / barCount;
  for (let i = 0; i < barCount; i += 1) {
    const hVal = 24 + Math.abs(Math.sin(i * 0.45 + 0.7) * Math.cos(i * 0.19)) * 78;
    ctx.fillStyle = i % 5 === 0 ? "#f59e0b" : "#22d3ee";
    ctx.globalAlpha = 0.78;
    ctx.fillRect(x + 28 + i * barW, barBaseY - hVal, barW - 4, hVal);
  }
  ctx.globalAlpha = 1.0;

  // Monospace matrix readout
  ctx.font = `600 13.5px ${FONT_MONO}`;
  ctx.textAlign = "left";
  ctx.textBaseline = "top";
  const logs0 = [
    "0x2020  INIT  // TOKYO TECH COMPUTER SCIENCE",
    "0x2021  MESH  // traP SYSAD CLUSTER ROUTING",
    "0x2022  PERF  // ISUCON 12 FINALIST PROFILE",
    "0x2024  PROD  // DeNA LARGE-SCALE SERVICES",
    "0x2026  LIVE  // LAYERX AI-NATIVE SYSTEMS",
  ];
  logs0.forEach((l, i) => {
    ctx.fillStyle = i === 4 ? "#2dd4bf" : "rgba(203, 213, 225, 0.84)";
    ctx.fillText(l, x + 24, 848 + i * 28);
  });

  // Module C (1024..1536): LAB · WEBGPU / WGSL
  drawHeroMilestoneBlock(ctx, x, 1024, w, 512, {
    tag: "RESEARCH // LAB",
    channel: "CH-01 · GPU",
    year: "LAB",
    headline: "WEBGPU / WGSL",
    subline: "ZERO-MESH SDF · 32K COMPUTE",
    accent: "#38e8ff",
    accentRgb: "56, 232, 255",
    bullets: [
      "PURE WGSL RAYMARCHING & SDF",
      "32,768 COMPUTE PARTICLE ENGINE",
      "RG11B10 HDR · LIGHT ARCHITECTURE",
    ],
  });
  drawMetricRow(ctx, x + 24, 1368, w - 48, "PRISM GPU FRAME", "1.98 MS", 0.92, "#22d3ee");
  drawMetricRow(ctx, x + 24, 1418, w - 48, "HALL THROUGHPUT", "120 FPS", 0.96, "#2dd4bf");
  drawMetricRow(ctx, x + 24, 1468, w - 48, "HDR VRAM BUDGET", "2.09 MB", 0.88, "#a3e635");
}

function drawStrip1(ctx: CanvasRenderingContext2D, x: number): void {
  const w = 512;
  drawGridBackground(ctx, x, 0, w, 1536, "56, 189, 248");

  // Module A (0..512): 2022 ISUCON 12 FINALIST
  drawHeroMilestoneBlock(ctx, x, 0, w, 512, {
    tag: "CHRONICLE // 02",
    channel: "CH-02 · BENCHMARK",
    year: "2022",
    headline: "ISUCON 12 FINALIST",
    subline: "PERFORMANCE TUNING & ANALYSIS",
    accent: "#38bdf8",
    accentRgb: "56, 189, 248",
    bullets: [
      "BOTTLENECK PROFILING & TRACE",
      "SQL QUERY & INDEX OPTIMIZATION",
      "HIGH-THROUGHPUT CONCURRENCY",
    ],
  });
  drawMetricRow(ctx, x + 24, 344, w - 48, "THROUGHPUT GAIN", "×14.6", 0.94, "#38bdf8");
  drawMetricRow(ctx, x + 24, 396, w - 48, "P99 LATENCY DROP", "4.2 MS", 0.89, "#22d3ee");
  drawMetricRow(ctx, x + 24, 448, w - 48, "CACHE EFFICIENCY", "98.4%", 0.97, "#f59e0b");

  // Module B (512..1024): Profiler Flamegraph & Trace
  drawSectionHeader(ctx, x, 512, w, "PROFILER // FLAMEGRAPH", "HOT-PATH TRACE", "#38bdf8");
  drawFlamegraph(ctx, x + 24, 574, w - 48, 210, "#38bdf8", "#f59e0b");

  // Ascending throughput curve
  drawWaveform(ctx, x + 24, 804, w - 48, 126, "#38bdf8", "rgba(45, 212, 191, 0.72)", 2.1);
  ctx.font = `700 13.5px ${FONT_MONO}`;
  ctx.fillStyle = "#bae6fd";
  ctx.textAlign = "left";
  ctx.textBaseline = "top";
  ctx.fillText("SYS.TRACE // ZERO-CONTENTION PIPELINE VERIFIED", x + 24, 952);
  ctx.fillStyle = "rgba(148, 163, 184, 0.85)";
  ctx.fillText("METRIC    // DB CPU 94% -> 18% · QPS PEAK LOCKED", x + 24, 978);

  // Module C (1024..1536): NOW · LAYERX
  drawHeroMilestoneBlock(ctx, x, 1024, w, 512, {
    tag: "CHRONICLE // 04",
    channel: "CH-02 · CURRENT",
    year: "NOW",
    headline: "LAYERX",
    subline: "AI-NATIVE SOFTWARE & SYSTEMS",
    accent: "#2dd4bf",
    accentRgb: "45, 212, 191",
    bullets: [
      "AGENTIC WORKFLOW ARCHITECTURE",
      "PRODUCTION AI SYSTEMS & UX",
      "HIGH-VELOCITY PRODUCT DELIVERY",
    ],
  });
  drawTopologyGraph(ctx, x + 256, 1424, 152, 54, "#2dd4bf", "rgba(45, 212, 191, 0.44)", [
    "AGENT",
    "LLM",
    "TOOL",
    "EVAL",
    "UI",
    "PROD",
  ]);
}

function drawStrip2(ctx: CanvasRenderingContext2D, x: number): void {
  const w = 512;
  drawGridBackground(ctx, x, 0, w, 1536, "245, 158, 11");

  // Module A (0..512): 2024 DeNA
  drawHeroMilestoneBlock(ctx, x, 0, w, 512, {
    tag: "CHRONICLE // 03",
    channel: "CH-03 · SCALE",
    year: "2024",
    headline: "DeNA",
    subline: "LARGE-SCALE PRODUCT ENGINEERING",
    accent: "#f59e0b",
    accentRgb: "245, 158, 11",
    bullets: [
      "HIGH-CONCURRENCY BACKEND & WEB",
      "PRODUCTION RELIABILITY AT SCALE",
      "END-TO-END PRODUCT ARCHITECTURE",
    ],
  });
  drawTopologyGraph(ctx, x + 256, 404, 148, 56, "#f59e0b", "rgba(245, 158, 11, 0.42)", [
    "EDGE",
    "API",
    "AUTH",
    "DATA",
    "OBS",
    "WEB",
  ]);

  // Module B (512..1024): Orbital Radar + Signal Matrix
  drawSectionHeader(ctx, x, 512, w, "RADAR // SPATIAL MATRIX", "360° SYNC", "#fbbf24");
  const rcx = x + 150;
  const rcy = 720;
  for (let ring = 1; ring <= 4; ring += 1) {
    ctx.strokeStyle = ring === 4 ? "rgba(245, 158, 11, 0.55)" : "rgba(56, 232, 255, 0.25)";
    ctx.lineWidth = ring === 4 ? 2 : 1.2;
    ctx.beginPath();
    ctx.arc(rcx, rcy, ring * 26, 0, Math.PI * 2);
    ctx.stroke();
  }
  ctx.strokeStyle = "rgba(245, 158, 11, 0.45)";
  ctx.lineWidth = 1.5;
  ctx.beginPath();
  ctx.moveTo(rcx - 114, rcy);
  ctx.lineTo(rcx + 114, rcy);
  ctx.moveTo(rcx, rcy - 114);
  ctx.lineTo(rcx, rcy + 114);
  ctx.stroke();

  // Radar sweep wedge
  ctx.fillStyle = "rgba(245, 158, 11, 0.22)";
  ctx.beginPath();
  ctx.moveTo(rcx, rcy);
  ctx.arc(rcx, rcy, 104, -0.85, -0.15);
  ctx.closePath();
  ctx.fill();

  // Right-side telemetry panel next to radar
  ctx.textAlign = "left";
  ctx.textBaseline = "top";
  ctx.font = `700 13px ${FONT_MONO}`;
  const radarMetrics = [
    ["ORBIT", "360.0 DEG", "#f59e0b"],
    ["ZONES", "00 .. 05", "#38e8ff"],
    ["PARTICLES", "32,768", "#2dd4bf"],
    ["SHADER", "WGSL 100%", "#f8fafc"],
    ["LATENCY", "< 2.5 MS", "#a3e635"],
  ] as const;
  radarMetrics.forEach(([k, v, c], idx) => {
    const my = 616 + idx * 42;
    ctx.fillStyle = "rgba(148, 163, 184, 0.78)";
    ctx.fillText(k, x + 292, my);
    ctx.fillStyle = c;
    ctx.font = `700 16px ${FONT_MONO}`;
    ctx.fillText(v, x + 292, my + 16);
    ctx.font = `700 13px ${FONT_MONO}`;
  });

  drawWaveform(ctx, x + 24, 862, w - 48, 126, "#f59e0b", "rgba(34, 211, 238, 0.65)", 4.2);

  // Module C (1024..1536): LAB · AI AGENTS & ARCHITECTURE
  drawHeroMilestoneBlock(ctx, x, 1024, w, 512, {
    tag: "SYSTEMS // DESIGN",
    channel: "CH-03 · ARCH",
    year: "2026",
    headline: "SPATIAL PAVILION",
    subline: "LIGHT ARCHITECTURE & COMPUTE",
    accent: "#fb923c",
    accentRgb: "251, 146, 60",
    bullets: [
      "ANALYTICAL 360° CYLINDER RAYCAST",
      "6-PORTAL WALKABLE ROTUNDA HALL",
      "ZERO FLOATING CHROME INTERFACE",
    ],
  });
  drawMetricRow(ctx, x + 24, 1368, w - 48, "OPTICAL ALIGN", "RGB 9-LAYER", 0.98, "#a3e635");
  drawMetricRow(ctx, x + 24, 1418, w - 48, "RELIGHTING", "SDF 2550K", 0.91, "#fb923c");
  drawMetricRow(ctx, x + 24, 1468, w - 48, "CHRONICLE", "3 MODES", 1.0, "#38e8ff");
}

function drawStrip3(ctx: CanvasRenderingContext2D, x: number): void {
  const w = 512;
  drawGridBackground(ctx, x, 0, w, 1536, "45, 212, 191");

  // Module A (0..512): NOW · LAYERX HERO
  drawHeroMilestoneBlock(ctx, x, 0, w, 512, {
    tag: "CHRONICLE // LIVE",
    channel: "CH-04 · ACTIVE",
    year: "NOW",
    headline: "LAYERX",
    subline: "AI-NATIVE SOFTWARE & SYSTEMS",
    accent: "#2dd4bf",
    accentRgb: "45, 212, 191",
    bullets: [
      "BUILDING AI-NATIVE PRODUCTS",
      "ORCHESTRATING AUTONOMOUS AGENTS",
      "CRAFTING FAST HUMAN-AI INTERFACES",
    ],
  });

  // 4-stage pipeline boxes
  const stages = ["PERCEIVE", "PLAN", "BUILD", "SHIP"];
  const sw = 104;
  stages.forEach((st, idx) => {
    const sx = x + 24 + idx * (sw + 16);
    const sy = 356;
    ctx.fillStyle = "rgba(45, 212, 191, 0.14)";
    ctx.fillRect(sx, sy, sw, 52);
    ctx.strokeStyle = "#2dd4bf";
    ctx.lineWidth = 1.8;
    ctx.strokeRect(sx, sy, sw, 52);
    ctx.font = `700 13px ${FONT_MONO}`;
    ctx.fillStyle = "#f8fafc";
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    ctx.fillText(st, sx + sw * 0.5, sy + 26);

    if (idx < stages.length - 1) {
      ctx.strokeStyle = "#38e8ff";
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.moveTo(sx + sw + 2, sy + 26);
      ctx.lineTo(sx + sw + 14, sy + 26);
      ctx.stroke();
    }
  });
  drawMetricRow(ctx, x + 24, 444, w - 48, "SYSTEM VELOCITY", "CONTINUOUS", 0.96, "#2dd4bf");

  // Module B (512..1024): LAB · WEBGPU / WGSL / AI AGENTS
  drawHeroMilestoneBlock(ctx, x, 512, w, 512, {
    tag: "EXPERIMENTS // LAB",
    channel: "CH-04 · RESEARCH",
    year: "LAB",
    headline: "WEBGPU × AI AGENTS",
    subline: "ZERO-MESH SDF · 32K · LIGHT ART",
    accent: "#a3e635",
    accentRgb: "163, 230, 53",
    bullets: [
      "INTERACTIVE OPTICAL SCULPTURES",
      "PROCEDURAL SHADER ARCHITECTURE",
      "MULTI-AGENT ENGINEERING WORKFLOWS",
    ],
  });
  drawWaveform(ctx, x + 24, 856, w - 48, 128, "#a3e635", "rgba(56, 232, 255, 0.72)", 5.1);

  // Module C (1024..1536): Timeline Matrix Overview
  drawSectionHeader(ctx, x, 1024, w, "ARCHIVE // TIMELINE", "2020 -> NOW", "#38e8ff");
  const timeline = [
    ["2020", "TOKYO TECH / traP", "CS & SysAd", "#22d3ee"],
    ["2022", "ISUCON 12 FINALIST", "Performance Tuning", "#38bdf8"],
    ["2024", "DeNA", "Large-Scale Product", "#f59e0b"],
    ["NOW ", "LAYERX", "AI-Native Systems", "#2dd4bf"],
    ["LAB ", "WEBGPU / AI AGENTS", "32K Compute & SDF", "#a3e635"],
  ] as const;

  timeline.forEach(([yr, org, role, col], idx) => {
    const ty = 1102 + idx * 80;
    // Vertical spine
    ctx.strokeStyle = "rgba(148, 163, 184, 0.35)";
    ctx.lineWidth = 2;
    if (idx < timeline.length - 1) {
      ctx.beginPath();
      ctx.moveTo(x + 42, ty + 16);
      ctx.lineTo(x + 42, ty + 84);
      ctx.stroke();
    }
    ctx.fillStyle = col;
    ctx.beginPath();
    ctx.arc(x + 42, ty + 14, 7, 0, Math.PI * 2);
    ctx.fill();

    ctx.textAlign = "left";
    ctx.textBaseline = "top";
    ctx.font = `800 20px ${FONT_MONO}`;
    ctx.fillStyle = col;
    ctx.fillText(yr, x + 66, ty + 2);

    ctx.font = `800 22px ${FONT_SANS}`;
    ctx.fillStyle = "#ffffff";
    ctx.fillText(org, x + 138, ty + 1);

    ctx.font = `600 14px ${FONT_MONO}`;
    ctx.fillStyle = "rgba(203, 213, 225, 0.78)";
    ctx.fillText(role, x + 138, ty + 30);
  });
}

function drawArchBanners(ctx: CanvasRenderingContext2D): void {
  const startY = 1536;
  const colW = 1024;
  const rowH = 170;

  ARCH_BANNERS.forEach((b, idx) => {
    const col = idx % 2;
    const row = Math.floor(idx / 2);
    const bx = col * colW;
    const by = startY + row * rowH;

    // Deep obsidian translucent backing with luminous edge rules
    const bg = ctx.createLinearGradient(bx, by, bx + colW, by);
    bg.addColorStop(0, "#030814");
    bg.addColorStop(0.5, "#081426");
    bg.addColorStop(1, "#030814");
    ctx.fillStyle = bg;
    ctx.fillRect(bx, by, colW, rowH);

    // Subtle radial center glow
    const glow = ctx.createRadialGradient(
      bx + colW * 0.5,
      by + rowH * 0.5,
      10,
      bx + colW * 0.5,
      by + rowH * 0.5,
      colW * 0.48
    );
    glow.addColorStop(0, b.accentSoft);
    glow.addColorStop(1, "rgba(0,0,0,0)");
    ctx.fillStyle = glow;
    ctx.fillRect(bx, by, colW, rowH);

    // Top & bottom glowing architectural hairlines
    ctx.fillStyle = b.accent;
    ctx.fillRect(bx + 28, by + 10, colW - 56, 3.5);
    ctx.fillRect(bx + 28, by + rowH - 14, colW - 56, 3.5);

    // Side precision brackets
    ctx.strokeStyle = b.accent;
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.moveTo(bx + 28, by + 10);
    ctx.lineTo(bx + 28, by + rowH - 10);
    ctx.moveTo(bx + colW - 28, by + 10);
    ctx.lineTo(bx + colW - 28, by + rowH - 10);
    ctx.stroke();

    // Small era index on left/right wings
    ctx.font = `700 18px ${FONT_MONO}`;
    ctx.fillStyle = b.accent;
    ctx.textAlign = "left";
    ctx.textBaseline = "middle";
    ctx.fillText(b.badge, bx + 48, by + rowH * 0.5);
    ctx.textAlign = "right";
    ctx.fillText(b.badge, bx + colW - 48, by + rowH * 0.5);

    // Razor-sharp centered hero title
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    ctx.font = `800 54px ${FONT_SANS}`;
    ctx.fillStyle = "#ffffff";
    ctx.fillText(b.title, bx + colW * 0.5, by + 72);

    // Crisp tracked subtitle
    ctx.font = `600 20px ${FONT_MONO}`;
    ctx.fillStyle = b.accent;
    ctx.fillText(b.subtitle, bx + colW * 0.5, by + 124);
  });
}

export interface ChronicleAtlasResult {
  readonly width: number;
  readonly height: number;
  readonly rgba: Uint8Array<ArrayBuffer>;
}

/**
 * Generates the high-resolution Chronicle texture atlas on demand using an offscreen Canvas2D.
 * Returns tightly-packed RGBA8 pixel bytes ready for `queue.writeTexture`.
 */
export function buildChronicleAtlas(compact: boolean): ChronicleAtlasResult {
  const size = compact ? 1024 : 2048;
  const scale = size / 2048;

  const canvas = document.createElement("canvas");
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (!ctx) {
    return { width: size, height: size, rgba: new Uint8Array(size * size * 4) };
  }

  ctx.save();
  ctx.scale(scale, scale);
  ctx.fillStyle = "#030711";
  ctx.fillRect(0, 0, 2048, 2048);

  drawStrip0(ctx, 0);
  drawStrip1(ctx, 512);
  drawStrip2(ctx, 1024);
  drawStrip3(ctx, 1536);
  drawArchBanners(ctx);
  ctx.restore();

  const img = ctx.getImageData(0, 0, size, size);
  const rgba = new Uint8Array(img.data.buffer.slice(0));
  return { width: size, height: size, rgba };
}
