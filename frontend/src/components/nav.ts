import type { Role } from "@/lib/types";

export type NavItem = { href: string; label: string; icon: string; roles: Role[] };

// Single source for menu entries and page access (see RequireRole).
export const NAV: NavItem[] = [
  { href: "/painel", label: "Painel", icon: "dashboard", roles: ["admin", "attendant"] },
  { href: "/minha-conta", label: "Minha conta", icon: "account", roles: ["customer"] },
  { href: "/clientes", label: "Clientes", icon: "people", roles: ["admin", "attendant"] },
  { href: "/assinaturas", label: "Assinaturas", icon: "subscriptions", roles: ["admin", "attendant", "customer"] },
  { href: "/faturas", label: "Faturas", icon: "receipt", roles: ["admin", "attendant", "customer"] },
  { href: "/pagamentos", label: "Pagamentos", icon: "payments", roles: ["admin", "attendant", "customer"] },
  { href: "/planos", label: "Planos", icon: "tv", roles: ["admin", "attendant", "customer"] },
  { href: "/pacotes", label: "Pacotes", icon: "packs", roles: ["admin", "attendant", "customer"] },
  { href: "/servicos-adicionais", label: "Serviços adicionais", icon: "extras", roles: ["admin", "attendant", "customer"] },
  { href: "/descontos", label: "Descontos", icon: "discount", roles: ["admin", "attendant"] },
  { href: "/relatorios", label: "Relatórios", icon: "reports", roles: ["admin", "attendant"] },
  { href: "/notificacoes", label: "Notificações", icon: "notifications", roles: ["customer"] },
  { href: "/contas", label: "Contas de acesso", icon: "accounts", roles: ["admin"] },
  { href: "/auditoria", label: "Auditoria", icon: "audit", roles: ["admin"] },
  { href: "/configuracoes", label: "Configurações", icon: "settings", roles: ["admin"] },
  { href: "/seguranca", label: "Senha e sessões", icon: "account", roles: ["admin", "attendant", "customer"] },
];

export function allowedRoles(pathname: string): Role[] | null {
  const match = NAV.filter((n) => pathname === n.href || pathname.startsWith(`${n.href}/`))
    .sort((a, b) => b.href.length - a.href.length)[0];
  return match ? match.roles : null;
}
