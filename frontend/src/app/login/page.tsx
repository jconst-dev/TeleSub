"use client";

import LiveTv from "@mui/icons-material/LiveTv";
import { Alert, Box, Button, Card, CardContent, Stack, TextField, Typography } from "@mui/material";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useEffect, useState, type FormEvent } from "react";
import { ApiError } from "@/lib/api";
import { homeFor, useAuth } from "@/lib/auth";
import { safeNext } from "@/lib/redirect";

function LoginForm() {
  const { user, login } = useAuth();
  const router = useRouter();
  const next = safeNext(useSearchParams().get("next"));
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (user) router.replace(next ?? homeFor(user.role));
  }, [user, next, router]);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await login(email.trim(), password);
    } catch (err) {
      if (err instanceof ApiError && err.code === "rate_limited") setError("Muitas tentativas. Aguarde alguns minutos e tente novamente.");
      else if (err instanceof ApiError && err.status === 401) setError("E-mail ou senha inválidos.");
      else setError(err instanceof Error ? err.message : "Falha ao entrar.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <Box component="main" sx={{ minHeight: "100vh", display: "grid", placeItems: "center", p: 2, bgcolor: "background.default" }}>
      <Card sx={{ width: "100%", maxWidth: 420 }}>
        <CardContent sx={{ p: { xs: 3, sm: 4 } }}>
          <Stack spacing={1} sx={{ alignItems: "center", mb: 3 }}>
            <LiveTv color="primary" sx={{ fontSize: 40 }} aria-hidden />
            <Typography variant="h1" component="h1">TeleSub</Typography>
            <Typography color="text.secondary">Acesse sua conta</Typography>
          </Stack>
          <Box component="form" onSubmit={submit} noValidate>
            <Stack spacing={2}>
              {error && <Alert severity="error" role="alert">{error}</Alert>}
              <TextField label="E-mail" type="email" autoComplete="username" value={email} required autoFocus
                onChange={(e) => setEmail(e.target.value)} size="medium" />
              <TextField label="Senha" type="password" autoComplete="current-password" value={password} required
                onChange={(e) => setPassword(e.target.value)} size="medium" />
              <Button type="submit" variant="contained" size="large" disabled={busy || !email || !password}>
                {busy ? "Entrando…" : "Entrar"}
              </Button>
            </Stack>
          </Box>
          <Typography variant="caption" color="text.secondary" component="p" sx={{ mt: 3, textAlign: "center" }}>
            Ambiente de demonstração. Nenhum pagamento real é processado.
          </Typography>
        </CardContent>
      </Card>
    </Box>
  );
}

export default function LoginPage() {
  return (
    <Suspense>
      <LoginForm />
    </Suspense>
  );
}
