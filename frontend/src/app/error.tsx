"use client";

import { Box, Button, Typography } from "@mui/material";

export default function GlobalError({ reset }: { error: Error; reset: () => void }) {
  return (
    <Box component="main" sx={{ minHeight: "60vh", display: "grid", placeItems: "center", textAlign: "center", p: 2 }}>
      <Box>
        <Typography variant="h1" component="h1" sx={{ mb: 1 }}>Algo deu errado</Typography>
        <Typography color="text.secondary" sx={{ mb: 3 }}>Ocorreu um erro inesperado ao exibir esta página.</Typography>
        <Button variant="contained" onClick={reset}>Tentar novamente</Button>
      </Box>
    </Box>
  );
}
