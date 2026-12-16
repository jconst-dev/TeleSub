"use client";

import {
  Alert, Button, Card, CardContent, FormControl, FormControlLabel, FormLabel, Grid, Radio, RadioGroup, Stack,
  Table, TableBody, TableCell, TableContainer, TableHead, TableRow, Typography,
} from "@mui/material";
import Link from "next/link";
import { useParams } from "next/navigation";
import { useState } from "react";
import { AsyncState, ConfirmDialog, KeyValue, PageHeader, StatusChip } from "@/components/Common";
import { useToast } from "@/components/Feedback";
import { emptySelection, QuoteCard, SelectionForm, selectionPayload, useQuote, type Selection } from "@/components/Selection";
import { InvoicesTable } from "@/components/Tables";
import { api, newIdempotencyKey } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatDate, formatDateTime, formatMoney, label } from "@/lib/format";
import { useResource } from "@/lib/useResource";
import type { Invoice, Page, Subscription } from "@/lib/types";

type Action = "activate" | "change" | "cancel" | "suspend" | "reactivate" | "discard";

function ChangeBody({ staff, timing, setTiming, selection, setSelection }: {
  staff: boolean; timing: string; setTiming: (t: string) => void; selection: Selection; setSelection: (s: Selection) => void;
}) {
  const { quote, error, loading } = useQuote(selection);
  return (
    <Stack spacing={2}>
      <SelectionForm value={selection} onChange={setSelection} />
      <QuoteCard quote={quote} error={error} loading={loading} />
      <FormControl>
        <FormLabel id="timing">Quando aplicar</FormLabel>
        <RadioGroup aria-labelledby="timing" value={timing} onChange={(e) => setTiming(e.target.value)}>
          <FormControlLabel value="next_cycle" control={<Radio />} label="No próximo ciclo (sem cobrança proporcional)" />
          {staff && <FormControlLabel value="immediate" control={<Radio />} label="Imediatamente (diferença proporcional na próxima fatura)" />}
        </RadioGroup>
      </FormControl>
    </Stack>
  );
}

export default function SubscriptionDetailPage() {
  const { id } = useParams<{ id: string }>();
  const { can, user } = useAuth();
  const notify = useToast();
  const staff = can("admin", "attendant");
  const { data: s, error, loading, reload, setData } = useResource<Subscription>(`/subscriptions/${id}`);
  const invoices = useResource<Page<Invoice>>("/invoices", { subscription_id: id, per_page: 50 });
  const [action, setAction] = useState<Action | null>(null);
  const [timing, setTiming] = useState("next_cycle");
  const [cancelAt, setCancelAt] = useState("period_end");
  const [selection, setSelection] = useState<Selection>(emptySelection);
  const [key, setKey] = useState(newIdempotencyKey);

  const open = (a: Action) => {
    setKey(newIdempotencyKey());
    setTiming("next_cycle");
    setCancelAt("period_end");
    setSelection(emptySelection);
    setAction(a);
  };

  const perform = async (reason: string) => {
    if (!s) return;
    const base = `/subscriptions/${s.id}`;
    const body = { reason: reason || undefined };
    let updated: Subscription;
    switch (action) {
      case "activate": updated = await api.post(`${base}/activate`, {}, key); break;
      case "change": updated = await api.post(`${base}/change`, { ...body, timing, ...selectionPayload(selection) }, key); break;
      case "cancel": updated = await api.post(`${base}/cancel`, { ...body, at: cancelAt }, key); break;
      case "suspend": updated = await api.post(`${base}/suspend`, body); break;
      case "reactivate": updated = await api.post(`${base}/reactivate`, body, key); break;
      case "discard": updated = await api.del(`${base}/scheduled_change`); break;
      default: return;
    }
    setData(updated);
    invoices.reload();
    notify("Assinatura atualizada.");
  };

  const dialogs: Record<Action, { title: string; confirm: string; danger?: boolean; reason?: boolean; description?: string }> = {
    activate: { title: "Ativar assinatura", confirm: "Ativar", description: "O ciclo mensal começa hoje e a primeira fatura é emitida." },
    change: { title: "Alterar plano ou serviços", confirm: "Confirmar alteração", reason: true },
    cancel: { title: "Cancelar assinatura", confirm: "Cancelar assinatura", danger: true, reason: true },
    suspend: { title: "Suspender assinatura", confirm: "Suspender", danger: true, reason: true, description: "Os ciclos são pausados até a reativação." },
    reactivate: { title: "Reativar assinatura", confirm: "Reativar", reason: true, description: "Faturas vencidas precisam estar pagas antes da reativação." },
    discard: { title: "Descartar agendamento", confirm: "Descartar", description: "A alteração ou cancelamento agendado não será aplicado." },
  };
  const d = action ? dialogs[action] : null;

  return (
    <AsyncState loading={loading} error={error} onRetry={reload}>
      {s && (
        <>
          <PageHeader title={`Assinatura #${s.id}`} subtitle={s.customer_name} actions={
            <>
              {staff && s.status === "pending" && <Button variant="contained" onClick={() => open("activate")}>Ativar</Button>}
              {(s.status === "active") && !s.scheduled_change && <Button variant="contained" onClick={() => open("change")}>Alterar</Button>}
              {staff && s.status === "active" && <Button color="warning" onClick={() => open("suspend")}>Suspender</Button>}
              {staff && s.status === "suspended" && <Button variant="contained" onClick={() => open("reactivate")}>Reativar</Button>}
              {s.status !== "canceled" && !s.scheduled_change && (staff || s.status === "active") && <Button color="error" onClick={() => open("cancel")}>Cancelar</Button>}
            </>
          } />
          <Stack spacing={3}>
            {s.legacy_migrated && (
              <Alert severity="info">
                Contrato migrado do sistema anterior{s.legacy_total ? ` (total legado registrado: ${formatMoney(s.legacy_total)})` : ""}. Revise os itens e ative para iniciar a cobrança.
              </Alert>
            )}
            {s.scheduled_change && (
              <Alert severity="info" action={(staff || s.scheduled_change.actor_id === user?.id) &&
                <Button color="inherit" size="small" onClick={() => open("discard")}>Descartar</Button>}>
                {label("changeAction", s.scheduled_change.action)} em {formatDate(s.scheduled_change.effective_on)}
                {s.scheduled_change.reason ? ` — ${s.scheduled_change.reason}` : ""}
              </Alert>
            )}
            <Grid container spacing={2}>
              <Grid size={{ xs: 12, md: 6 }}>
                <Card sx={{ height: "100%" }}><CardContent>
                  <KeyValue items={[
                    ["Situação", <StatusChip key="s" group="subscription" value={s.status} />],
                    ["Cliente", staff ? <Link key="c" href={`/clientes/${s.customer_id}`}>{s.customer_name}</Link> : s.customer_name],
                    ["Valor mensal", formatMoney(s.recurring)],
                    ["Ciclo atual", s.current_period_start ? `${formatDate(s.current_period_start)} a ${formatDate(s.current_period_end)}` : "—"],
                    ["Data de referência", formatDate(s.anchor_on)],
                    ["Ativada em", formatDate(s.activated_on)],
                    ...(s.suspended_on ? [["Suspensa em", `${formatDate(s.suspended_on)}${s.suspension_reason ? ` — ${s.suspension_reason}` : ""}`] as [string, string]] : []),
                    ...(s.canceled_on ? [["Cancelada em", `${formatDate(s.canceled_on)}${s.cancellation_reason ? ` — ${s.cancellation_reason}` : ""}`] as [string, string]] : []),
                    ...(s.discount ? [["Desconto", `${s.discount.code} — ${s.discount.name}`] as [string, string]] : []),
                  ]} />
                </CardContent></Card>
              </Grid>
              <Grid size={{ xs: 12, md: 6 }}>
                <Card sx={{ height: "100%" }}><CardContent>
                  <Typography variant="h3" component="h2" sx={{ mb: 1 }}>Itens contratados</Typography>
                  <Table size="small">
                    <TableBody>
                      {s.items.map((i) => (
                        <TableRow key={i.id}>
                          <TableCell>
                            {i.description}
                            <Typography variant="caption" color="text.secondary" component="div">
                              {label("itemKind", i.kind)}{i.included_services?.length ? ` · inclui ${i.included_services.join(", ")}` : ""}
                            </Typography>
                          </TableCell>
                          <TableCell align="right">{formatMoney(i.unit_price)}</TableCell>
                        </TableRow>
                      ))}
                    </TableBody>
                  </Table>
                  {s.unbilled_adjustments.length > 0 && (
                    <>
                      <Typography variant="subtitle2" sx={{ mt: 2 }}>Ajustes para a próxima fatura</Typography>
                      <Table size="small">
                        <TableBody>
                          {s.unbilled_adjustments.map((a) => (
                            <TableRow key={a.id}><TableCell>{a.description}</TableCell><TableCell align="right">{formatMoney(a.amount)}</TableCell></TableRow>
                          ))}
                        </TableBody>
                      </Table>
                    </>
                  )}
                </CardContent></Card>
              </Grid>
            </Grid>
            <Typography variant="h2" component="h2">Faturas</Typography>
            <AsyncState loading={invoices.loading} error={invoices.error} empty={invoices.data?.data.length === 0} emptyText="Nenhuma fatura emitida.">
              <InvoicesTable rows={invoices.data?.data ?? []} />
            </AsyncState>
            <Typography variant="h2" component="h2">Histórico</Typography>
            <Card>
              <TableContainer>
                <Table size="small">
                  <TableHead><TableRow><TableCell>Data</TableCell><TableCell>Evento</TableCell><TableCell>Vigência</TableCell><TableCell>Situação</TableCell><TableCell>Responsável</TableCell><TableCell>Motivo</TableCell></TableRow></TableHead>
                  <TableBody>
                    {s.history.map((h) => (
                      <TableRow key={h.id}>
                        <TableCell>{formatDateTime(h.created_at)}</TableCell>
                        <TableCell>{label("changeAction", h.action)}</TableCell>
                        <TableCell>{formatDate(h.effective_on)}</TableCell>
                        <TableCell><StatusChip group="changeStatus" value={h.status} /></TableCell>
                        <TableCell>{h.actor ?? "Sistema"}</TableCell>
                        <TableCell>{h.reason ?? "—"}</TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              </TableContainer>
            </Card>
          </Stack>
          {d && (
            <ConfirmDialog open title={d.title} confirmLabel={d.confirm} danger={d.danger} withReason={d.reason}
              description={d.description} onClose={() => setAction(null)} onConfirm={perform}>
              {action === "change" && <ChangeBody staff={staff} timing={timing} setTiming={setTiming} selection={selection} setSelection={setSelection} />}
              {action === "cancel" && (
                <FormControl>
                  <FormLabel id="cancel-at">Quando cancelar</FormLabel>
                  <RadioGroup aria-labelledby="cancel-at" value={cancelAt} onChange={(e) => setCancelAt(e.target.value)}>
                    <FormControlLabel value="period_end" control={<Radio />} label={`No fim do ciclo atual (${formatDate(s.current_period_end)})`} />
                    {staff && <FormControlLabel value="now" control={<Radio />} label="Agora (crédito proporcional dos dias não usados)" />}
                  </RadioGroup>
                </FormControl>
              )}
            </ConfirmDialog>
          )}
        </>
      )}
    </AsyncState>
  );
}
