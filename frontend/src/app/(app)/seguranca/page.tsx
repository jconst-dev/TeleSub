"use client";

import { Button, Card, CardContent, Chip, Grid, Stack, Table, TableBody, TableCell, TableHead, TableRow, TextField, Typography } from "@mui/material";
import { useRouter } from "next/navigation";
import { useState, type FormEvent } from "react";
import { AsyncState, ErrorAlert, PageHeader } from "@/components/Common";
import { useToast } from "@/components/Feedback";
import { api } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatDateTime } from "@/lib/format";
import { useResource } from "@/lib/useResource";

type SessionRow = { id: number; current: boolean; ip_address: string | null; user_agent: string | null; created_at: string; last_seen_at: string; expires_at: string };
const MIN_PASSWORD = 12;

export default function SecurityPage() {
  const notify = useToast();
  const router = useRouter();
  const { refresh } = useAuth();
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [confirm, setConfirm] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>(null);
  const [revokeError, setRevokeError] = useState<unknown>(null);
  const sessions = useResource<{ data: SessionRow[] }>("/auth/sessions");

  const mismatch = confirm !== "" && confirm !== next;
  const tooShort = next !== "" && next.length < MIN_PASSWORD;

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await api.put("/auth/password", { current_password: current, new_password: next });
      setCurrent(""); setNext(""); setConfirm("");
      notify("Senha alterada. As outras sessões foram encerradas.");
      sessions.reload();
    } catch (err) {
      setError(err);
    } finally {
      setBusy(false);
    }
  };

  const revoke = async (s: SessionRow) => {
    setRevokeError(null);
    try {
      await api.del(`/auth/sessions/${s.id}`);
    } catch (err) {
      setRevokeError(err);
      return;
    }
    if (s.current) {
      await refresh();
      router.replace("/login");
    } else {
      sessions.reload();
    }
  };

  return (
    <>
      <PageHeader title="Senha e sessões" />
      <Grid container spacing={2}>
        <Grid size={{ xs: 12, md: 5 }}>
          <Card><CardContent>
            <Typography variant="h3" component="h2" sx={{ mb: 2 }}>Alterar senha</Typography>
            <Stack component="form" spacing={2} onSubmit={submit}>
              <ErrorAlert error={error} />
              <TextField type="password" label="Senha atual" autoComplete="current-password" value={current} onChange={(e) => setCurrent(e.target.value)} required />
              <TextField type="password" label="Nova senha" autoComplete="new-password" value={next} onChange={(e) => setNext(e.target.value)} required
                error={tooShort} helperText={`Mínimo de ${MIN_PASSWORD} caracteres.`} />
              <TextField type="password" label="Confirmar nova senha" autoComplete="new-password" value={confirm} onChange={(e) => setConfirm(e.target.value)} required
                error={mismatch} helperText={mismatch ? "As senhas não conferem." : " "} />
              <Button type="submit" variant="contained" disabled={busy || !current || !next || tooShort || mismatch || confirm === ""} sx={{ alignSelf: "flex-start" }}>Alterar senha</Button>
            </Stack>
          </CardContent></Card>
        </Grid>
        <Grid size={{ xs: 12, md: 7 }}>
          <Card><CardContent>
            <Typography variant="h3" component="h2" sx={{ mb: 2 }}>Sessões ativas</Typography>
            <ErrorAlert error={revokeError} />
            <AsyncState loading={sessions.loading} error={sessions.error} onRetry={sessions.reload}>
              <Table size="small">
                <TableHead><TableRow><TableCell>Dispositivo</TableCell><TableCell>Último uso</TableCell><TableCell /></TableRow></TableHead>
                <TableBody>
                  {sessions.data?.data.map((s) => (
                    <TableRow key={s.id}>
                      <TableCell sx={{ wordBreak: "break-word" }}>
                        {s.user_agent?.slice(0, 80) ?? "Desconhecido"} {s.current && <Chip size="small" color="primary" label="Esta sessão" />}
                        <Typography variant="caption" component="div" color="text.secondary">IP {s.ip_address ?? "—"} · expira {formatDateTime(s.expires_at)}</Typography>
                      </TableCell>
                      <TableCell>{formatDateTime(s.last_seen_at)}</TableCell>
                      <TableCell><Button size="small" color="error" onClick={() => revoke(s)}>Encerrar</Button></TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </AsyncState>
          </CardContent></Card>
        </Grid>
      </Grid>
    </>
  );
}
