"use client";

import { Box, Card, CardContent, Grid, Stack, Table, TableBody, TableCell, TableHead, TableRow, Typography } from "@mui/material";
import { formatBp, formatCents, formatDate, label } from "@/lib/format";
import type { Summary } from "@/lib/types";

function Stat({ title, value, hint }: { title: string; value: string; hint?: string }) {
  return (
    <Card sx={{ height: "100%" }}>
      <CardContent>
        <Typography color="text.secondary" variant="body2">{title}</Typography>
        <Typography variant="h2" component="p" sx={{ mt: 0.5 }}>{value}</Typography>
        {hint && <Typography variant="caption" color="text.secondary">{hint}</Typography>}
      </CardContent>
    </Card>
  );
}

/** Indicators of AnalyticsQuery#summary. Bars are plain boxes: accessible values are in the table text. */
export function SummaryView({ s }: { s: Summary }) {
  const max = Math.max(1, ...s.base_evolution.map((b) => b.active_contracts));
  return (
    <Stack spacing={3}>
      <Grid container spacing={2}>
        <Grid size={{ xs: 12, sm: 6, lg: 3 }}><Stat title="Receita recorrente (MRR)" value={formatCents(s.mrr_cents)} hint={`Em ${formatDate(s.reference_date)}`} /></Grid>
        <Grid size={{ xs: 12, sm: 6, lg: 3 }}><Stat title="Contratos ativos" value={String(s.active_contracts)} hint={`Ticket médio ${formatCents(s.average_ticket_cents)}`} /></Grid>
        <Grid size={{ xs: 12, sm: 6, lg: 3 }}><Stat title="Recebido (simulado)" value={formatCents(s.received_cents)} hint={`${formatDate(s.from)} a ${formatDate(s.to)}`} /></Grid>
        <Grid size={{ xs: 12, sm: 6, lg: 3 }}><Stat title="Inadimplência" value={formatCents(s.delinquency.overdue_cents)} hint={`${s.delinquency.overdue_invoices} fatura(s) vencida(s)`} /></Grid>
      </Grid>
      <Grid container spacing={2}>
        <Grid size={{ xs: 12, md: 6 }}>
          <Card sx={{ height: "100%" }}>
            <CardContent>
              <Typography variant="h3" component="h2" sx={{ mb: 2 }}>Evolução da base (contratos ativos no fim do mês)</Typography>
              <Stack spacing={1}>
                {s.base_evolution.map((b) => (
                  <Stack key={b.month_end} direction="row" spacing={1} sx={{ alignItems: "center" }}>
                    <Typography variant="body2" sx={{ width: 90, flexShrink: 0 }}>{formatDate(b.month_end)}</Typography>
                    <Box sx={{ flexGrow: 1, bgcolor: "action.hover", borderRadius: 1, height: 14 }}>
                      <Box sx={{ width: `${(b.active_contracts / max) * 100}%`, bgcolor: "primary.main", height: "100%", borderRadius: 1 }} />
                    </Box>
                    <Typography variant="body2" sx={{ width: 36, textAlign: "right" }}>{b.active_contracts}</Typography>
                  </Stack>
                ))}
              </Stack>
              <Typography variant="body2" color="text.secondary" sx={{ mt: 2 }}>
                Cancelamentos no período: {s.churn.canceled} de {s.churn.starting_base} ({formatBp(s.churn.rate_bp)})
              </Typography>
            </CardContent>
          </Card>
        </Grid>
        <Grid size={{ xs: 12, md: 6 }}>
          <Card sx={{ height: "100%" }}>
            <CardContent>
              <Typography variant="h3" component="h2" sx={{ mb: 1 }}>Faturas por situação</Typography>
              <Table size="small">
                <TableHead><TableRow><TableCell>Situação</TableCell><TableCell align="right">Qtd.</TableCell><TableCell align="right">Total</TableCell></TableRow></TableHead>
                <TableBody>
                  {s.invoices_by_status.map((r) => (
                    <TableRow key={r.status}><TableCell>{label("invoice", r.status)}</TableCell><TableCell align="right">{r.count}</TableCell><TableCell align="right">{formatCents(r.total_cents)}</TableCell></TableRow>
                  ))}
                </TableBody>
              </Table>
              <Typography variant="h3" component="h2" sx={{ mt: 3, mb: 1 }}>Produtos mais contratados</Typography>
              <Table size="small">
                <TableBody>
                  {s.top_products.length === 0 && <TableRow><TableCell>Sem contratos ativos.</TableCell></TableRow>}
                  {s.top_products.map((p) => (
                    <TableRow key={`${p.kind}-${p.id}`}><TableCell>{p.name}</TableCell><TableCell>{label("itemKind", p.kind)}</TableCell><TableCell align="right">{p.active_contracts}</TableCell></TableRow>
                  ))}
                </TableBody>
              </Table>
            </CardContent>
          </Card>
        </Grid>
      </Grid>
    </Stack>
  );
}
