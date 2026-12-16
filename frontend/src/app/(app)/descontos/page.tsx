"use client";

import Add from "@mui/icons-material/Add";
import {
  Button, Card, Dialog, DialogActions, DialogContent, DialogTitle, MenuItem, Stack, Table, TableBody, TableCell,
  TableContainer, TableHead, TableRow, TextField,
} from "@mui/material";
import { useState } from "react";
import { AsyncState, ConfirmDialog, ErrorAlert, PageHeader, Pager, StatusChip } from "@/components/Common";
import { useToast } from "@/components/Feedback";
import { api, ApiError } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatBp, formatDate, formatMoney, label, parseMoneyInput, parsePercentInput } from "@/lib/format";
import { useResource } from "@/lib/useResource";
import type { CatalogItem, Discount, Page } from "@/lib/types";

const SCOPES: Record<string, { label: string; path?: string }> = {
  all: { label: "Toda a assinatura" },
  SubscriptionPlan: { label: "Um plano", path: "/plans" },
  Pack: { label: "Um pacote", path: "/packs" },
  AdditionalService: { label: "Um serviço adicional", path: "/services" },
};

function DiscountDialog({ open, onClose, onSaved }: { open: boolean; onClose: () => void; onSaved: () => void }) {
  const [form, setForm] = useState({ code: "", name: "", kind: "percent", percent: "", amount: "", scope_type: "all", scope_id: "", starts_on: "", ends_on: "" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>(null);
  const scopePath = SCOPES[form.scope_type]?.path ?? null;
  const items = useResource<Page<CatalogItem>>(open ? scopePath : null, { per_page: 100 });
  const set = (k: keyof typeof form) => (e: React.ChangeEvent<HTMLInputElement>) => setForm({ ...form, [k]: e.target.value });
  const fields = error instanceof ApiError ? error.fieldErrors : {};
  const percentBp = form.percent ? parsePercentInput(form.percent) : null;
  const percentInvalid = form.kind === "percent" && form.percent !== "" && percentBp === null;

  const save = async () => {
    setBusy(true);
    setError(null);
    try {
      await api.post("/discounts", { discount: {
        code: form.code.trim().toUpperCase(), name: form.name.trim(), kind: form.kind,
        percent_bp: form.kind === "percent" ? percentBp : null,
        amount: form.kind === "fixed" ? parseMoneyInput(form.amount) : null,
        scope_type: form.scope_type, scope_id: form.scope_type === "all" ? null : Number(form.scope_id) || null,
        starts_on: form.starts_on || undefined, ends_on: form.ends_on || null,
      } });
      onSaved();
    } catch (e) {
      setError(e);
    } finally {
      setBusy(false);
    }
  };

  const fe = (k: string) => ({ error: !!fields[k], helperText: fields[k]?.join(" ") });
  return (
    <Dialog open={open} onClose={() => !busy && onClose()} fullWidth maxWidth="sm">
      <DialogTitle>Novo desconto</DialogTitle>
      <DialogContent>
        <Stack spacing={2} sx={{ mt: 1 }}>
          <ErrorAlert error={error} />
          <TextField label="Código" value={form.code} onChange={set("code")} required {...fe("code")} />
          <TextField label="Nome" value={form.name} onChange={set("name")} required {...fe("name")} />
          <TextField select label="Tipo" value={form.kind} onChange={set("kind")}>
            <MenuItem value="percent">Percentual</MenuItem><MenuItem value="fixed">Valor fixo mensal</MenuItem>
          </TextField>
          {form.kind === "percent"
            ? <TextField label="Percentual (%)" value={form.percent} onChange={set("percent")} inputMode="decimal" {...fe("percent_bp")}
                {...(percentInvalid ? { error: true, helperText: "Informe um percentual entre 0,01 e 100, com até duas casas decimais." } : {})} />
            : <TextField label="Valor (R$)" value={form.amount} onChange={set("amount")} inputMode="decimal" {...fe("amount_cents")} />}
          <TextField select label="Aplica-se a" value={form.scope_type} onChange={(e) => setForm({ ...form, scope_type: e.target.value, scope_id: "" })}>
            {Object.entries(SCOPES).map(([k, v]) => <MenuItem key={k} value={k}>{v.label}</MenuItem>)}
          </TextField>
          {scopePath && (
            <TextField select label="Item" value={form.scope_id} onChange={set("scope_id")} {...fe("scope_id")}>
              {(items.data?.data ?? []).map((i) => <MenuItem key={i.id} value={String(i.id)}>{i.name}</MenuItem>)}
            </TextField>
          )}
          <Stack direction={{ xs: "column", sm: "row" }} spacing={2}>
            <TextField type="date" label="Início" value={form.starts_on} onChange={set("starts_on")} slotProps={{ inputLabel: { shrink: true } }} helperText="Vazio = hoje" />
            <TextField type="date" label="Fim (exclusivo)" value={form.ends_on} onChange={set("ends_on")} slotProps={{ inputLabel: { shrink: true } }} {...fe("ends_on")} />
          </Stack>
        </Stack>
      </DialogContent>
      <DialogActions>
        <Button onClick={onClose} disabled={busy}>Cancelar</Button>
        <Button variant="contained" onClick={save} disabled={busy || !form.code.trim() || !form.name.trim() || percentInvalid}>Salvar</Button>
      </DialogActions>
    </Dialog>
  );
}

export default function DiscountsPage() {
  const { can } = useAuth();
  const notify = useToast();
  const admin = can("admin");
  const [page, setPage] = useState(1);
  const [creating, setCreating] = useState(false);
  const [archiving, setArchiving] = useState<Discount | null>(null);
  const { data, error, loading, reload } = useResource<Page<Discount>>("/discounts", { page });

  return (
    <>
      <PageHeader title="Descontos" subtitle="Códigos aplicáveis na contratação; valor e escopo não mudam após a criação"
        actions={admin && <Button variant="contained" startIcon={<Add />} onClick={() => setCreating(true)}>Novo desconto</Button>} />
      <AsyncState loading={loading && !data} error={error} onRetry={reload} empty={data?.data.length === 0}>
        <Card>
          <TableContainer>
            <Table>
              <TableHead><TableRow><TableCell>Código</TableCell><TableCell>Nome</TableCell><TableCell>Valor</TableCell><TableCell>Escopo</TableCell><TableCell>Vigência</TableCell><TableCell>Situação</TableCell>{admin && <TableCell />}</TableRow></TableHead>
              <TableBody>
                {data?.data.map((d) => (
                  <TableRow key={d.id}>
                    <TableCell sx={{ fontFamily: "monospace" }}>{d.code}</TableCell>
                    <TableCell>{d.name}</TableCell>
                    <TableCell>{d.kind === "percent" ? formatBp(d.percent_bp) : formatMoney(d.amount)} <small>({label("discountKind", d.kind)})</small></TableCell>
                    <TableCell>{SCOPES[d.scope_type ?? "all"]?.label ?? d.scope_type}{d.scope_id ? ` #${d.scope_id}` : ""}</TableCell>
                    <TableCell>{formatDate(d.starts_on)} – {d.ends_on ? formatDate(d.ends_on) : "sem fim"}</TableCell>
                    <TableCell><StatusChip group="catalog" value={d.status} /></TableCell>
                    {admin && <TableCell>{d.status === "active" && <Button size="small" color="warning" onClick={() => setArchiving(d)}>Arquivar</Button>}</TableCell>}
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </TableContainer>
        </Card>
        <Pager page={page} totalPages={data?.meta.total_pages ?? 1} onChange={setPage} />
      </AsyncState>
      <DiscountDialog open={creating} onClose={() => setCreating(false)} onSaved={() => { setCreating(false); notify("Desconto criado."); reload(); }} />
      <ConfirmDialog open={!!archiving} title="Arquivar desconto" danger confirmLabel="Arquivar"
        description="O código deixa de valer para novas contratações e deixa de ser aplicado nas próximas faturas dos contratos que o usam. Faturas já emitidas não mudam."
        onClose={() => setArchiving(null)}
        onConfirm={async () => { await api.put(`/discounts/${archiving!.id}`, { discount: { status: "archived" } }); notify("Desconto arquivado."); reload(); }} />
    </>
  );
}
