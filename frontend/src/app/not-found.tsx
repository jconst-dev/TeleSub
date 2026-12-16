"use client";

import { Box, Button, Typography } from "@mui/material";
import Link from "next/link";

export default function NotFound() {
  return (
    <Box component="main" sx={{ minHeight: "100vh", display: "grid", placeItems: "center", textAlign: "center", p: 2 }}>
      <Box>
        <Typography variant="h1" component="h1" sx={{ mb: 1 }}>Página não encontrada</Typography>
        <Typography color="text.secondary" sx={{ mb: 3 }}>O endereço acessado não existe.</Typography>
        <Button component={Link} href="/" variant="contained">Voltar ao início</Button>
      </Box>
    </Box>
  );
}
