import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { apiError, mockApi, nav, page, renderPage, userFor } from "./harness";
import { customer, invoice, summary } from "./fixtures";
import CustomersPage from "@/app/(app)/clientes/page";
import CustomerDetailPage from "@/app/(app)/clientes/[id]/page";
import MyAccountPage from "@/app/(app)/minha-conta/page";
import DashboardPage from "@/app/(app)/painel/page";
import ReportsPage from "@/app/(app)/relatorios/page";
import NotificationsPage from "@/app/(app)/notificacoes/page";
import AuditPage from "@/app/(app)/auditoria/page";

describe("CustomersPage", () => {
  it("filters, paginates and creates a customer", async () => {
    const api = mockApi({
      "GET /customers": (c: { query: URLSearchParams }) => page([customer({ name: `Cliente p${c.query.get("page")}`, legacy_age: true })], { page: Number(c.query.get("page")), total_pages: 2 }),
      "POST /customers": { status: 201, body: customer({ id: 70 }) },
    }, "attendant");
    renderPage(<CustomersPage />, { path: "/clientes" });
    expect(await screen.findByText("Cliente p1")).toBeInTheDocument();
    expect(screen.getByText(/\(legado\)/)).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: /p(á|a)g(ina|e) 2/i }));
    expect(await screen.findByText("Cliente p2")).toBeInTheDocument();
    await userEvent.type(screen.getByLabelText("Buscar por nome ou e-mail"), "ana");
    await waitFor(() => expect(api.gets("/customers").at(-1)?.query.get("q")).toBe("ana"));
    expect(api.gets("/customers").at(-1)?.query.get("page")).toBe("1");

    await userEvent.click(screen.getByRole("button", { name: "Novo cliente" }));
    const dialog = screen.getByRole("dialog");
    const save = within(dialog).getByRole("button", { name: "Salvar" });
    expect(save).toBeDisabled();
    await userEvent.type(within(dialog).getByLabelText(/Nome/), " Bia Teste ");
    await userEvent.type(within(dialog).getByLabelText(/E-mail/), "bia@example.test");
    await userEvent.type(within(dialog).getByLabelText(/Data de nascimento/), "1990-05-01");
    await userEvent.click(save);
    await waitFor(() => expect(nav.push).toHaveBeenCalledWith("/clientes/70"));
    expect(api.writes()[0]!.body).toEqual({ customer: { name: "Bia Teste", email: "bia@example.test", status: "active", birth_date: "1990-05-01" } });
  });

  it("shows server field errors in the form", async () => {
    mockApi({
      "GET /customers": page([]),
      "POST /customers": apiError(422, "validation_failed", "Dados inválidos.", { fields: { email: ["já está em uso"], base: ["menor de idade"] } }),
    }, "attendant");
    renderPage(<CustomersPage />, { path: "/clientes" });
    await userEvent.click(await screen.findByRole("button", { name: "Novo cliente" }));
    const dialog = screen.getByRole("dialog");
    await userEvent.type(within(dialog).getByLabelText(/Nome/), "Caio");
    await userEvent.type(within(dialog).getByLabelText(/E-mail/), "caio@example.test");
    await userEvent.click(within(dialog).getByRole("button", { name: "Salvar" }));
    expect(await within(dialog).findByText("já está em uso")).toBeInTheDocument();
    expect(within(dialog).getByText("menor de idade")).toBeInTheDocument();
  });
});

describe("CustomerDetailPage", () => {
  it("edits with optimistic locking and keeps the loaded relations", async () => {
    const api = mockApi({
      "GET /customers/7": customer({ legacy_age: true, birth_date: null, lock_version: 4 }),
      "PUT /customers/7": customer({ name: "Ana Atualizada", subscriptions: undefined, invoices: undefined }),
    }, "attendant");
    renderPage(<CustomerDetailPage />, { params: { id: "7" } });
    expect(await screen.findByText(/informada no cadastro legado/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Excluir" })).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Editar" }));
    const dialog = screen.getByRole("dialog");
    expect(within(dialog).getByText(/Cadastro legado com idade informada \(34 anos\)/)).toBeInTheDocument();
    await userEvent.clear(within(dialog).getByLabelText(/Nome/));
    await userEvent.type(within(dialog).getByLabelText(/Nome/), "Ana Atualizada");
    await userEvent.click(within(dialog).getByRole("button", { name: "Salvar" }));
    expect(await screen.findByRole("heading", { name: "Ana Atualizada" })).toBeInTheDocument();
    expect(api.writes()[0]!.body).toEqual({ customer: { name: "Ana Atualizada", email: "ana@example.test", status: "active", lock_version: 4 } });
    expect(screen.getByText("TS-2026-000021")).toBeInTheDocument();
  });

  it("deletes a customer without history", async () => {
    const api = mockApi({
      "GET /customers/8": customer({ id: 8, has_account: false, subscriptions: [], invoices: [], status: "inactive" }),
      "DELETE /customers/8": { status: 204 },
    }, "attendant");
    renderPage(<CustomerDetailPage />, { params: { id: "8" } });
    expect(await screen.findByText("Nenhuma assinatura.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Nova assinatura" })).toHaveAttribute("aria-disabled", "true");
    await userEvent.click(screen.getByRole("button", { name: "Excluir" }));
    await userEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Excluir" }));
    await waitFor(() => expect(nav.replace).toHaveBeenCalledWith("/clientes"));
    expect(api.writes()[0]).toMatchObject({ method: "DELETE", path: "/customers/8" });
  });
});

describe("MyAccountPage", () => {
  it("warns about overdue invoices with their total", async () => {
    mockApi({ "GET /customers/7": customer({
      invoices: [invoice({ overdue: true, display_status: "overdue" }), invoice({ id: 22, number: "TS-22", overdue: true })],
    }) }, "customer");
    renderPage(<MyAccountPage />, { path: "/minha-conta" });
    expect(await screen.findByText(/2 fatura\(s\) vencida\(s\), total de R\$ 259,80/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ver fatura" })).toHaveAttribute("href", "/faturas/21");
    expect(screen.getByRole("heading", { name: "Olá, Cliente" })).toBeInTheDocument();
  });

  it("guides a customer without contracts to the catalog", async () => {
    mockApi({ "GET /customers/7": customer({ subscriptions: [], invoices: [] }) }, "customer");
    renderPage(<MyAccountPage />, { path: "/minha-conta" });
    expect(await screen.findByRole("link", { name: "planos" })).toHaveAttribute("href", "/planos");
    expect(screen.getByText("Nenhuma fatura.")).toBeInTheDocument();
  });
});

describe("Dashboard and reports", () => {
  it("renders the summary indicators", async () => {
    mockApi({ "GET /reports/summary": summary({ top_products: [] }) }, "attendant", userFor("attendant", { name: "Bruno Lima" }));
    renderPage(<DashboardPage />, { path: "/painel" });
    expect(await screen.findByText("R$ 1.299,00")).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Olá, Bruno" })).toBeInTheDocument();
    expect(screen.getByText(/Cancelamentos no período: 1 de 10 \(10(,0+)?\s?%\)/)).toBeInTheDocument();
    expect(screen.getByText("Sem contratos ativos.")).toBeInTheDocument();
  });

  it("applies the date range and exports files", async () => {
    const api = mockApi({
      "GET /reports/summary": summary(),
      "GET /reports/export": (c: { query: URLSearchParams }) => (c.query.get("report") === "invoices"
        ? apiError(422, "range_too_large", "Período muito longo.") : { ok: true }),
    }, "admin");
    const createObjectURL = vi.fn(() => "blob:report");
    vi.stubGlobal("URL", Object.assign(URL, { createObjectURL, revokeObjectURL: vi.fn() }));
    const click = vi.spyOn(HTMLAnchorElement.prototype, "click").mockImplementation(() => {});
    renderPage(<ReportsPage />, { path: "/relatorios" });
    expect(await screen.findByText("Plano Família")).toBeInTheDocument();
    const from = screen.getByLabelText("De");
    await userEvent.clear(from);
    await userEvent.type(from, "2026-01-01");
    await userEvent.click(screen.getByRole("button", { name: "Aplicar" }));
    await waitFor(() => expect(api.gets("/reports/summary").at(-1)?.query.get("from")).toBe("2026-01-01"));

    await userEvent.click(screen.getByRole("button", { name: "Resumo PDF" }));
    await waitFor(() => expect(click).toHaveBeenCalled());
    const pdf = api.gets("/reports/export")[0]!;
    expect(Object.fromEntries(pdf.query)).toMatchObject({ report: "summary", format_type: "pdf", from: "2026-01-01" });

    await userEvent.click(screen.getByRole("button", { name: "Faturas CSV" }));
    expect(await screen.findByText(/Período muito longo|período/i, { selector: ".MuiAlert-message" })).toBeInTheDocument();
  });
});

describe("NotificationsPage", () => {
  const notification = (id: number, data: Record<string, unknown>, read_at: string | null = null) =>
    ({ id, kind: "invoice_issued", title: `Aviso ${id}`, body: "Corpo", data, read_at, created_at: "2026-12-10T10:00:00Z" });

  it("marks as read and follows the linked record", async () => {
    const api = mockApi({
      "GET /notifications": { ...page([notification(1, { invoice_id: 21 }), notification(2, {}, "2026-12-11T00:00:00Z")]), meta: { page: 1, per_page: 25, total: 2, total_pages: 1, unread: 1 } },
      "POST /notifications/1/read": { status: 204 },
      "POST /notifications/read_all": { status: 204 },
    }, "customer");
    renderPage(<NotificationsPage />, { path: "/notificacoes" });
    expect(await screen.findByText("1 não lida(s)")).toBeInTheDocument();
    await userEvent.click(screen.getByText("Aviso 1"));
    await waitFor(() => expect(nav.push).toHaveBeenCalledWith("/faturas/21"));
    await userEvent.click(screen.getByText("Aviso 2"));
    expect(api.writes().filter((c) => c.path === "/notifications/2/read")).toHaveLength(0);
    await userEvent.click(screen.getByRole("button", { name: "Marcar todas como lidas" }));
    await waitFor(() => expect(api.writes().some((c) => c.path === "/notifications/read_all")).toBe(true));
    await userEvent.click(screen.getByRole("switch", { name: "Somente não lidas" }));
    await waitFor(() => expect(api.gets("/notifications").at(-1)?.query.get("unread")).toBe("true"));
  });
});

describe("AuditPage", () => {
  it("filters events by action and shows system events", async () => {
    const api = mockApi({ "GET /admin/audit_events": page([
      { id: 1, action: "invoice.voided", actor_id: 2, actor_role: "admin", target_type: "Invoice", target_id: 21, request_id: null, metadata: { reason: "dup" }, created_at: "2026-12-10T10:00:00Z" },
      { id: 2, action: "billing.run", actor_id: null, actor_role: null, target_type: null, target_id: null, request_id: null, metadata: {}, created_at: "2026-12-10T10:05:00Z" },
    ]) });
    renderPage(<AuditPage />, { path: "/auditoria" });
    expect(await screen.findByText("Invoice #21")).toBeInTheDocument();
    expect(screen.getByText("Sistema")).toBeInTheDocument();
    expect(screen.getByText('{"reason":"dup"}')).toBeInTheDocument();
    await userEvent.type(screen.getByLabelText(/Ação/), " invoice.voided ");
    await waitFor(() => expect(api.gets("/admin/audit_events").at(-1)?.query.get("action_name")).toBe("invoice.voided"));
  });
});
