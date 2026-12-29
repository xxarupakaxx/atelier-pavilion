import { defineConfig } from "vite";
import wgslVitePlugin from "@vgpu/wgsl/loader-vite";

export default defineConfig({
  plugins: [wgslVitePlugin({ minify: true })],
  server: {
    host: "127.0.0.1",
    port: 5178,
    strictPort: true,
  },
  preview: {
    host: "127.0.0.1",
    port: 4178,
    strictPort: true,
  },
  build: {
    target: "esnext",
    minify: "esbuild",
    sourcemap: false,
  },
});
