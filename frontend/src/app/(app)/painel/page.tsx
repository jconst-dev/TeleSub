"use client";

import Add from "@mui/icons-material/Add";
import { Button } from "@mui/material";
import Link from "next/link";
import { AsyncState, PageHeader } from "@/components/Common";
import { SummaryView } from "@/components/SummaryView";
import { useAuth } from "@/lib/auth";
import { useResource } from "@/lib/useResource";
import type { Summary } from "@/lib/types";

export default function DashboardPage() {
  const { user } = useAuth();
  const { data, error, loading, reload } = useResource<Summary>("/reports/summary");
  return (
    <>
      <PageHeader title={`Olá, ${user?.name.split(" ")[0] ?? ""}`} subtitle="Visão geral do mês corrente"
        actions={<Button component={Link} href="/assinaturas/nova" variant="contained" startIcon={<Add />}>Nova assinatura</Button>} />
      <AsyncState loading={loading} error={error} onRetry={reload}>{data && <SummaryView s={data} />}</AsyncState>
    </>
  );
}
