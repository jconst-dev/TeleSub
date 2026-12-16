"use client";

import Add from "@mui/icons-material/Add";
import {
  Autocomplete, Button, Card, Dialog, DialogActions, DialogContent, DialogTitle, MenuItem, Stack, Table, TableBody,
  TableCell, TableContainer, TableHead, TableRow, TextField,
} from "@mui/material";
import { useState } from "react";
import { AsyncState, ErrorAlert, PageHeader, Pager, StatusChip } from "@/components/Common";
import { useToast } from "@/components/Feedback";
import { api, ApiError } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatDateTime, label } from "@/lib/format";
import { useDebounced } from "@/lib/useDebounced";
import { useResource } from "@/lib/useResource";
import type { Customer, Page, User } from "@/lib/types";

const MIN_PASSWORD = 12;

type DialogProps = { open: boolean; user: User | null; onClose: () => void; onSaved: () => void };

function UserDialog(props: DialogProps) {
  return props.open ? <UserForm {...props} /> : null;
}

function UserForm({ open, user, onClose, onSaved }: DialogProps) {
  const [name, setName] = useState(user?.name ?? "");
  const [email, setEmail] = useState(user?.email ?? "");
  const [role, setRole] = useState<string>(user?.role ?? "attendant");
  const [status, setStatus] = useState<string>(user?.status ?? "active");
  const [password, setPassword] = useState("");
  const [customer, setCustomer] = useState<Customer | null>(null);
  const [search, setSearch] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>(null);
  const q = useDebounced(search);
  const customers = useResource<Page<Customer>>(open && !user && role === "customer" ? "/customers" : null, { q, per_page: 20 });

  const fields = error instanceof ApiError ? error.fieldErrors : {};
  const passwordInvalid = password !== "" && password.length < MIN_PASSWORD;
  const save = async () => {
    setBusy(true);
    setError(null);
    try {
      if (user) {
        await api.put(`/users/${user.id}`, { user: { name: name.trim(), role, status, ...(password ? { password } : {}) } });
      } else {
        await api.post("/users", { user: { name: name.trim(), email: email.trim(), role, password, customer_id: role === "customer" ? customer?.id : null } });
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
      <DialogTitle>{user ? "Editar conta" : "Nova conta de acesso"}</DialogTitle>
      <DialogContent>
        <Stack spacing={2} sx={{ mt: 1 }}>
          <ErrorAlert error={error} />
          <TextField label="Nome" value={name} onChange={(e) => setName(e.target.value)} required error={!!fields.name} helperText={fields.name?.join(" ")} />
          <TextField label="E-mail" type="email" value={email} onChange={(e) => setEmail(e.target.value)} disabled={!!user} required error={!!fields.email} helperText={fields.email?.join(" ")} />
          <TextField select label="Perfil" value={role} onChange={(e) => setRole(e.target.value)} disabled={user?.role === "customer"}>
            <MenuItem value="admin">Administrador</MenuItem>
            <MenuItem value="attendant">Atendente</MenuItem>
            {(!user || user.role === "customer") && <MenuItem value="customer">Cliente</MenuItem>}
          </TextField>
          {!user && role === "customer" && (
            <Autocomplete options={customers.data?.data ?? []} value={customer} getOptionLabel={(c) => `${c.name} — ${c.email}`}
              isOptionEqualToValue={(a, b) => a.id === b.id} onChange={(_, c) => setCustomer(c)} onInputChange={(_, v) => setSearch(v)}
              filterOptions={(x) => x} renderInput={(p) => <TextField {...p} label="Cliente vinculado" required error={!!fields.customer_id} helperText={fields.customer_id?.join(" ")} />} />
          )}
          {user && (
            <TextField select label="Situação" value={status} onChange={(e) => setStatus(e.target.value)}>
              <MenuItem value="active">Ativa</MenuItem><MenuItem value="disabled">Desativada (encerra as sessões)</MenuItem>
            </TextField>
          )}
          <TextField label={user ? "Nova senha (opcional)" : "Senha inicial"} type="password" autoComplete="new-password" value={password}
            onChange={(e) => setPassword(e.target.value)} required={!user}
            error={passwordInvalid || !!fields.password} helperText={fields.password?.join(" ") ?? `Mínimo de ${MIN_PASSWORD} caracteres.`} />
        </Stack>
      </DialogContent>
      <DialogActions>
        <Button onClick={onClose} disabled={busy}>Cancelar</Button>
        <Button variant="contained" onClick={save}
          disabled={busy || !name.trim() || passwordInvalid || (!user && (!email.trim() || !password || (role === "customer" && !customer)))}>Salvar</Button>
      </DialogActions>
    </Dialog>
  );
}

export default function AccountsPage() {
  const { user: me } = useAuth();
  const notify = useToast();
  const [role, setRole] = useState("");
  const [page, setPage] = useState(1);
  const [editing, setEditing] = useState<{ user: User | null } | null>(null);
  const { data, error, loading, reload } = useResource<Page<User>>("/users", { role, page });

  return (
    <>
      <PageHeader title="Contas de acesso" subtitle="Administradores, atendentes e clientes com login"
        actions={<Button variant="contained" startIcon={<Add />} onClick={() => setEditing({ user: null })}>Nova conta</Button>} />
      <TextField select label="Perfil" value={role} onChange={(e) => { setRole(e.target.value); setPage(1); }} sx={{ mb: 2, maxWidth: 220 }}>
        <MenuItem value="">Todos</MenuItem><MenuItem value="admin">Administradores</MenuItem>
        <MenuItem value="attendant">Atendentes</MenuItem><MenuItem value="customer">Clientes</MenuItem>
      </TextField>
      <AsyncState loading={loading && !data} error={error} onRetry={reload} empty={data?.data.length === 0}>
        <Card>
          <TableContainer>
            <Table>
              <TableHead><TableRow><TableCell>Nome</TableCell><TableCell>E-mail</TableCell><TableCell>Perfil</TableCell><TableCell>Último acesso</TableCell><TableCell>Situação</TableCell><TableCell /></TableRow></TableHead>
              <TableBody>
                {data?.data.map((u) => (
                  <TableRow key={u.id}>
                    <TableCell>{u.name}</TableCell><TableCell>{u.email}</TableCell><TableCell>{label("role", u.role)}</TableCell>
                    <TableCell>{formatDateTime(u.last_login_at)}</TableCell><TableCell><StatusChip group="user" value={u.status} /></TableCell>
                    <TableCell>{u.id !== me?.id && <Button size="small" onClick={() => setEditing({ user: u })}>Editar</Button>}</TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </TableContainer>
        </Card>
        <Pager page={page} totalPages={data?.meta.total_pages ?? 1} onChange={setPage} />
      </AsyncState>
      <UserDialog open={!!editing} user={editing?.user ?? null} onClose={() => setEditing(null)}
        onSaved={() => { setEditing(null); notify("Conta salva."); reload(); }} />
    </>
  );
}
