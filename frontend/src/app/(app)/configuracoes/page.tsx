"use client";

import {
  Button, Card, CardContent, FormControlLabel, Grid, Stack, Switch, Table, TableBody, TableCell, TableHead, TableRow,
  TextField, Typography,
} from "@mui/material";
import { useState } from "react";
import { AsyncState, ErrorAlert, PageHeader } from "@/components/Common";
import { useToast } from "@/components/Feedback";
import { api } from "@/lib/api";
import { formatDateTime } from "@/lib/format";
import { useResource } from "@/lib/useResource";
import type { Page, Settings } from "@/lib/types";

type Metrics = {
  worker: { alive: boolean; last_heartbeat_at: string | null };
  jobs: { ready: number; scheduled: number; failed: number; oldest_ready_seconds: number | null };
  billing: { last_run_at: string | null; last_run: { date?: string; processed?: number; invoices?: number } | null };
};
type FailedJob = { id: number; job_id: number; class_name: string; queue: string; error: string; failed_at: string };
type Reconciliation = { id: number; migration: string; entity_type: string; entity_id: number | null; issue: string; details: Record<string, unknown>; created_at: string };

function SettingsCard() {
  const notify = useToast();
  const { data, error, loading, reload, setData } = useResource<Settings>("/admin/settings");
  return (
    <Card><CardContent>
      <Typography variant="h3" component="h2" sx={{ mb: 2 }}>Cobrança</Typography>
      <AsyncState loading={loading} error={error} onRetry={reload}>
        {data && <SettingsForm key={data.updated_at} initial={data} onSaved={(s) => { setData(s); notify("Configurações salvas."); }} />}
      </AsyncState>
    </CardContent></Card>
  );
}

function SettingsForm({ initial, onSaved }: { initial: Settings; onSaved: (s: Settings) => void }) {
  const [form, setForm] = useState<Settings>(initial);
  const [busy, setBusy] = useState(false);
  const [saveError, setSaveError] = useState<unknown>(null);

  const save = async () => {
    setBusy(true);
    setSaveError(null);
    try {
      const { invoice_due_days, auto_suspend_enabled, suspension_grace_days, billing_catch_up_limit } = form;
      onSaved(await api.put<Settings>("/admin/settings", { settings: { invoice_due_days, auto_suspend_enabled, suspension_grace_days, billing_catch_up_limit } }));
    } catch (e) {
      setSaveError(e);
    } finally {
      setBusy(false);
    }
  };
  const num = (k: keyof Settings) => (e: React.ChangeEvent<HTMLInputElement>) => setForm({ ...form, [k]: Number(e.target.value) });

  return (
    <Stack spacing={2}>
      <ErrorAlert error={saveError} />
      <TextField type="number" label="Dias para vencimento após a emissão" value={form.invoice_due_days} onChange={num("invoice_due_days")} slotProps={{ htmlInput: { min: 1, max: 60 } }} />
      <FormControlLabel control={<Switch checked={form.auto_suspend_enabled} onChange={(e) => setForm({ ...form, auto_suspend_enabled: e.target.checked })} />}
        label="Suspender automaticamente contratos com fatura vencida" />
      <TextField type="number" label="Carência para suspensão (dias após o vencimento)" value={form.suspension_grace_days} onChange={num("suspension_grace_days")} disabled={!form.auto_suspend_enabled} />
      <TextField type="number" label="Máximo de ciclos atrasados emitidos por execução" value={form.billing_catch_up_limit} onChange={num("billing_catch_up_limit")} />
      <Typography variant="caption" color="text.secondary">Última alteração: {formatDateTime(form.updated_at)}. Mudanças valem para as próximas faturas.</Typography>
      <Button variant="contained" onClick={save} disabled={busy} sx={{ alignSelf: "flex-start" }}>Salvar</Button>
    </Stack>
  );
}

function OperationsCard() {
  const { data, error, loading, reload } = useResource<Metrics>("/admin/metrics");
  return (
    <Card><CardContent>
      <Stack direction="row" sx={{ justifyContent: "space-between", alignItems: "center", mb: 2 }}>
        <Typography variant="h3" component="h2">Operação</Typography>
        <Button size="small" onClick={reload}>Atualizar</Button>
      </Stack>
      <AsyncState loading={loading} error={error} onRetry={reload}>
        {data && (
          <Stack spacing={1}>
            <Typography>
              Processador de tarefas: <strong>{data.worker.alive ? "ativo" : "sem sinal"}</strong>
              {data.worker.last_heartbeat_at && <> (último sinal {formatDateTime(data.worker.last_heartbeat_at)})</>}
            </Typography>
            <Typography>
              Fila: {data.jobs.ready} pronta(s), {data.jobs.scheduled} agendada(s), {data.jobs.failed} com falha
              {data.jobs.oldest_ready_seconds !== null && <> · mais antiga há {data.jobs.oldest_ready_seconds}s</>}
            </Typography>
            <Typography>
              Último faturamento: {data.billing.last_run_at ? formatDateTime(data.billing.last_run_at) : "nunca"}
              {data.billing.last_run?.invoices !== undefined && <> · {data.billing.last_run.invoices} fatura(s) em {data.billing.last_run.processed} contrato(s)</>}
            </Typography>
          </Stack>
        )}
      </AsyncState>
    </CardContent></Card>
  );
}

function FailedJobsCard() {
  const notify = useToast();
  const { data, error, loading, reload } = useResource<Page<FailedJob>>("/admin/failed_jobs");
  const [retryError, setRetryError] = useState<unknown>(null);
  return (
    <Card><CardContent>
      <Typography variant="h3" component="h2" sx={{ mb: 2 }}>Tarefas com falha</Typography>
      <ErrorAlert error={retryError} />
      <AsyncState loading={loading} error={error} onRetry={reload} empty={data?.data.length === 0} emptyText="Nenhuma tarefa com falha.">
        <Table size="small">
          <TableHead><TableRow><TableCell>Tarefa</TableCell><TableCell>Erro</TableCell><TableCell>Quando</TableCell><TableCell /></TableRow></TableHead>
          <TableBody>
            {data?.data.map((j) => (
              <TableRow key={j.id}>
                <TableCell>{j.class_name}<Typography variant="caption" component="div" color="text.secondary">{j.queue}</Typography></TableCell>
                <TableCell sx={{ wordBreak: "break-word" }}>{j.error}</TableCell>
                <TableCell>{formatDateTime(j.failed_at)}</TableCell>
                <TableCell><Button size="small" onClick={async () => {
                  setRetryError(null);
                  try { await api.post(`/admin/failed_jobs/${j.id}/retry`); notify("Tarefa reenfileirada."); reload(); } catch (e) { setRetryError(e); }
                }}>Repetir</Button></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </AsyncState>
    </CardContent></Card>
  );
}

function ReconciliationCard() {
  const { data, error, loading, reload } = useResource<Page<Reconciliation>>("/admin/reconciliation", { per_page: 100 });
  return (
    <Card><CardContent>
      <Typography variant="h3" component="h2" sx={{ mb: 1 }}>Conciliação da migração legada</Typography>
      <Typography variant="body2" color="text.secondary" sx={{ mb: 2 }}>Registros do sistema anterior que exigiram tratamento na migração.</Typography>
      <AsyncState loading={loading} error={error} onRetry={reload} empty={data?.data.length === 0} emptyText="Nenhuma pendência registrada.">
        <Table size="small">
          <TableHead><TableRow><TableCell>Entidade</TableCell><TableCell>Situação</TableCell><TableCell>Detalhes</TableCell></TableRow></TableHead>
          <TableBody>
            {data?.data.map((r) => (
              <TableRow key={r.id}>
                <TableCell>{r.entity_type} {r.entity_id ? `#${r.entity_id}` : ""}</TableCell>
                <TableCell>{r.issue}</TableCell>
                <TableCell><code style={{ fontSize: 12, wordBreak: "break-all" }}>{JSON.stringify(r.details)}</code></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </AsyncState>
    </CardContent></Card>
  );
}

export default function SettingsPage() {
  return (
    <>
      <PageHeader title="Configurações" subtitle="Parâmetros de cobrança e operação" />
      <Grid container spacing={2}>
        <Grid size={{ xs: 12, lg: 5 }}><SettingsCard /></Grid>
        <Grid size={{ xs: 12, lg: 7 }}>
          <Stack spacing={2}><OperationsCard /><FailedJobsCard /><ReconciliationCard /></Stack>
        </Grid>
      </Grid>
    </>
  );
}
