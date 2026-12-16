"use client";

import { Card, Table, TableBody, TableCell, TableContainer, TableHead, TableRow } from "@mui/material";
import Link from "next/link";
import { formatDate, formatMoney } from "@/lib/format";
import type { Invoice, SubscriptionSummary } from "@/lib/types";
import { StatusChip } from "./Common";

export function SubscriptionsTable({ rows, showCustomer = true }: { rows: SubscriptionSummary[]; showCustomer?: boolean }) {
  return (
    <Card>
      <TableContainer>
        <Table>
          <TableHead>
            <TableRow>
              <TableCell>Contrato</TableCell>
              {showCustomer && <TableCell>Cliente</TableCell>}
              <TableCell>Base</TableCell><TableCell align="right">Mensal</TableCell>
              <TableCell>Fim do ciclo</TableCell><TableCell>Situação</TableCell>
            </TableRow>
          </TableHead>
          <TableBody>
            {rows.map((s) => (
              <TableRow key={s.id} hover>
                <TableCell><Link href={`/assinaturas/${s.id}`}>#{s.id}</Link>{s.legacy_migrated ? " · legado" : ""}</TableCell>
                {showCustomer && <TableCell>{s.customer_name}</TableCell>}
                <TableCell>{s.base?.name ?? "—"}</TableCell>
                <TableCell align="right">{formatMoney(s.recurring)}</TableCell>
                <TableCell>{formatDate(s.current_period_end)}</TableCell>
                <TableCell><StatusChip group="subscription" value={s.status} /></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </TableContainer>
    </Card>
  );
}

export function InvoicesTable({ rows }: { rows: Invoice[] }) {
  return (
    <Card>
      <TableContainer>
        <Table>
          <TableHead>
            <TableRow>
              <TableCell>Número</TableCell><TableCell>Período</TableCell><TableCell>Vencimento</TableCell>
              <TableCell align="right">Total</TableCell><TableCell>Situação</TableCell>
            </TableRow>
          </TableHead>
          <TableBody>
            {rows.map((i) => (
              <TableRow key={i.id} hover>
                <TableCell><Link href={`/faturas/${i.id}`}>{i.number}</Link></TableCell>
                <TableCell>{formatDate(i.period_start)} – {formatDate(i.period_end)}</TableCell>
                <TableCell>{formatDate(i.due_on)}</TableCell>
                <TableCell align="right">{formatMoney(i.total)}</TableCell>
                <TableCell><StatusChip group="invoice" value={i.display_status} /></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </TableContainer>
    </Card>
  );
}
