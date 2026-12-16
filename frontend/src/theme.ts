"use client";

import { createTheme } from "@mui/material/styles";
import { ptBR } from "@mui/material/locale";

// Keeps the original project's purple identity (#6C63FF), with contrast-checked text.
export const theme = createTheme(
  {
    cssVariables: true,
    palette: {
      mode: "light",
      primary: { main: "#5A52E0", light: "#6C63FF", dark: "#3F38B0", contrastText: "#FFFFFF" },
      secondary: { main: "#1F2A44" },
      // MUI's default info (#0288D1) and warning (#ED6C02) fail WCAG AA with
      // white or small text (4.0:1 and 3.0:1); these darker tones pass (>= 4.5:1).
      info: { main: "#01579B", contrastText: "#FFFFFF" },
      warning: { main: "#B45309", contrastText: "#FFFFFF" },
      background: { default: "#F6F6FB", paper: "#FFFFFF" },
    },
    shape: { borderRadius: 10 },
    typography: {
      fontFamily: "var(--font-sans), system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif",
      h1: { fontSize: "1.75rem", fontWeight: 700 },
      h2: { fontSize: "1.35rem", fontWeight: 600 },
      h3: { fontSize: "1.1rem", fontWeight: 600 },
      button: { textTransform: "none", fontWeight: 600 },
    },
    components: {
      MuiButton: { defaultProps: { disableElevation: true } },
      MuiCard: { defaultProps: { variant: "outlined" } },
      MuiPaper: { defaultProps: { elevation: 0 } },
      MuiTextField: { defaultProps: { size: "small", fullWidth: true } },
      MuiTableCell: { styleOverrides: { head: { fontWeight: 600, whiteSpace: "nowrap" } } },
    },
  },
  ptBR,
);
