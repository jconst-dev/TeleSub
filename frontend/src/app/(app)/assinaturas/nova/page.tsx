"use client";

import { Autocomplete, Button, Card, CardContent, FormControlLabel, Grid, Stack, Switch, TextField } from "@mui/material";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useMemo, useState } from "react";
import { ErrorAlert, PageHeader } from "@/components/Common";
import { useToast } from "@/components/Feedback";
import { emptySelection, QuoteCard, SelectionForm, selectionPayload, useQuote, type Selection } from "@/components/Selection";
import { api, newIdempotencyKey } from "@/lib/api";
import { useDebounced } from "@/lib/useDebounced";
import { useResource } from "@/lib/useResource";
import type { Customer, Page, Subscription } from "@/lib/types";

function NewSubscription() {
  const router = useRouter();
  const notify = useToast();
  const presetId = Number(useSearchParams().get("customer_id")) || null;
  const [customer, setCustomer] = useState<Customer | null>(null);
  const [search, setSearch] = useState("");
  const [selection, setSelection] = useState<Selection>(emptySelection);
  const [discountCode, setDiscountCode] = useState("");
  const [activate, setActivate] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>(null);
  // One key per attempt: a double click or a retry after a timeout replays the same request.
  const idempotencyKey = useMemo(() => newIdempotencyKey(), [selection, customer, discountCode, activate]); // eslint-disable-line react-hooks/exhaustive-deps

  const preset = useResource<Customer>(presetId && !customer ? `/customers/${presetId}` : null);
  const chosen = customer ?? preset.data;
  const q = useDebounced(search);
  const customers = useResource<Page<Customer>>("/customers", { q, status: "active", per_page: 20 });
  const code = useDebounced(discountCode.trim(), 500);
  const { quote, error: quoteError, loading: quoting } = useQuote(selection, code);

  const submit = async () => {
    if (!chosen || !quote) return;
    setBusy(true);
    setError(null);
    try {
      const sub = await api.post<Subscription>("/subscriptions", {
        customer_id: chosen.id, ...selectionPayload(selection), discount_code: code || undefined,
        activate, quote_fingerprint: quote.fingerprint,
      }, idempotencyKey);
      notify(activate ? "Assinatura criada e ativada." : "Assinatura criada como pendente.");
      router.push(`/assinaturas/${sub.id}`);
    } catch (e) {
      setError(e);
      setBusy(false);
    }
  };

  return (
    <>
      <PageHeader title="Nova assinatura" subtitle="O valor é calculado pelo servidor com os preços vigentes" />
      <Grid container spacing={3}>
        <Grid size={{ xs: 12, md: 7 }}>
          <Card>
            <CardContent>
              <Stack spacing={3}>
                <Autocomplete options={customers.data?.data ?? []} value={chosen ?? null}
                  getOptionLabel={(c) => `${c.name} — ${c.email}`} isOptionEqualToValue={(a, b) => a.id === b.id}
                  onChange={(_, c) => setCustomer(c)} onInputChange={(_, v) => setSearch(v)} filterOptions={(x) => x}
                  loading={customers.loading} noOptionsText="Nenhum cliente ativo encontrado"
                  renderInput={(params) => <TextField {...params} label="Cliente" required />} />
                <SelectionForm value={selection} onChange={setSelection} />
                <TextField label="Código de desconto" value={discountCode} onChange={(e) => setDiscountCode(e.target.value.toUpperCase())}
                  helperText="Opcional. Validado pelo servidor na cotação." />
                <FormControlLabel control={<Switch checked={activate} onChange={(e) => setActivate(e.target.checked)} />}
                  label="Ativar agora (o primeiro ciclo começa hoje e a primeira fatura é emitida)" />
              </Stack>
            </CardContent>
          </Card>
        </Grid>
        <Grid size={{ xs: 12, md: 5 }}>
          <Stack spacing={2} sx={{ position: { md: "sticky" }, top: { md: 88 } }}>
            <QuoteCard quote={quote} error={quoteError} loading={quoting} />
            <ErrorAlert error={error} />
            <Button variant="contained" size="large" onClick={submit} disabled={busy || !chosen || !quote || quoting}>
              {busy ? "Contratando…" : "Confirmar contratação"}
            </Button>
          </Stack>
        </Grid>
      </Grid>
    </>
  );
}

export default function Page() {
  return <Suspense><NewSubscription /></Suspense>;
}
