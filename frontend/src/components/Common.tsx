"use client";

import {
  Alert, Box, Button, Chip, CircularProgress, Dialog, DialogActions, DialogContent, DialogContentText,
  DialogTitle, Pagination, Stack, TextField, Typography, type ChipProps,
} from "@mui/material";
import { useState, type ReactNode } from "react";
import { ApiError, errorMessage } from "@/lib/api";
import { label, LABELS } from "@/lib/format";

export function PageHeader({ title, subtitle, actions }: { title: string; subtitle?: string; actions?: ReactNode }) {
  return (
    <Stack direction={{ xs: "column", sm: "row" }} spacing={2} sx={{ mb: 3, justifyContent: "space-between", alignItems: { sm: "center" } }}>
      <Box>
        <Typography variant="h1" component="h1">{title}</Typography>
        {subtitle && <Typography color="text.secondary" sx={{ mt: 0.5 }}>{subtitle}</Typography>}
      </Box>
      {actions && <Stack direction="row" spacing={1} sx={{ flexWrap: "wrap", rowGap: 1 }}>{actions}</Stack>}
    </Stack>
  );
}

export function ErrorAlert({ error, onRetry }: { error: unknown; onRetry?: () => void }) {
  if (!error) return null;
  const requestId = error instanceof ApiError ? error.requestId : undefined;
  return (
    <Alert severity="error" sx={{ mb: 2 }} action={onRetry && <Button color="inherit" size="small" onClick={onRetry}>Tentar novamente</Button>}>
      {errorMessage(error)}
      {requestId && <Typography variant="caption" component="div">Protocolo: {requestId}</Typography>}
    </Alert>
  );
}

/** Loading / error / empty wrapper for a fetched resource. */
export function AsyncState({ loading, error, empty, onRetry, children, emptyText = "Nenhum registro encontrado." }: {
  loading: boolean; error: unknown; empty?: boolean; onRetry?: () => void; children: ReactNode; emptyText?: string;
}) {
  if (error) return <ErrorAlert error={error} onRetry={onRetry} />;
  if (loading) {
    return (
      <Box sx={{ display: "flex", justifyContent: "center", py: 6 }} role="status" aria-live="polite">
        <CircularProgress aria-label="Carregando" />
      </Box>
    );
  }
  if (empty) return <Typography color="text.secondary" sx={{ py: 4, textAlign: "center" }}>{emptyText}</Typography>;
  return <>{children}</>;
}

const COLORS: Record<string, ChipProps["color"]> = {
  active: "success", paid: "success", succeeded: "success", applied: "success",
  pending: "warning", open: "info", scheduled: "info", suspended: "warning", overdue: "error",
  failed: "error", canceled: "default", void: "default", archived: "default", inactive: "default", disabled: "default",
  draft: "default", discarded: "default",
};

export function StatusChip({ group, value }: { group: keyof typeof LABELS; value: string }) {
  return <Chip size="small" color={COLORS[value] ?? "default"} label={label(group, value)} variant={COLORS[value] === "default" ? "outlined" : "filled"} />;
}

export function Pager({ page, totalPages, onChange }: { page: number; totalPages: number; onChange: (p: number) => void }) {
  if (totalPages <= 1) return null;
  return (
    <Box sx={{ display: "flex", justifyContent: "center", mt: 2 }}>
      <Pagination count={totalPages} page={page} onChange={(_, p) => onChange(p)} color="primary" />
    </Box>
  );
}

/** Confirmation dialog with optional reason field; shows the API error inline. */
export function ConfirmDialog({ open, title, description, confirmLabel = "Confirmar", danger, withReason, reasonRequired, onClose, onConfirm, children }: {
  open: boolean; title: string; description?: ReactNode; confirmLabel?: string; danger?: boolean; withReason?: boolean;
  reasonRequired?: boolean; onClose: () => void; onConfirm: (reason: string) => Promise<void>; children?: ReactNode;
}) {
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>(null);

  const close = () => {
    if (busy) return;
    setReason("");
    setError(null);
    onClose();
  };

  const submit = async () => {
    setBusy(true);
    setError(null);
    try {
      await onConfirm(reason.trim());
      setReason("");
      onClose();
    } catch (e) {
      setError(e);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog open={open} onClose={close} fullWidth maxWidth="sm">
      <DialogTitle>{title}</DialogTitle>
      <DialogContent>
        {description && <DialogContentText sx={{ mb: 2 }}>{description}</DialogContentText>}
        {children}
        {withReason && (
          <TextField label={reasonRequired ? "Motivo (obrigatório)" : "Motivo"} value={reason} onChange={(e) => setReason(e.target.value)}
            multiline minRows={2} slotProps={{ htmlInput: { maxLength: 500 } }} sx={{ mt: 1 }} />
        )}
        <Box sx={{ mt: 2 }}><ErrorAlert error={error} /></Box>
      </DialogContent>
      <DialogActions>
        <Button onClick={close} disabled={busy}>Voltar</Button>
        <Button variant="contained" color={danger ? "error" : "primary"} onClick={submit}
          disabled={busy || (reasonRequired && !reason.trim())}>
          {busy ? "Processando…" : confirmLabel}
        </Button>
      </DialogActions>
    </Dialog>
  );
}

export function KeyValue({ items }: { items: [string, ReactNode][] }) {
  return (
    <Box component="dl" sx={{ display: "grid", gridTemplateColumns: { xs: "1fr", sm: "200px 1fr" }, columnGap: 2, rowGap: 1, m: 0 }}>
      {items.map(([k, v]) => (
        <Box key={k} sx={{ display: "contents" }}>
          <Typography component="dt" color="text.secondary">{k}</Typography>
          <Typography component="dd" sx={{ m: 0, mb: { xs: 1, sm: 0 } }}>{v}</Typography>
        </Box>
      ))}
    </Box>
  );
}
