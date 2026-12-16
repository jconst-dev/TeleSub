"use client";

import Add from "@mui/icons-material/Add";
import Edit from "@mui/icons-material/Edit";
import { Button, Card, CardContent, Stack, Typography } from "@mui/material";
import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useState } from "react";
import { AsyncState, ConfirmDialog, KeyValue, PageHeader, StatusChip } from "@/components/Common";
import { CustomerDialog } from "@/components/CustomerDialog";
import { useToast } from "@/components/Feedback";
import { InvoicesTable, SubscriptionsTable } from "@/components/Tables";
import { api } from "@/lib/api";
import { formatDate, formatDateTime } from "@/lib/format";
import { useResource } from "@/lib/useResource";
import type { Customer } from "@/lib/types";

export default function CustomerDetailPage() {
  const { id } = useParams<{ id: string }>();
  const router = useRouter();
  const notify = useToast();
  const { data: c, error, loading, reload, setData } = useResource<Customer>(`/customers/${id}`);
  const [editing, setEditing] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const canDelete = c && !c.has_account && !c.subscriptions?.length && !c.invoices?.length;

  return (
    <AsyncState loading={loading} error={error} onRetry={reload}>
      {c && (
        <>
          <PageHeader title={c.name} subtitle={c.email} actions={
            <>
              <Button component={Link} href={`/assinaturas/nova?customer_id=${c.id}`} variant="contained" startIcon={<Add />} disabled={c.status !== "active"}>
                Nova assinatura
              </Button>
              <Button startIcon={<Edit />} onClick={() => setEditing(true)}>Editar</Button>
              {canDelete && <Button color="error" onClick={() => setDeleting(true)}>Excluir</Button>}
            </>
          } />
          <Stack spacing={3}>
            <Card>
              <CardContent>
                <KeyValue items={[
                  ["Situação", <StatusChip key="s" group="customer" value={c.status} />],
                  ["Idade", c.age === null ? "—" : `${c.age} anos${c.legacy_age ? " (informada no cadastro legado)" : ""}`],
                  ["Nascimento", formatDate(c.birth_date)],
                  ["Conta de acesso", c.has_account ? "Sim" : "Não"],
                  ["Cadastrado em", formatDateTime(c.created_at)],
                ]} />
              </CardContent>
            </Card>
            <Typography variant="h2" component="h2">Assinaturas</Typography>
            {c.subscriptions?.length ? <SubscriptionsTable rows={c.subscriptions} showCustomer={false} /> : <Typography color="text.secondary">Nenhuma assinatura.</Typography>}
            <Typography variant="h2" component="h2">Faturas</Typography>
            {c.invoices?.length ? <InvoicesTable rows={c.invoices} /> : <Typography color="text.secondary">Nenhuma fatura.</Typography>}
          </Stack>
          <CustomerDialog open={editing} customer={c} onClose={() => setEditing(false)}
            onSaved={(saved) => { setEditing(false); setData({ ...c, ...saved }); notify("Cliente atualizado."); }} />
          <ConfirmDialog open={deleting} title="Excluir cliente" danger confirmLabel="Excluir"
            description="O cadastro será removido. Clientes com histórico não podem ser excluídos; use a situação Inativo."
            onClose={() => setDeleting(false)}
            onConfirm={async () => { await api.del(`/customers/${c.id}`); notify("Cliente excluído."); router.replace("/clientes"); }} />
        </>
      )}
    </AsyncState>
  );
}
