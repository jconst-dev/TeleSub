"use client";

import Add from "@mui/icons-material/Add";
import {
  Box, Button, Card, CardActions, CardContent, Checkbox, Chip, Dialog, DialogActions, DialogContent, DialogTitle,
  FormControlLabel, FormGroup, Grid, MenuItem, Stack, Table, TableBody, TableCell, TableHead, TableRow, TextField, Typography,
} from "@mui/material";
import { useState } from "react";
import { api, ApiError } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatDate, formatMoney, label, parseMoneyInput } from "@/lib/format";
import { useDebounced } from "@/lib/useDebounced";
import { useResource } from "@/lib/useResource";
import type { CatalogItem, CatalogKind, Page } from "@/lib/types";
import { AsyncState, ConfirmDialog, ErrorAlert, PageHeader, Pager, StatusChip } from "./Common";
import { useToast } from "./Feedback";

const TITLES: Record<CatalogKind, { title: string; singular: string; subtitle: string }> = {
  plans: { title: "Planos", singular: "plano", subtitle: "Planos base de TV por assinatura" },
  packs: { title: "Pacotes", singular: "pacote", subtitle: "Combinações de serviços adicionais com preço próprio" },
  services: { title: "Serviços adicionais", singular: "serviço", subtitle: "Canais e complementos contratáveis à parte" },
};

type DialogMode = { kind: "create" } | { kind: "edit"; item: CatalogItem } | { kind: "price"; item: CatalogItem } | { kind: "composition"; item: CatalogItem } | { kind: "history"; item: CatalogItem };

function today(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

function ServicePicker({ value, onChange }: { value: number[]; onChange: (ids: number[]) => void }) {
  const { data, loading, error } = useResource<Page<CatalogItem>>("/services", { status: "active", per_page: 100 });
  return (
    <AsyncState loading={loading} error={error} empty={data?.data.length === 0} emptyText="Nenhum serviço ativo.">
      <FormGroup>
        {data?.data.map((s) => (
          <FormControlLabel key={s.id} label={`${s.name} (${formatMoney(s.price)})`}
            control={<Checkbox checked={value.includes(s.id)} onChange={(e) => onChange(e.target.checked ? [...value, s.id] : value.filter((v) => v !== s.id))} />} />
        ))}
      </FormGroup>
    </AsyncState>
  );
}

type FormMode = Exclude<DialogMode, { kind: "history" }>;

function ItemDialog({ kind, mode, onClose, onSaved }: { kind: CatalogKind; mode: FormMode; onClose: () => void; onSaved: () => void }) {
  const item = mode.kind === "create" ? null : mode.item;
  const [name, setName] = useState(item?.name ?? "");
  const [description, setDescription] = useState(item?.description ?? "");
  const [category, setCategory] = useState<string>(item?.category ?? "channel");
  const [price, setPrice] = useState("");
  const [startsOn, setStartsOn] = useState(today);
  const [serviceIds, setServiceIds] = useState<number[]>(item?.services?.map((s) => s.id) ?? []);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>(null);
  const key = kind === "plans" ? "plan" : kind === "packs" ? "pack" : "service";
  const fields = error instanceof ApiError ? error.fieldErrors : {};
  const priceValue = parseMoneyInput(price);
  const needsPrice = mode.kind === "create" || mode.kind === "price";
  const titles = { create: `Novo ${TITLES[kind].singular}`, edit: `Editar ${TITLES[kind].singular}`, price: "Publicar novo preço", composition: "Publicar nova composição" };

  const save = async () => {
    setBusy(true);
    setError(null);
    try {
      const attrs: Record<string, unknown> = { name: name.trim(), description: description.trim() || null };
      if (kind === "services") attrs.category = category;
      if (mode.kind === "create") {
        await api.post(`/${kind}`, { [key]: attrs, price: priceValue, ...(kind === "packs" ? { service_ids: serviceIds } : {}) });
      } else if (mode.kind === "edit") {
        await api.put(`/${kind}/${mode.item.id}`, { [key]: { ...attrs, lock_version: mode.item.lock_version } });
      } else if (mode.kind === "price") {
        await api.post(`/${kind}/${mode.item.id}/prices`, { price: priceValue, starts_on: startsOn });
      } else {
        await api.post(`/packs/${mode.item.id}/compositions`, { service_ids: serviceIds, starts_on: startsOn });
      }
      onSaved();
    } catch (e) {
      setError(e);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog open onClose={() => !busy && onClose()} fullWidth maxWidth="sm">
      <DialogTitle>{titles[mode.kind]}</DialogTitle>
      <DialogContent>
        <Stack spacing={2} sx={{ mt: 1 }}>
          <ErrorAlert error={error} />
          {(mode.kind === "create" || mode.kind === "edit") && (
            <>
              <TextField label="Nome" value={name} onChange={(e) => setName(e.target.value)} required error={!!fields.name} helperText={fields.name?.join(" ")} />
              <TextField label="Descrição" value={description} onChange={(e) => setDescription(e.target.value)} multiline minRows={2} />
              {kind === "services" && (
                <TextField select label="Categoria" value={category} onChange={(e) => setCategory(e.target.value)}>
                  <MenuItem value="channel">Canal</MenuItem>
                  <MenuItem value="addon">Complemento</MenuItem>
                </TextField>
              )}
            </>
          )}
          {needsPrice && (
            <TextField label="Preço mensal (R$)" value={price} onChange={(e) => setPrice(e.target.value)} required inputMode="decimal"
              error={price !== "" && !priceValue} helperText={price !== "" && !priceValue ? "Use o formato 99,90." : "Valor em reais, com até 2 casas decimais."} />
          )}
          {(mode.kind === "price" || mode.kind === "composition") && (
            <TextField type="date" label="Vigente a partir de" value={startsOn} onChange={(e) => setStartsOn(e.target.value)}
              slotProps={{ inputLabel: { shrink: true } }}
              helperText="Contratos existentes mantêm o valor contratado; a nova versão vale para novas contratações e alterações." />
          )}
          {kind === "packs" && (mode.kind === "create" || mode.kind === "composition") && (
            <Box>
              <Typography variant="subtitle2" sx={{ mb: 1 }}>Serviços incluídos</Typography>
              <ServicePicker value={serviceIds} onChange={setServiceIds} />
            </Box>
          )}
        </Stack>
      </DialogContent>
      <DialogActions>
        <Button onClick={onClose} disabled={busy}>Cancelar</Button>
        <Button variant="contained" onClick={save}
          disabled={busy || (needsPrice && !priceValue) || ((mode.kind === "create" || mode.kind === "edit") && !name.trim()) ||
            (kind === "packs" && (mode.kind === "create" || mode.kind === "composition") && serviceIds.length === 0)}>
          {busy ? "Salvando…" : "Salvar"}
        </Button>
      </DialogActions>
    </Dialog>
  );
}

function HistoryDialog({ kind, item, onClose }: { kind: CatalogKind; item: CatalogItem; onClose: () => void }) {
  const { data, loading, error } = useResource<CatalogItem>(`/${kind}/${item.id}`);
  return (
    <Dialog open onClose={onClose} fullWidth maxWidth="sm">
      <DialogTitle>Histórico de {item.name}</DialogTitle>
      <DialogContent>
        <AsyncState loading={loading} error={error}>
          <Typography variant="subtitle2">Preços</Typography>
          <Table size="small" sx={{ mb: 2 }}>
            <TableHead><TableRow><TableCell>Valor</TableCell><TableCell>Início</TableCell><TableCell>Fim</TableCell></TableRow></TableHead>
            <TableBody>
              {data?.price_versions?.map((v) => (
                <TableRow key={v.id}><TableCell>{formatMoney(v.amount)}</TableCell><TableCell>{formatDate(v.starts_on)}</TableCell><TableCell>{formatDate(v.ends_on)}</TableCell></TableRow>
              ))}
            </TableBody>
          </Table>
          {data?.compositions && (
            <>
              <Typography variant="subtitle2">Composições</Typography>
              <Table size="small">
                <TableHead><TableRow><TableCell>Versão</TableCell><TableCell>Vigência</TableCell><TableCell>Serviços</TableCell></TableRow></TableHead>
                <TableBody>
                  {data.compositions.map((c) => (
                    <TableRow key={c.version}>
                      <TableCell>{c.version}</TableCell>
                      <TableCell>{formatDate(c.starts_on)} – {formatDate(c.ends_on)}</TableCell>
                      <TableCell>{c.services.map((s) => s.name).join(", ")}</TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </>
          )}
        </AsyncState>
      </DialogContent>
      <DialogActions><Button onClick={onClose}>Fechar</Button></DialogActions>
    </Dialog>
  );
}

export function CatalogPage({ kind }: { kind: CatalogKind }) {
  const { can } = useAuth();
  const notify = useToast();
  const admin = can("admin");
  const staff = can("admin", "attendant");
  const [q, setQ] = useState("");
  const [status, setStatus] = useState(staff ? "" : "active");
  const [page, setPage] = useState(1);
  const [mode, setMode] = useState<DialogMode | null>(null);
  const [confirm, setConfirm] = useState<{ item: CatalogItem; action: "archive" | "restore" | "delete" } | null>(null);
  const query = useDebounced(q);
  const { data, error, loading, reload } = useResource<Page<CatalogItem>>(`/${kind}`, { q: query, status, page, per_page: 24 });
  const meta = TITLES[kind];

  const runConfirm = async () => {
    if (!confirm) return;
    const { item, action } = confirm;
    if (action === "delete") await api.del(`/${kind}/${item.id}`);
    else await api.post(`/${kind}/${item.id}/${action}`);
    notify(action === "delete" ? "Item excluído." : action === "archive" ? "Item arquivado." : "Item reativado.");
    reload();
  };

  return (
    <>
      <PageHeader title={meta.title} subtitle={meta.subtitle}
        actions={admin && <Button variant="contained" startIcon={<Add />} onClick={() => setMode({ kind: "create" })}>Novo {meta.singular}</Button>} />
      <Stack direction={{ xs: "column", sm: "row" }} spacing={2} sx={{ mb: 2 }}>
        <TextField label="Buscar" value={q} onChange={(e) => { setQ(e.target.value); setPage(1); }} />
        {staff && (
          <TextField select label="Situação" value={status} onChange={(e) => { setStatus(e.target.value); setPage(1); }} sx={{ minWidth: 180, maxWidth: { sm: 220 } }}>
            <MenuItem value="">Todos</MenuItem><MenuItem value="active">Ativos</MenuItem><MenuItem value="archived">Arquivados</MenuItem>
          </TextField>
        )}
      </Stack>
      <AsyncState loading={loading && !data} error={error} onRetry={reload} empty={data?.data.length === 0}>
        <Grid container spacing={2}>
          {data?.data.map((item) => (
            <Grid key={item.id} size={{ xs: 12, sm: 6, lg: 4 }}>
              <Card sx={{ height: "100%", display: "flex", flexDirection: "column" }}>
                <CardContent sx={{ flexGrow: 1 }}>
                  <Stack direction="row" spacing={1} sx={{ justifyContent: "space-between", alignItems: "flex-start" }}>
                    <Typography variant="h3" component="h2">{item.name}</Typography>
                    {item.status !== "active" && <StatusChip group="catalog" value={item.status} />}
                  </Stack>
                  <Typography variant="h2" component="p" color="primary" sx={{ my: 1 }}>
                    {formatMoney(item.price)}<Typography component="span" color="text.secondary"> /mês</Typography>
                  </Typography>
                  {item.category && <Chip size="small" label={label("category", item.category)} sx={{ mb: 1 }} />}
                  {item.description && <Typography variant="body2" color="text.secondary">{item.description}</Typography>}
                  {item.services && (
                    <Typography variant="body2" sx={{ mt: 1 }}>
                      Inclui: {item.services.map((s) => s.name).join(", ") || "—"}
                    </Typography>
                  )}
                </CardContent>
                {staff && (
                  <CardActions sx={{ flexWrap: "wrap" }}>
                    <Button size="small" onClick={() => setMode({ kind: "history", item })}>Histórico</Button>
                    {admin && (
                      <>
                        <Button size="small" onClick={() => setMode({ kind: "edit", item })}>Editar</Button>
                        <Button size="small" onClick={() => setMode({ kind: "price", item })}>Preço</Button>
                        {kind === "packs" && <Button size="small" onClick={() => setMode({ kind: "composition", item })}>Composição</Button>}
                        {item.status === "active"
                          ? <Button size="small" color="warning" onClick={() => setConfirm({ item, action: "archive" })}>Arquivar</Button>
                          : <Button size="small" onClick={() => setConfirm({ item, action: "restore" })}>Reativar</Button>}
                        <Button size="small" color="error" onClick={() => setConfirm({ item, action: "delete" })}>Excluir</Button>
                      </>
                    )}
                  </CardActions>
                )}
              </Card>
            </Grid>
          ))}
        </Grid>
        <Pager page={page} totalPages={data?.meta.total_pages ?? 1} onChange={setPage} />
      </AsyncState>
      {mode?.kind === "history" && <HistoryDialog kind={kind} item={mode.item} onClose={() => setMode(null)} />}
      {mode && mode.kind !== "history" && (
        <ItemDialog kind={kind} mode={mode} onClose={() => setMode(null)} onSaved={() => { setMode(null); notify("Catálogo atualizado."); reload(); }} />
      )}
      <ConfirmDialog open={!!confirm} danger={confirm?.action !== "restore"}
        title={confirm?.action === "delete" ? "Excluir item" : confirm?.action === "archive" ? "Arquivar item" : "Reativar item"}
        description={confirm?.action === "delete"
          ? "Só é possível excluir itens que nunca foram contratados. Itens com histórico devem ser arquivados."
          : confirm?.action === "archive" ? "O item deixa de ser oferecido em novas contratações. Contratos atuais não são alterados." : undefined}
        onClose={() => setConfirm(null)} onConfirm={runConfirm} />
    </>
  );
}
