"use client";

import { Button, MenuItem, Stack, TextField } from "@mui/material";
import { useState } from "react";
import { AsyncState, ConfirmDialog, PageHeader, Pager } from "@/components/Common";
import { useToast } from "@/components/Feedback";
import { InvoicesTable } from "@/components/Tables";
import { api, newIdempotencyKey } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { useResource } from "@/lib/useResource";
import type { Invoice, Page } from "@/lib/types";

export default function InvoicesPage() {
  const { can } = useAuth();
  const notify = useToast();
  const [status, setStatus] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [page, setPage] = useState(1);
  const [billing, setBilling] = useState(false);
  const { data, error, loading, reload } = useResource<Page<Invoice>>("/invoices", { status, from, to, page });

  return (
    <>
      <PageHeader title={can("customer") ? "Minhas faturas" : "Faturas"}
        subtitle="Documentos de demonstração, sem valor fiscal ou bancário"
        actions={can("admin") && <Button onClick={() => setBilling(true)}>Executar faturamento</Button>} />
      <Stack direction={{ xs: "column", sm: "row" }} spacing={2} sx={{ mb: 2 }}>
        <TextField select label="Situação" value={status} onChange={(e) => { setStatus(e.target.value); setPage(1); }} sx={{ maxWidth: { sm: 220 } }}>
          <MenuItem value="">Todas</MenuItem>
          <MenuItem value="open">Em aberto</MenuItem>
          <MenuItem value="overdue">Vencidas</MenuItem>
          <MenuItem value="paid">Pagas</MenuItem>
          <MenuItem value="void">Anuladas</MenuItem>
        </TextField>
        <TextField type="date" label="Emitidas de" value={from} onChange={(e) => { setFrom(e.target.value); setPage(1); }} slotProps={{ inputLabel: { shrink: true } }} sx={{ maxWidth: { sm: 200 } }} />
        <TextField type="date" label="até" value={to} onChange={(e) => { setTo(e.target.value); setPage(1); }} slotProps={{ inputLabel: { shrink: true } }} sx={{ maxWidth: { sm: 200 } }} />
      </Stack>
      <AsyncState loading={loading && !data} error={error} onRetry={reload} empty={data?.data.length === 0}>
        <InvoicesTable rows={data?.data ?? []} />
        <Pager page={page} totalPages={data?.meta.total_pages ?? 1} onChange={setPage} />
      </AsyncState>
      <ConfirmDialog open={billing} title="Executar faturamento" confirmLabel="Executar"
        description="Emite as faturas de todos os ciclos vencidos até hoje. A rotina também roda automaticamente a cada hora; repeti-la não duplica faturas."
        onClose={() => setBilling(false)}
        onConfirm={async () => {
          await api.post("/invoices/billing_runs", {}, newIdempotencyKey());
          notify("Faturamento enfileirado. As faturas aparecem nesta lista em instantes; o resultado fica na auditoria.", "success");
          reload();
        }} />
    </>
  );
}
