"use client";

import Download from "@mui/icons-material/Download";
import { Button, Card, CardContent, Stack, TextField } from "@mui/material";
import { useState } from "react";
import { AsyncState, ErrorAlert, PageHeader } from "@/components/Common";
import { SummaryView } from "@/components/SummaryView";
import { download } from "@/lib/api";
import { useResource } from "@/lib/useResource";
import type { Summary } from "@/lib/types";

function monthStart(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-01`;
}
function today(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

export default function ReportsPage() {
  const [from, setFrom] = useState(monthStart);
  const [to, setTo] = useState(today);
  const [range, setRange] = useState({ from, to });
  const [exportError, setExportError] = useState<unknown>(null);
  const { data, error, loading, reload } = useResource<Summary>("/reports/summary", range);

  const exportFile = async (report: string, format_type?: string) => {
    setExportError(null);
    try {
      await download("/reports/export", { ...range, report, format_type }, `${report}.${format_type ?? "csv"}`);
    } catch (e) {
      setExportError(e);
    }
  };

  return (
    <>
      <PageHeader title="Relatórios" subtitle="Indicadores calculados no servidor a partir de contratos e faturas" />
      <Card sx={{ mb: 3 }}>
        <CardContent>
          <Stack direction={{ xs: "column", md: "row" }} spacing={2} sx={{ alignItems: { md: "center" } }}>
            <TextField type="date" label="De" value={from} onChange={(e) => setFrom(e.target.value)} slotProps={{ inputLabel: { shrink: true } }} sx={{ maxWidth: { md: 180 } }} />
            <TextField type="date" label="Até" value={to} onChange={(e) => setTo(e.target.value)} slotProps={{ inputLabel: { shrink: true } }} sx={{ maxWidth: { md: 180 } }} />
            <Button variant="contained" onClick={() => setRange({ from, to })}>Aplicar</Button>
            <Stack direction="row" spacing={1} sx={{ flexWrap: "wrap", rowGap: 1 }}>
              <Button startIcon={<Download />} onClick={() => exportFile("summary")}>Resumo CSV</Button>
              <Button startIcon={<Download />} onClick={() => exportFile("summary", "pdf")}>Resumo PDF</Button>
              <Button startIcon={<Download />} onClick={() => exportFile("invoices")}>Faturas CSV</Button>
            </Stack>
          </Stack>
        </CardContent>
      </Card>
      <ErrorAlert error={exportError} />
      <AsyncState loading={loading} error={error} onRetry={reload}>{data && <SummaryView s={data} />}</AsyncState>
    </>
  );
}
