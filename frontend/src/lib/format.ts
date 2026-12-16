import type { Money } from "./types";

const brl = new Intl.NumberFormat("pt-BR", { style: "currency", currency: "BRL" });

export function formatCents(cents: number | null | undefined): string {
  if (cents === null || cents === undefined) return "—";
  return brl.format(cents / 100);
}

export function formatMoney(m: Money | null | undefined): string {
  return m ? formatCents(m.cents) : "—";
}

/** ISO date (YYYY-MM-DD) → dd/mm/aaaa without timezone shifts. */
export function formatDate(iso: string | null | undefined): string {
  if (!iso) return "—";
  const [y, m, d] = iso.slice(0, 10).split("-");
  return d && m && y ? `${d}/${m}/${y}` : iso;
}

export function formatDateTime(iso: string | null | undefined): string {
  if (!iso) return "—";
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return date.toLocaleString("pt-BR", { dateStyle: "short", timeStyle: "short" });
}

/** Basis points → "12,5%". */
export function formatBp(bp: number | null | undefined): string {
  if (bp === null || bp === undefined) return "—";
  return `${(bp / 100).toLocaleString("pt-BR", { maximumFractionDigits: 2 })}%`;
}

/**
 * Parses a user-typed BRL amount ("1.234,56", "1234.56", "R$ 10") into a
 * decimal string accepted by the API ("1234.56"). Returns null when invalid.
 */
export function parseMoneyInput(input: string): string | null {
  let s = input.replace(/R\$|\s/g, "");
  if (!s) return null;
  if (s.includes(",")) s = s.replace(/\./g, "").replace(",", ".");
  if (!/^\d+(\.\d{1,2})?$/.test(s)) return null;
  return s;
}

/**
 * Parses a user-typed percentage ("12", "12,5", "12.5", "12,5%") into basis
 * points (1250). Returns null when invalid, over two decimals or outside
 * (0, 100]. Thousands separators are not accepted for percentages.
 */
export function parsePercentInput(input: string): number | null {
  const s = input.replace(/%|\s/g, "").replace(",", ".");
  if (!/^\d{1,3}(\.\d{1,2})?$/.test(s)) return null;
  const [whole, frac = ""] = s.split(".");
  const bp = Number(whole) * 100 + Number(frac.padEnd(2, "0"));
  return bp > 0 && bp <= 10_000 ? bp : null;
}

export const LABELS: Record<string, Record<string, string>> = {
  subscription: { pending: "Pendente", active: "Ativa", suspended: "Suspensa", canceled: "Cancelada" },
  invoice: { draft: "Rascunho", open: "Em aberto", paid: "Paga", void: "Anulada", overdue: "Vencida" },
  payment: { pending: "Pendente", succeeded: "Aprovado", failed: "Recusado" },
  catalog: { active: "Ativo", archived: "Arquivado" },
  customer: { active: "Ativo", inactive: "Inativo" },
  user: { active: "Ativa", disabled: "Desativada" },
  role: { admin: "Administrador", attendant: "Atendente", customer: "Cliente" },
  itemKind: { plan: "Plano", pack: "Pacote", extra: "Serviço adicional", service: "Serviço" },
  category: { channel: "Canal", addon: "Complemento" },
  discountKind: { percent: "Percentual", fixed: "Valor fixo" },
  changeAction: {
    create: "Criação", activate: "Ativação", change: "Alteração", cancel: "Cancelamento",
    suspend: "Suspensão", reactivate: "Reativação", schedule_change: "Alteração agendada",
    schedule_cancel: "Cancelamento agendado", discard_scheduled: "Agendamento descartado", migrate: "Migração legada",
  },
  changeStatus: { scheduled: "Agendada", applied: "Aplicada", discarded: "Descartada" },
};

export function label(group: keyof typeof LABELS, value: string | null | undefined): string {
  if (!value) return "—";
  return LABELS[group]?.[value] ?? value;
}
