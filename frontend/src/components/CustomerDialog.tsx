"use client";

import { Button, Dialog, DialogActions, DialogContent, DialogTitle, MenuItem, Stack, TextField } from "@mui/material";
import { useState } from "react";
import { api, ApiError } from "@/lib/api";
import type { Customer } from "@/lib/types";
import { ErrorAlert } from "./Common";

type Props = { open: boolean; customer?: Customer | null; onClose: () => void; onSaved: (c: Customer) => void };

export function CustomerDialog(props: Props) {
  // Remounting on open resets the form from the current record.
  return props.open ? <CustomerForm {...props} /> : null;
}

function CustomerForm({ customer, onClose, onSaved }: Props) {
  const [name, setName] = useState(customer?.name ?? "");
  const [email, setEmail] = useState(customer?.email ?? "");
  const [birthDate, setBirthDate] = useState(customer?.birth_date ?? "");
  const [status, setStatus] = useState<string>(customer?.status ?? "active");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>(null);

  const fields = error instanceof ApiError ? error.fieldErrors : {};
  const save = async () => {
    setBusy(true);
    setError(null);
    try {
      const payload: Record<string, unknown> = { name: name.trim(), email: email.trim(), status };
      if (birthDate) payload.birth_date = birthDate;
      const saved = customer
        ? await api.put<Customer>(`/customers/${customer.id}`, { customer: { ...payload, lock_version: customer.lock_version } })
        : await api.post<Customer>("/customers", { customer: payload });
      onSaved(saved);
    } catch (e) {
      setError(e);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog open onClose={() => !busy && onClose()} fullWidth maxWidth="sm">
      <DialogTitle>{customer ? "Editar cliente" : "Novo cliente"}</DialogTitle>
      <DialogContent>
        <Stack spacing={2} sx={{ mt: 1 }}>
          <ErrorAlert error={error} />
          <TextField label="Nome" value={name} onChange={(e) => setName(e.target.value)} required
            error={!!fields.name} helperText={fields.name?.join(" ")} slotProps={{ htmlInput: { maxLength: 120 } }} />
          <TextField label="E-mail" type="email" value={email} onChange={(e) => setEmail(e.target.value)} required
            error={!!fields.email} helperText={fields.email?.join(" ")} />
          <TextField label="Data de nascimento" type="date" value={birthDate} onChange={(e) => setBirthDate(e.target.value)}
            required={!customer?.legacy_age} slotProps={{ inputLabel: { shrink: true } }}
            error={!!fields.birth_date || !!fields.base}
            helperText={fields.birth_date?.join(" ") ?? fields.base?.join(" ") ??
              (customer?.legacy_age ? `Cadastro legado com idade informada (${customer.age} anos). Informe a data para atualizar.` : "É preciso ter 18 anos ou mais.")} />
          {customer && (
            <TextField select label="Situação" value={status} onChange={(e) => setStatus(e.target.value)}>
              <MenuItem value="active">Ativo</MenuItem>
              <MenuItem value="inactive">Inativo</MenuItem>
            </TextField>
          )}
        </Stack>
      </DialogContent>
      <DialogActions>
        <Button onClick={onClose} disabled={busy}>Cancelar</Button>
        <Button variant="contained" onClick={save} disabled={busy || !name.trim() || !email.trim()}>{busy ? "Salvando…" : "Salvar"}</Button>
      </DialogActions>
    </Dialog>
  );
}
