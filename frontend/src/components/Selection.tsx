"use client";

import {
  Alert, Box, Card, CardContent, Checkbox, Divider, FormControl, FormControlLabel, FormGroup, FormLabel, MenuItem,
  Radio, RadioGroup, Stack, Table, TableBody, TableCell, TableRow, TextField, Typography,
} from "@mui/material";
import { useEffect, useState } from "react";
import { api } from "@/lib/api";
import { formatDateTime, formatMoney } from "@/lib/format";
import { useResource } from "@/lib/useResource";
import type { CatalogItem, Page, Quote } from "@/lib/types";
import { ErrorAlert } from "./Common";

export type Selection = { baseKind: "plan" | "pack"; baseId: number | null; extraIds: number[] };
export const emptySelection: Selection = { baseKind: "plan", baseId: null, extraIds: [] };

export function selectionPayload(s: Selection) {
  return {
    plan_id: s.baseKind === "plan" ? s.baseId : null,
    pack_id: s.baseKind === "pack" ? s.baseId : null,
    extra_ids: s.extraIds,
  };
}

/** Base product (plan XOR pack) plus optional extras, from the active catalog. */
export function SelectionForm({ value, onChange }: { value: Selection; onChange: (s: Selection) => void }) {
  const opts = { status: "active", per_page: 100 };
  const plans = useResource<Page<CatalogItem>>("/plans", opts);
  const packs = useResource<Page<CatalogItem>>("/packs", opts);
  const services = useResource<Page<CatalogItem>>("/services", opts);
  const bases = value.baseKind === "plan" ? plans.data?.data : packs.data?.data;
  const selectedPack = value.baseKind === "pack" ? packs.data?.data.find((p) => p.id === value.baseId) : undefined;
  const included = new Set(selectedPack?.services?.map((s) => s.id) ?? []);

  return (
    <Stack spacing={2}>
      <ErrorAlert error={plans.error ?? packs.error ?? services.error} />
      <FormControl>
        <FormLabel id="base-kind">Produto base</FormLabel>
        <RadioGroup row aria-labelledby="base-kind" value={value.baseKind}
          onChange={(e) => onChange({ ...value, baseKind: e.target.value as "plan" | "pack", baseId: null })}>
          <FormControlLabel value="plan" control={<Radio />} label="Plano" />
          <FormControlLabel value="pack" control={<Radio />} label="Pacote" />
        </RadioGroup>
      </FormControl>
      <TextField select label={value.baseKind === "plan" ? "Plano" : "Pacote"} value={value.baseId ?? ""}
        onChange={(e) => onChange({ ...value, baseId: Number(e.target.value) || null })}>
        {(bases ?? []).map((b) => (
          <MenuItem key={b.id} value={b.id}>{b.name} — {formatMoney(b.price)}</MenuItem>
        ))}
      </TextField>
      {selectedPack?.services && (
        <Typography variant="body2" color="text.secondary">Inclui: {selectedPack.services.map((s) => s.name).join(", ")}</Typography>
      )}
      <Box>
        <FormLabel component="legend">Serviços adicionais</FormLabel>
        <FormGroup>
          {(services.data?.data ?? []).map((s) => (
            <FormControlLabel key={s.id}
              label={`${s.name} (${formatMoney(s.price)})${included.has(s.id) ? " — já incluído no pacote" : ""}`}
              control={<Checkbox checked={value.extraIds.includes(s.id)}
                onChange={(e) => onChange({ ...value, extraIds: e.target.checked ? [...value.extraIds, s.id] : value.extraIds.filter((id) => id !== s.id) })} />} />
          ))}
        </FormGroup>
      </Box>
    </Stack>
  );
}

/** Server-side quote for the current selection; the UI never computes totals itself. */
export function useQuote(selection: Selection, discountCode?: string) {
  const [result, setResult] = useState<{ key: string; quote: Quote | null; error: unknown } | null>(null);
  const key = JSON.stringify([selection, discountCode]);

  useEffect(() => {
    const [sel, code] = JSON.parse(key) as [Selection, string | undefined];
    if (!sel.baseId) return;
    let cancelled = false;
    const t = setTimeout(() => {
      api.post<Quote>("/quote", { ...selectionPayload(sel), discount_code: code || undefined })
        .then((quote) => { if (!cancelled) setResult({ key, quote, error: null }); })
        .catch((error) => { if (!cancelled) setResult({ key, quote: null, error }); });
    }, 250);
    return () => { cancelled = true; clearTimeout(t); };
  }, [key]);

  if (!selection.baseId) return { quote: null, error: null, loading: false };
  const settled = result?.key === key;
  return { quote: settled ? result.quote : null, error: settled ? result.error : null, loading: !settled };
}

export function QuoteCard({ quote, error, loading }: { quote: Quote | null; error: unknown; loading: boolean }) {
  return (
    <Card aria-live="polite">
      <CardContent>
        <Typography variant="h3" component="h2" sx={{ mb: 1 }}>Resumo mensal</Typography>
        <ErrorAlert error={error} />
        {!quote && !error && <Typography color="text.secondary">{loading ? "Calculando…" : "Escolha um plano ou pacote."}</Typography>}
        {quote && (
          <>
            {quote.redundant_extras.length > 0 && (
              <Alert severity="warning" sx={{ mb: 1 }}>
                Já incluído no pacote: {quote.redundant_extras.map((r) => r.name).join(", ")}. Remova para não pagar duas vezes.
              </Alert>
            )}
            <Table size="small">
              <TableBody>
                {quote.lines.map((l, i) => (
                  <TableRow key={i}><TableCell>{l.description}</TableCell><TableCell align="right">{formatMoney(l.amount)}</TableCell></TableRow>
                ))}
              </TableBody>
            </Table>
            <Divider sx={{ my: 1 }} />
            <Stack spacing={0.5}>
              <Row k="Subtotal" v={formatMoney(quote.subtotal)} />
              {quote.discount.cents > 0 && <Row k="Desconto" v={`− ${formatMoney(quote.discount)}`} />}
              <Row k="Total mensal" v={formatMoney(quote.total)} strong />
            </Stack>
            <Typography variant="caption" color="text.secondary" component="p" sx={{ mt: 1 }}>
              {quote.notice} Cotação válida até {formatDateTime(quote.valid_until)}.
            </Typography>
          </>
        )}
      </CardContent>
    </Card>
  );
}

function Row({ k, v, strong }: { k: string; v: string; strong?: boolean }) {
  return (
    <Stack direction="row" sx={{ justifyContent: "space-between" }}>
      <Typography sx={{ fontWeight: strong ? 700 : 400 }}>{k}</Typography>
      <Typography sx={{ fontWeight: strong ? 700 : 400 }}>{v}</Typography>
    </Stack>
  );
}
