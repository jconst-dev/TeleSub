"use client";

import { Alert, Button, Card, CardContent, Stack, Typography } from "@mui/material";
import Link from "next/link";
import { AsyncState, KeyValue, PageHeader } from "@/components/Common";
import { InvoicesTable, SubscriptionsTable } from "@/components/Tables";
import { useAuth } from "@/lib/auth";
import { formatMoney } from "@/lib/format";
import { useResource } from "@/lib/useResource";
import type { Customer } from "@/lib/types";

export default function MyAccountPage() {
  const { user } = useAuth();
  const { data: c, error, loading, reload } = useResource<Customer>(user?.customer_id ? `/customers/${user.customer_id}` : null);
  const open = c?.invoices?.filter((i) => i.status === "open") ?? [];
  const overdue = open.filter((i) => i.overdue);

  return (
    <>
      <PageHeader title={`Olá, ${user?.name.split(" ")[0] ?? ""}`} subtitle="Suas assinaturas e faturas" />
      <AsyncState loading={loading} error={error} onRetry={reload}>
        {c && (
          <Stack spacing={3}>
            {overdue.length > 0 && (
              <Alert severity="error" action={<Button component={Link} href={`/faturas/${overdue[0]?.id}`} color="inherit" size="small">Ver fatura</Button>}>
                Você tem {overdue.length} fatura(s) vencida(s), total de {formatMoney({ cents: overdue.reduce((s, i) => s + i.total.cents, 0), currency: "BRL" })}.
              </Alert>
            )}
            <Card><CardContent>
              <KeyValue items={[["Nome", c.name], ["E-mail", c.email], ["Faturas em aberto", String(open.length)]]} />
            </CardContent></Card>
            <Typography variant="h2" component="h2">Assinaturas</Typography>
            {c.subscriptions?.length
              ? <SubscriptionsTable rows={c.subscriptions} showCustomer={false} />
              : <Typography color="text.secondary">Nenhuma assinatura. Conheça os <Link href="/planos">planos</Link> e fale com o atendimento.</Typography>}
            <Typography variant="h2" component="h2">Faturas recentes</Typography>
            {c.invoices?.length ? <InvoicesTable rows={c.invoices.slice(0, 12)} /> : <Typography color="text.secondary">Nenhuma fatura.</Typography>}
          </Stack>
        )}
      </AsyncState>
    </>
  );
}
