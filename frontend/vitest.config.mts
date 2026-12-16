import { defineConfig } from "vitest/config";
import react from "@vitejs/plugin-react";
import path from "node:path";

export default defineConfig({
  plugins: [react()],
  resolve: { alias: { "@": path.resolve(__dirname, "src") } },
  test: {
    environment: "jsdom",
    globals: true,
    setupFiles: ["./tests/unit/setup.ts"],
    include: ["tests/unit/**/*.test.{ts,tsx}"],
    coverage: {
      provider: "v8",
      // Whole application, pages included; only the generated OpenAPI types are left out.
      include: ["src/**"],
      exclude: ["src/lib/api-schema.d.ts"],
      reporter: ["text", "json-summary"],
      thresholds: { lines: 80, statements: 80, branches: 80, functions: 80 },
    },
  },
});
