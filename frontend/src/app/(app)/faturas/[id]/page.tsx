"use client";

import Download from "@mui/icons-material/Download";
import {
  Alert, Button, Card, CardContent, FormControlLabel, Grid, Radio, RadioGroup, Table, TableBody, TableCell,
  TableHead, TableRow, Typography,
} from "@mui/material";
import Link from "next/link";
import { useParams } from "next/navigation";
import { useState } from "react";
import { AsyncState, ConfirmDialog, ErrorAlert, KeyValue, PageHeader, StatusChip } from "@/components/Common";
import { useToast } from "@/components/Feedback";
import { api, download, newIdempotencyKey } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatDate, formatDateTime, formatMoney } from "@/lib/format";
import { useResource } from "@/lib/useResource";
import type { Invoice } from "@/lib/types";

export default function InvoiceDetailPage() {
  const { id } = useParams<{ id: string }>();
  const { can } = useAuth();
  const notify = useToast();
  const { data: inv, error, loading, reload } = useResource<Invoice>(`/invoices/${id}`);
  const [paying, setPaying] = useState(false);
  const [voiding, setVoiding] = useState(false);
  const [outcome, setOutcome] = useState("succeeded");
  const [key, setKey] = useState(newIdempotencyKey);
  const [pdfError, setPdfError] = useState<unknown>(null);

  const hasPending = inv?.payments?.some((p) => p.status === "pending");

  return (
    <AsyncState loading={loading} error={error} onRetry={reload}>
      {inv && (
        <>
          <PageHeader title={`Fatura ${inv.number}`} subtitle={`Referente a ${formatDate(inv.period_start)} – ${formatDate(inv.period_end)}`} actions={
            <>
              <Button startIcon={<Download />} onClick={async () => {
                setPdfError(null);
                try { await download(`/invoices/${inv.id}/pdf`, {}, `fatura-${inv.number}.pdf`); } catch (e) { setPdfError(e); }
              }}>PDF</Button>
              {inv.status === "open" && !hasPending && inv.total.cents > 0 && (
                <Button variant="contained" onClick={() => { setKey(newIdempotencyKey()); setOutcome("succeeded"); setPaying(true); }}>Pagar (simulação)</Button>
              )}
              {can("admin") && inv.status === "open" && <Button color="error" onClick={() => setVoiding(true)}>Anular</Button>}
            </>
          } />
          <ErrorAlert error={pdfError} />
          <Alert severity="warning" sx={{ mb: 3 }}>
            Documento de demonstração. Não é boleto, nota fiscal ou cobrança real; nenhum pagamento é processado.
          </Alert>
          <Grid container spacing={2}>
            <Grid size={{ xs: 12, md: 5 }}>
              <Card sx={{ height: "100%" }}><CardContent>
                <KeyValue items={[
                  ["Situação", <StatusChip key="s" group="invoice" value={inv.display_status} />],
                  ["Cliente", inv.customer?.name ?? "—"],
                  ["Contrato", <Link key="c" href={`/assinaturas/${inv.subscription_id}`}>#{inv.subscription_id}</Link>],
                  ["Emissão", formatDate(inv.issued_on)],
                  ["Vencimento", formatDate(inv.due_on)],
                  ...(inv.paid_at ? [["Paga em", formatDateTime(inv.paid_at)] as [string, string]] : []),
                  ...(inv.voided_at ? [["Anulada em", `${formatDateTime(inv.voided_at)}${inv.void_reason ? ` — ${inv.void_reason}` : ""}`] as [string, string]] : []),
                ]} />
              </CardContent></Card>
            </Grid>
            <Grid size={{ xs: 12, md: 7 }}>
              <Card><CardContent>
                <Table size="small">
                  <TableHead><TableRow><TableCell>Descrição</TableCell><TableCell align="right">Valor</TableCell></TableRow></TableHead>
                  <TableBody>
                    {inv.items?.map((i, n) => (
                      <TableRow key={n}><TableCell>{i.description}</TableCell><TableCell align="right">{formatMoney(i.amount)}</TableCell></TableRow>
                    ))}
                    <TableRow><TableCell>Subtotal</TableCell><TableCell align="right">{formatMoney(inv.subtotal)}</TableCell></TableRow>
                    {inv.discount.cents !== 0 && <TableRow><TableCell>Descontos</TableCell><TableCell align="right">− {formatMoney(inv.discount)}</TableCell></TableRow>}
                    {inv.adjustments.cents !== 0 && <TableRow><TableCell>Ajustes</TableCell><TableCell align="right">{formatMoney(inv.adjustments)}</TableCell></TableRow>}
                    <TableRow><TableCell sx={{ fontWeight: 700 }}>Total</TableCell><TableCell align="right" sx={{ fontWeight: 700 }}>{formatMoney(inv.total)}</TableCell></TableRow>
                  </TableBody>
                </Table>
              </CardContent></Card>
            </Grid>
          </Grid>
          <Typography variant="h2" component="h2" sx={{ mt: 3, mb: 1 }}>Pagamentos</Typography>
          {inv.payments?.length ? (
            <Card>
              <Table size="small">
                <TableHead><TableRow><TableCell>Referência</TableCell><TableCell>Criado</TableCell><TableCell>Valor</TableCell><TableCell>Situação</TableCell></TableRow></TableHead>
                <TableBody>
                  {inv.payments.map((p) => (
                    <TableRow key={p.id}>
                      <TableCell>{p.reference}</TableCell><TableCell>{formatDateTime(p.created_at)}</TableCell>
                      <TableCell>{formatMoney(p.amount)}</TableCell>
                      <TableCell><StatusChip group="payment" value={p.status} />{p.failure_reason ? ` ${p.failure_reason}` : ""}</TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </Card>
          ) : <Typography color="text.secondary">Nenhuma tentativa de pagamento.</Typography>}
          {hasPending && <Alert severity="info" sx={{ mt: 2 }}>Há um pagamento simulado pendente; ele pode ser resolvido em Pagamentos.</Alert>}

          <ConfirmDialog open={paying} title="Pagamento simulado" confirmLabel={`Pagar ${formatMoney(inv.total)}`}
            description="Escolha o resultado que o provedor simulado deve devolver. Nenhum dado bancário é solicitado."
            onClose={() => setPaying(false)}
            onConfirm={async () => {
              await api.post(`/invoices/${inv.id}/pay`, { outcome, amount_cents: inv.total.cents }, key);
              notify(outcome === "succeeded" ? "Pagamento aprovado (simulação)." : outcome === "failed" ? "Pagamento recusado (simulação)." : "Pagamento pendente (simulação).",
                outcome === "failed" ? "warning" : "success");
              reload();
            }}>
            <RadioGroup value={outcome} onChange={(e) => setOutcome(e.target.value)} aria-label="Resultado simulado">
              <FormControlLabel value="succeeded" control={<Radio />} label="Aprovado" />
              <FormControlLabel value="failed" control={<Radio />} label="Recusado" />
              <FormControlLabel value="pending" control={<Radio />} label="Pendente (resolver depois)" />
            </RadioGroup>
          </ConfirmDialog>
          <ConfirmDialog open={voiding} title="Anular fatura" confirmLabel="Anular" danger withReason reasonRequired
            description="A fatura deixa de ser cobrada. Faturas emitidas não são editadas; a anulação fica registrada na auditoria."
            onClose={() => setVoiding(false)}
            onConfirm={async (reason) => { await api.post(`/invoices/${inv.id}/void`, { reason }); notify("Fatura anulada."); reload(); }} />
        </>
      )}
    </AsyncState>
  );
}
