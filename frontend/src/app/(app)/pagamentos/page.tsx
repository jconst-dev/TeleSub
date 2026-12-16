"use client";

import { Button, Card, MenuItem, Stack, Table, TableBody, TableCell, TableContainer, TableHead, TableRow, TextField } from "@mui/material";
import Link from "next/link";
import { useState } from "react";
import { AsyncState, ConfirmDialog, PageHeader, Pager, StatusChip } from "@/components/Common";
import { useToast } from "@/components/Feedback";
import { api, newIdempotencyKey } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatDateTime, formatMoney } from "@/lib/format";
import { useResource } from "@/lib/useResource";
import type { Page, Payment } from "@/lib/types";

export default function PaymentsPage() {
  const { can } = useAuth();
  const notify = useToast();
  const staff = can("admin", "attendant");
  const [status, setStatus] = useState("");
  const [page, setPage] = useState(1);
  const [resolving, setResolving] = useState<{ payment: Payment; outcome: "succeeded" | "failed"; key: string } | null>(null);
  const { data, error, loading, reload } = useResource<Page<Payment>>("/payments", { status, page });

  return (
    <>
      <PageHeader title="Pagamentos" subtitle="Tentativas de pagamento simuladas" />
      <TextField select label="Situação" value={status} onChange={(e) => { setStatus(e.target.value); setPage(1); }} sx={{ mb: 2, maxWidth: 220 }}>
        <MenuItem value="">Todas</MenuItem><MenuItem value="pending">Pendentes</MenuItem>
        <MenuItem value="succeeded">Aprovados</MenuItem><MenuItem value="failed">Recusados</MenuItem>
      </TextField>
      <AsyncState loading={loading && !data} error={error} onRetry={reload} empty={data?.data.length === 0}>
        <Card>
          <TableContainer>
            <Table>
              <TableHead>
                <TableRow><TableCell>Referência</TableCell><TableCell>Fatura</TableCell><TableCell>Criado</TableCell><TableCell align="right">Valor</TableCell><TableCell>Situação</TableCell>{staff && <TableCell />}</TableRow>
              </TableHead>
              <TableBody>
                {data?.data.map((p) => (
                  <TableRow key={p.id} hover>
                    <TableCell>{p.reference}</TableCell>
                    <TableCell><Link href={`/faturas/${p.invoice_id}`}>#{p.invoice_id}</Link></TableCell>
                    <TableCell>{formatDateTime(p.created_at)}</TableCell>
                    <TableCell align="right">{formatMoney(p.amount)}</TableCell>
                    <TableCell><StatusChip group="payment" value={p.status} /></TableCell>
                    {staff && (
                      <TableCell>
                        {p.status === "pending" && (
                          <Stack direction="row" spacing={1}>
                            <Button size="small" onClick={() => setResolving({ payment: p, outcome: "succeeded", key: newIdempotencyKey() })}>Aprovar</Button>
                            <Button size="small" color="error" onClick={() => setResolving({ payment: p, outcome: "failed", key: newIdempotencyKey() })}>Recusar</Button>
                          </Stack>
                        )}
                      </TableCell>
                    )}
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </TableContainer>
        </Card>
        <Pager page={page} totalPages={data?.meta.total_pages ?? 1} onChange={setPage} />
      </AsyncState>
      <ConfirmDialog open={!!resolving} title={resolving?.outcome === "succeeded" ? "Aprovar pagamento simulado" : "Recusar pagamento simulado"}
        danger={resolving?.outcome === "failed"} onClose={() => setResolving(null)}
        onConfirm={async () => {
          if (!resolving) return;
          await api.post(`/payments/${resolving.payment.id}/resolve`, { outcome: resolving.outcome }, resolving.key);
          notify("Pagamento resolvido.");
          reload();
        }} />
    </>
  );
}
