"use client";

import Add from "@mui/icons-material/Add";
import {
  Button, Card, MenuItem, Stack, Table, TableBody, TableCell, TableContainer, TableHead, TableRow, TextField,
} from "@mui/material";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { AsyncState, PageHeader, Pager, StatusChip } from "@/components/Common";
import { CustomerDialog } from "@/components/CustomerDialog";
import { useToast } from "@/components/Feedback";
import { useResource } from "@/lib/useResource";
import { useDebounced } from "@/lib/useDebounced";
import type { Customer, Page } from "@/lib/types";

export default function CustomersPage() {
  const router = useRouter();
  const notify = useToast();
  const [q, setQ] = useState("");
  const [status, setStatus] = useState("");
  const [page, setPage] = useState(1);
  const [creating, setCreating] = useState(false);
  const query = useDebounced(q);
  const { data, error, loading, reload } = useResource<Page<Customer>>("/customers", { q: query, status, page });

  return (
    <>
      <PageHeader title="Clientes" subtitle="Cadastro de assinantes"
        actions={<Button variant="contained" startIcon={<Add />} onClick={() => setCreating(true)}>Novo cliente</Button>} />
      <Stack direction={{ xs: "column", sm: "row" }} spacing={2} sx={{ mb: 2 }}>
        <TextField label="Buscar por nome ou e-mail" value={q} onChange={(e) => { setQ(e.target.value); setPage(1); }} />
        <TextField select label="Situação" value={status} onChange={(e) => { setStatus(e.target.value); setPage(1); }} sx={{ minWidth: 180, maxWidth: { sm: 220 } }}>
          <MenuItem value="">Todas</MenuItem>
          <MenuItem value="active">Ativos</MenuItem>
          <MenuItem value="inactive">Inativos</MenuItem>
        </TextField>
      </Stack>
      <AsyncState loading={loading && !data} error={error} onRetry={reload} empty={data?.data.length === 0}>
        <Card>
          <TableContainer>
            <Table>
              <TableHead>
                <TableRow><TableCell>Nome</TableCell><TableCell>E-mail</TableCell><TableCell>Idade</TableCell><TableCell>Situação</TableCell></TableRow>
              </TableHead>
              <TableBody>
                {data?.data.map((c) => (
                  <TableRow key={c.id} hover>
                    <TableCell><Link href={`/clientes/${c.id}`}>{c.name}</Link></TableCell>
                    <TableCell>{c.email}</TableCell>
                    <TableCell>{c.age ?? "—"}{c.legacy_age ? " (legado)" : ""}</TableCell>
                    <TableCell><StatusChip group="customer" value={c.status} /></TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </TableContainer>
        </Card>
        <Pager page={page} totalPages={data?.meta.total_pages ?? 1} onChange={setPage} />
      </AsyncState>
      <CustomerDialog open={creating} onClose={() => setCreating(false)}
        onSaved={(c) => { setCreating(false); notify("Cliente cadastrado."); router.push(`/clientes/${c.id}`); }} />
    </>
  );
}
