"use client";

import { Box, Card, Stack, Table, TableBody, TableCell, TableContainer, TableHead, TableRow, TextField } from "@mui/material";
import { useState } from "react";
import { AsyncState, PageHeader, Pager } from "@/components/Common";
import { formatDateTime, label } from "@/lib/format";
import { useDebounced } from "@/lib/useDebounced";
import { useResource } from "@/lib/useResource";
import type { AuditEvent, Page } from "@/lib/types";

export default function AuditPage() {
  const [action, setAction] = useState("");
  const [targetType, setTargetType] = useState("");
  const [page, setPage] = useState(1);
  const actionName = useDebounced(action.trim());
  const target = useDebounced(targetType.trim());
  const { data, error, loading, reload } = useResource<Page<AuditEvent>>("/admin/audit_events", { action_name: actionName, target_type: target, page, per_page: 50 });

  return (
    <>
      <PageHeader title="Auditoria" subtitle="Registro imutável de ações administrativas e financeiras" />
      <Stack direction={{ xs: "column", sm: "row" }} spacing={2} sx={{ mb: 2 }}>
        <TextField label="Ação (ex.: invoice.voided)" value={action} onChange={(e) => { setAction(e.target.value); setPage(1); }} />
        <TextField label="Tipo do alvo (ex.: Invoice)" value={targetType} onChange={(e) => { setTargetType(e.target.value); setPage(1); }} />
      </Stack>
      <AsyncState loading={loading && !data} error={error} onRetry={reload} empty={data?.data.length === 0}>
        <Card>
          <TableContainer>
            <Table size="small">
              <TableHead><TableRow><TableCell>Quando</TableCell><TableCell>Ação</TableCell><TableCell>Autor</TableCell><TableCell>Alvo</TableCell><TableCell>Detalhes</TableCell></TableRow></TableHead>
              <TableBody>
                {data?.data.map((e) => (
                  <TableRow key={e.id}>
                    <TableCell sx={{ whiteSpace: "nowrap" }}>{formatDateTime(e.created_at)}</TableCell>
                    <TableCell sx={{ fontFamily: "monospace" }}>{e.action}</TableCell>
                    <TableCell>{e.actor_id ? `#${e.actor_id} (${label("role", e.actor_role)})` : "Sistema"}</TableCell>
                    <TableCell>{e.target_type ? `${e.target_type} #${e.target_id}` : "—"}</TableCell>
                    <TableCell>
                      <Box component="code" sx={{ fontSize: 12, wordBreak: "break-all" }}>{Object.keys(e.metadata ?? {}).length ? JSON.stringify(e.metadata) : "—"}</Box>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </TableContainer>
        </Card>
        <Pager page={page} totalPages={data?.meta.total_pages ?? 1} onChange={setPage} />
      </AsyncState>
    </>
  );
}
