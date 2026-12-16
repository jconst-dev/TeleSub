"use client";

import Add from "@mui/icons-material/Add";
import { Button, MenuItem, Stack, TextField } from "@mui/material";
import Link from "next/link";
import { useState } from "react";
import { AsyncState, PageHeader, Pager } from "@/components/Common";
import { SubscriptionsTable } from "@/components/Tables";
import { useAuth } from "@/lib/auth";
import { useDebounced } from "@/lib/useDebounced";
import { useResource } from "@/lib/useResource";
import type { Page, SubscriptionSummary } from "@/lib/types";

export default function SubscriptionsPage() {
  const { can } = useAuth();
  const staff = can("admin", "attendant");
  const [q, setQ] = useState("");
  const [status, setStatus] = useState("");
  const [page, setPage] = useState(1);
  const query = useDebounced(q);
  const { data, error, loading, reload } = useResource<Page<SubscriptionSummary>>("/subscriptions", { q: query, status, page });

  return (
    <>
      <PageHeader title={staff ? "Assinaturas" : "Minhas assinaturas"} subtitle="Contratos e seus ciclos de cobrança"
        actions={staff && <Button component={Link} href="/assinaturas/nova" variant="contained" startIcon={<Add />}>Nova assinatura</Button>} />
      <Stack direction={{ xs: "column", sm: "row" }} spacing={2} sx={{ mb: 2 }}>
        {staff && <TextField label="Buscar cliente" value={q} onChange={(e) => { setQ(e.target.value); setPage(1); }} />}
        <TextField select label="Situação" value={status} onChange={(e) => { setStatus(e.target.value); setPage(1); }} sx={{ minWidth: 180, maxWidth: { sm: 220 } }}>
          <MenuItem value="">Todas</MenuItem>
          <MenuItem value="pending">Pendentes</MenuItem>
          <MenuItem value="active">Ativas</MenuItem>
          <MenuItem value="suspended">Suspensas</MenuItem>
          <MenuItem value="canceled">Canceladas</MenuItem>
        </TextField>
      </Stack>
      <AsyncState loading={loading && !data} error={error} onRetry={reload} empty={data?.data.length === 0}>
        <SubscriptionsTable rows={data?.data ?? []} showCustomer={staff} />
        <Pager page={page} totalPages={data?.meta.total_pages ?? 1} onChange={setPage} />
      </AsyncState>
    </>
  );
}
