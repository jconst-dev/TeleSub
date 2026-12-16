"use client";

import { Button, Card, FormControlLabel, List, ListItem, ListItemButton, ListItemText, Stack, Switch, Typography } from "@mui/material";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { AsyncState, PageHeader, Pager } from "@/components/Common";
import { api } from "@/lib/api";
import { formatDateTime } from "@/lib/format";
import { useResource } from "@/lib/useResource";
import type { Notification, Page } from "@/lib/types";

function linkFor(n: Notification): string | null {
  const d = n.data ?? {};
  if (typeof d.invoice_id === "number") return `/faturas/${d.invoice_id}`;
  if (typeof d.subscription_id === "number") return `/assinaturas/${d.subscription_id}`;
  return null;
}

export default function NotificationsPage() {
  const router = useRouter();
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [page, setPage] = useState(1);
  const { data, error, loading, reload } = useResource<Page<Notification> & { meta: { unread: number } }>("/notifications", { unread: unreadOnly ? "true" : undefined, page });

  const open = async (n: Notification) => {
    if (!n.read_at) await api.post(`/notifications/${n.id}/read`).catch(() => {});
    const href = linkFor(n);
    if (href) router.push(href);
    else reload();
  };

  return (
    <>
      <PageHeader title="Notificações" subtitle={data ? `${data.meta.unread} não lida(s)` : undefined}
        actions={<Button onClick={async () => { await api.post("/notifications/read_all"); reload(); }} disabled={!data?.meta.unread}>Marcar todas como lidas</Button>} />
      <FormControlLabel control={<Switch checked={unreadOnly} onChange={(e) => { setUnreadOnly(e.target.checked); setPage(1); }} />} label="Somente não lidas" sx={{ mb: 2 }} />
      <AsyncState loading={loading && !data} error={error} onRetry={reload} empty={data?.data.length === 0} emptyText="Nenhuma notificação.">
        <Card>
          <List disablePadding>
            {data?.data.map((n) => (
              <ListItem key={n.id} disablePadding divider>
                <ListItemButton onClick={() => open(n)} sx={{ bgcolor: n.read_at ? undefined : "action.hover" }}>
                  <ListItemText
                    primary={<Stack direction="row" spacing={1} sx={{ justifyContent: "space-between" }}>
                      <Typography sx={{ fontWeight: n.read_at ? 400 : 700 }}>{n.title}</Typography>
                      <Typography variant="caption" color="text.secondary" sx={{ whiteSpace: "nowrap" }}>{formatDateTime(n.created_at)}</Typography>
                    </Stack>}
                    secondary={n.body} />
                </ListItemButton>
              </ListItem>
            ))}
          </List>
        </Card>
        <Pager page={page} totalPages={data?.meta.total_pages ?? 1} onChange={setPage} />
      </AsyncState>
    </>
  );
}
