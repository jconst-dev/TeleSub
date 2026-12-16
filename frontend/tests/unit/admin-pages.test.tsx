import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it } from "vitest";
import { apiError, money, mockApi, nav, page, renderPage, userFor } from "./harness";
import { customer } from "./fixtures";
import PlansPage from "@/app/(app)/planos/page";
import PacksPage from "@/app/(app)/pacotes/page";
import ServicesPage from "@/app/(app)/servicos-adicionais/page";
import DiscountsPage from "@/app/(app)/descontos/page";
import AccountsPage from "@/app/(app)/contas/page";
import SettingsPage from "@/app/(app)/configuracoes/page";
import SecurityPage from "@/app/(app)/seguranca/page";
import Home from "@/app/page";
import type { CatalogItem, Discount } from "@/lib/types";

const item = (type: CatalogItem["type"], id: number, name: string, extra: Partial<CatalogItem> = {}): CatalogItem =>
  ({ id, type, name, description: null, status: "active", price: money(4990), lock_version: 2, ...extra });

describe("CatalogPage", () => {
  it("creates a plan with a validated price", async () => {
    const api = mockApi({ "GET /plans": page([item("plan", 1, "Plano Básico")]), "POST /plans": { status: 201, body: item("plan", 2, "Novo") } });
    renderPage(<PlansPage />, { path: "/planos" });
    await userEvent.click(await screen.findByRole("button", { name: "Novo plano" }));
    const dialog = screen.getByRole("dialog");
    await userEvent.type(within(dialog).getByLabelText(/Nome/), "Plano Premium");
    await userEvent.type(within(dialog).getByLabelText(/Preço mensal/), "abc");
    expect(within(dialog).getByText("Use o formato 99,90.")).toBeInTheDocument();
    expect(within(dialog).getByRole("button", { name: "Salvar" })).toBeDisabled();
    await userEvent.clear(within(dialog).getByLabelText(/Preço mensal/));
    await userEvent.type(within(dialog).getByLabelText(/Preço mensal/), "89,90");
    await userEvent.click(within(dialog).getByRole("button", { name: "Salvar" }));
    expect(await screen.findByText("Catálogo atualizado.")).toBeInTheDocument();
    expect(api.writes()[0]!.body).toEqual({ plan: { name: "Plano Premium", description: null }, price: "89.90" });
  });

  it("publishes a new price version and edits with the lock version", async () => {
    const api = mockApi({
      "GET /plans": page([item("plan", 1, "Plano Básico")]),
      "POST /plans/1/prices": { status: 201, body: {} },
      "PUT /plans/1": apiError(409, "stale_object", "Registro alterado por outra pessoa."),
    });
    renderPage(<PlansPage />, { path: "/planos" });
    await userEvent.click(await screen.findByRole("button", { name: "Preço" }));
    let dialog = screen.getByRole("dialog");
    await userEvent.type(within(dialog).getByLabelText(/Preço mensal/), "59,90");
    const date = within(dialog).getByLabelText("Vigente a partir de");
    await userEvent.clear(date);
    await userEvent.type(date, "2027-01-01");
    await userEvent.click(within(dialog).getByRole("button", { name: "Salvar" }));
    await waitFor(() => expect(api.writes()[0]?.body).toEqual({ price: "59.90", starts_on: "2027-01-01" }));

    await userEvent.click(await screen.findByRole("button", { name: "Editar" }));
    dialog = screen.getByRole("dialog");
    await userEvent.type(within(dialog).getByLabelText("Descrição"), "Canais abertos");
    await userEvent.click(within(dialog).getByRole("button", { name: "Salvar" }));
    expect(await within(dialog).findByRole("alert")).toBeInTheDocument();
    expect(api.writes()[1]!.body).toEqual({ plan: { name: "Plano Básico", description: "Canais abertos", lock_version: 2 } });
  });

  it("requires services for a pack composition and shows the history", async () => {
    const api = mockApi({
      "GET /packs": page([item("pack", 5, "Pacote Filmes", { services: [{ id: 9, name: "Canal Filmes" }] })]),
      "GET /services": page([item("service", 9, "Canal Filmes"), item("service", 10, "Canal Séries")]),
      "POST /packs/5/compositions": { status: 201, body: {} },
      "GET /packs/5": item("pack", 5, "Pacote Filmes", {
        price_versions: [{ id: 1, amount: money(3990), starts_on: "2026-01-01", ends_on: null, source: "catalog" }],
        compositions: [{ version: 1, starts_on: "2026-01-01", ends_on: null, services: [{ id: 9, name: "Canal Filmes" }] }],
      }),
    });
    renderPage(<PacksPage />, { path: "/pacotes" });
    expect(await screen.findByText("Inclui: Canal Filmes")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Composição" }));
    const dialog = screen.getByRole("dialog");
    await userEvent.click(await within(dialog).findByRole("checkbox", { name: /Canal Filmes/ }));
    await userEvent.click(within(dialog).getByRole("checkbox", { name: /Canal Séries/ }));
    await userEvent.click(within(dialog).getByRole("button", { name: "Salvar" }));
    await waitFor(() => expect(api.writes()[0]?.body).toMatchObject({ service_ids: [10] }));

    await userEvent.click(await screen.findByRole("button", { name: "Histórico" }));
    const history = screen.getByRole("dialog");
    expect(await within(history).findByText("R$ 39,90")).toBeInTheDocument();
    expect(within(history).getByText("Composições")).toBeInTheDocument();
  });

  it("archives and deletes, reporting a referenced item", async () => {
    const api = mockApi({
      "GET /services": page([item("service", 9, "Canal Filmes", { category: "channel" }), item("service", 10, "Antigo", { status: "archived" })]),
      "POST /services/9/archive": item("service", 9, "Canal Filmes", { status: "archived" }),
      "DELETE /services/10": apiError(409, "item_referenced", "Item já contratado."),
    });
    renderPage(<ServicesPage />, { path: "/servicos-adicionais" });
    await userEvent.click(await screen.findByRole("button", { name: "Arquivar" }));
    await userEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Confirmar" }));
    expect(await screen.findByText("Item arquivado.")).toBeInTheDocument();
    await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
    await userEvent.click(screen.getAllByRole("button", { name: "Excluir" })[1]!);
    await userEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Confirmar" }));
    expect(await within(screen.getByRole("dialog")).findByRole("alert")).toBeInTheDocument();
    expect(api.writes().map((c) => `${c.method} ${c.path}`)).toEqual(["POST /services/9/archive", "DELETE /services/10"]);
  });

  it("shows customers only the active catalog, read-only", async () => {
    const api = mockApi({ "GET /plans": page([item("plan", 1, "Plano Básico")]) }, "customer");
    renderPage(<PlansPage />, { path: "/planos" });
    expect(await screen.findByText("Plano Básico")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Histórico" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Novo plano" })).not.toBeInTheDocument();
    expect(api.gets("/plans")[0]!.query.get("status")).toBe("active");
  });
});

describe("DiscountsPage", () => {
  const discount = (extra: Partial<Discount> = {}): Discount => ({
    id: 1, code: "BEMVINDO", name: "Boas-vindas", kind: "percent", percent_bp: 1000, amount: null,
    scope_type: "all", scope_id: null, starts_on: "2026-01-01", ends_on: null, status: "active", ...extra,
  });

  it("creates a scoped fixed discount and archives an active one", async () => {
    const api = mockApi({
      "GET /discounts": page([discount(), discount({ id: 2, code: "VELHO", status: "archived", kind: "fixed", percent_bp: null, amount: money(500) })]),
      "GET /plans": page([item("plan", 3, "Plano Família")]),
      "POST /discounts": { status: 201, body: discount() },
      "PUT /discounts/1": discount({ status: "archived" }),
    });
    renderPage(<DiscountsPage />, { path: "/descontos" });
    expect(await screen.findAllByText(/sem fim/)).toHaveLength(2);
    expect(screen.getAllByRole("button", { name: "Arquivar" })).toHaveLength(1);

    await userEvent.click(screen.getByRole("button", { name: "Novo desconto" }));
    const dialog = screen.getByRole("dialog");
    await userEvent.type(within(dialog).getByLabelText(/Código/), " natal ");
    await userEvent.type(within(dialog).getByLabelText(/Nome/), "Natal");
    await userEvent.click(within(dialog).getByRole("combobox", { name: "Tipo" }));
    await userEvent.click(await screen.findByRole("option", { name: "Valor fixo mensal" }));
    await userEvent.type(within(dialog).getByLabelText("Valor (R$)"), "10,00");
    await userEvent.click(within(dialog).getByRole("combobox", { name: "Aplica-se a" }));
    await userEvent.click(await screen.findByRole("option", { name: "Um plano" }));
    await userEvent.click(within(dialog).getByRole("combobox", { name: "Item" }));
    await userEvent.click(await screen.findByRole("option", { name: "Plano Família" }));
    await userEvent.click(within(dialog).getByRole("button", { name: "Salvar" }));
    expect(await screen.findByText("Desconto criado.")).toBeInTheDocument();
    await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
    expect(api.writes()[0]!.body).toEqual({ discount: {
      code: "NATAL", name: "Natal", kind: "fixed", percent_bp: null, amount: "10.00",
      scope_type: "SubscriptionPlan", scope_id: 3, ends_on: null,
    } });

    await userEvent.click(screen.getByRole("button", { name: "Arquivar" }));
    await userEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Arquivar" }));
    await waitFor(() => expect(api.writes()[1]).toMatchObject({ method: "PUT", body: { discount: { status: "archived" } } }));
  });

  it("blocks an invalid percentage before sending", async () => {
    const api = mockApi({ "GET /discounts": page([]) });
    renderPage(<DiscountsPage />, { path: "/descontos" });
    await userEvent.click(await screen.findByRole("button", { name: "Novo desconto" }));
    const dialog = screen.getByRole("dialog");
    await userEvent.type(within(dialog).getByLabelText(/Código/), "X");
    await userEvent.type(within(dialog).getByLabelText(/Nome/), "X");
    await userEvent.type(within(dialog).getByLabelText("Percentual (%)"), "150");
    expect(within(dialog).getByText(/entre 0,01 e 100/)).toBeInTheDocument();
    expect(within(dialog).getByRole("button", { name: "Salvar" })).toBeDisabled();
    await userEvent.clear(within(dialog).getByLabelText("Percentual (%)"));
    await userEvent.type(within(dialog).getByLabelText("Percentual (%)"), "12,5");
    expect(within(dialog).getByRole("button", { name: "Salvar" })).toBeEnabled();
    expect(api.writes()).toHaveLength(0);
  });

  it("is read-only for attendants", async () => {
    mockApi({ "GET /discounts": page([discount()]) }, "attendant");
    renderPage(<DiscountsPage />, { path: "/descontos" });
    expect(await screen.findByText("BEMVINDO")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Novo desconto" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Arquivar" })).not.toBeInTheDocument();
  });
});

describe("AccountsPage", () => {
  it("creates a customer login linked to a customer record", async () => {
    const api = mockApi({
      "GET /users": page([userFor("admin"), userFor("attendant", { id: 2, name: "Bruno" })]),
      "GET /customers": page([customer()]),
      "POST /users": { status: 201, body: userFor("customer") },
    });
    renderPage(<AccountsPage />, { path: "/contas" });
    expect(await screen.findByText("Bruno")).toBeInTheDocument();
    expect(screen.getAllByRole("button", { name: "Editar" })).toHaveLength(1);

    await userEvent.click(screen.getByRole("button", { name: "Nova conta" }));
    const dialog = screen.getByRole("dialog");
    await userEvent.type(within(dialog).getByLabelText(/Nome/), "Ana");
    await userEvent.type(within(dialog).getByLabelText(/E-mail/), "ana@example.test");
    await userEvent.click(within(dialog).getByRole("combobox", { name: "Perfil" }));
    await userEvent.click(await screen.findByRole("option", { name: "Cliente" }));
    await userEvent.type(within(dialog).getByLabelText(/Senha inicial/), "curta");
    expect(within(dialog).getByRole("button", { name: "Salvar" })).toBeDisabled();
    await userEvent.type(within(dialog).getByLabelText(/Senha inicial/), "-mas-agora-longa");
    expect(within(dialog).getByRole("button", { name: "Salvar" })).toBeDisabled();
    await userEvent.click(within(dialog).getByRole("combobox", { name: /Cliente vinculado/ }));
    await userEvent.click(await screen.findByRole("option", { name: /Ana Exemplo/ }));
    await userEvent.click(within(dialog).getByRole("button", { name: "Salvar" }));
    expect(await screen.findByText("Conta salva.")).toBeInTheDocument();
    expect(api.writes()[0]!.body).toEqual({ user: { name: "Ana", email: "ana@example.test", role: "customer", password: "curta-mas-agora-longa", customer_id: 7 } });
  });

  it("disables an account without changing its password", async () => {
    const api = mockApi({ "GET /users": page([userFor("attendant", { id: 2, name: "Bruno" })]), "PUT /users/2": userFor("attendant") });
    renderPage(<AccountsPage />, { path: "/contas" });
    await userEvent.click(await screen.findByRole("button", { name: "Editar" }));
    const dialog = screen.getByRole("dialog");
    expect(within(dialog).getByLabelText(/E-mail/)).toBeDisabled();
    await userEvent.click(within(dialog).getByRole("combobox", { name: "Situação" }));
    await userEvent.click(await screen.findByRole("option", { name: /Desativada/ }));
    await userEvent.click(within(dialog).getByRole("button", { name: "Salvar" }));
    await waitFor(() => expect(api.writes()[0]?.body).toEqual({ user: { name: "Bruno", role: "attendant", status: "disabled" } }));
  });
});

describe("SettingsPage", () => {
  const settings = { invoice_due_days: 10, auto_suspend_enabled: true, suspension_grace_days: 5, billing_catch_up_limit: 12, updated_at: "2026-12-01T00:00:00Z" };

  it("saves billing settings and retries a failed job", async () => {
    const api = mockApi({
      "GET /admin/settings": settings,
      "PUT /admin/settings": { ...settings, invoice_due_days: 15, auto_suspend_enabled: false, updated_at: "2026-12-16T00:00:00Z" },
      "GET /admin/metrics": { worker: { alive: false, last_heartbeat_at: null }, jobs: { ready: 1, scheduled: 2, failed: 1, oldest_ready_seconds: 30 }, billing: { last_run_at: null, last_run: null } },
      "GET /admin/failed_jobs": page([{ id: 4, job_id: 9, class_name: "BillingRunJob", queue: "default", error: "PG::ConnectionBad", failed_at: "2026-12-15T01:00:00Z" }]),
      "POST /admin/failed_jobs/4/retry": { status: 202, body: {} },
      "GET /admin/reconciliation": page([{ id: 1, migration: "legacy", entity_type: "Signature", entity_id: 3, issue: "price_mismatch", details: { legacy: 100 }, created_at: "2026-12-01T00:00:00Z" }]),
    });
    renderPage(<SettingsPage />, { path: "/configuracoes" });
    expect(await screen.findByText("sem sinal")).toBeInTheDocument();
    expect(screen.getByText(/Último faturamento: nunca/)).toBeInTheDocument();
    expect(await screen.findByText("price_mismatch")).toBeInTheDocument();

    const due = await screen.findByLabelText(/Dias para vencimento/);
    await userEvent.clear(due);
    await userEvent.type(due, "15");
    await userEvent.click(screen.getByRole("switch", { name: /Suspender automaticamente/ }));
    expect(screen.getByLabelText(/Carência para suspensão/)).toBeDisabled();
    await userEvent.click(screen.getByRole("button", { name: "Salvar" }));
    expect(await screen.findByText("Configurações salvas.")).toBeInTheDocument();
    expect(api.writes()[0]!.body).toEqual({ settings: { invoice_due_days: 15, auto_suspend_enabled: false, suspension_grace_days: 5, billing_catch_up_limit: 12 } });

    await userEvent.click(screen.getByRole("button", { name: "Repetir" }));
    expect(await screen.findByText("Tarefa reenfileirada.")).toBeInTheDocument();
  });
});

describe("SecurityPage", () => {
  const sessions = { data: [
    { id: 1, current: true, ip_address: "10.0.0.1", user_agent: "Firefox", created_at: "2026-12-16T00:00:00Z", last_seen_at: "2026-12-16T00:00:00Z", expires_at: "2026-12-17T00:00:00Z" },
    { id: 2, current: false, ip_address: null, user_agent: null, created_at: "2026-12-15T00:00:00Z", last_seen_at: "2026-12-15T00:00:00Z", expires_at: "2026-12-16T12:00:00Z" },
  ] };

  it("validates and changes the password", async () => {
    const api = mockApi({ "GET /auth/sessions": sessions, "PUT /auth/password": { status: 204 } }, "attendant");
    renderPage(<SecurityPage />, { path: "/seguranca" });
    const submit = await screen.findByRole("button", { name: "Alterar senha" });
    await userEvent.type(screen.getByLabelText(/Senha atual/), "Senha-Antiga-123");
    await userEvent.type(screen.getByLabelText(/^Nova senha/), "Senha-Nova-2026");
    await userEvent.type(screen.getByLabelText(/Confirmar nova senha/), "Senha-Nova-2025");
    expect(screen.getByText("As senhas não conferem.")).toBeInTheDocument();
    expect(submit).toBeDisabled();
    await userEvent.clear(screen.getByLabelText(/Confirmar nova senha/));
    await userEvent.type(screen.getByLabelText(/Confirmar nova senha/), "Senha-Nova-2026");
    await userEvent.click(submit);
    expect(await screen.findByText(/Senha alterada/)).toBeInTheDocument();
    expect(api.calls.find((c) => c.method === "PUT")?.body).toEqual({ current_password: "Senha-Antiga-123", new_password: "Senha-Nova-2026" });
    expect(screen.getByLabelText(/Senha atual/)).toHaveValue("");
  });

  it("revokes other sessions, reports failures, and logs out when revoking the current one", async () => {
    let fail = true;
    mockApi({
      "GET /auth/sessions": sessions,
      "DELETE /auth/sessions/2": () => (fail ? apiError(500, "storage_offline", "Indisponível") : { status: 204 }),
      "DELETE /auth/sessions/1": { status: 204 },
    }, "attendant");
    renderPage(<SecurityPage />, { path: "/seguranca" });
    expect(await screen.findByText("Esta sessão")).toBeInTheDocument();
    expect(screen.getByText("Desconhecido")).toBeInTheDocument();
    const other = () => screen.getAllByRole("button", { name: "Encerrar" })[1]!;
    await userEvent.click(other());
    expect(await screen.findByText("Indisponível")).toBeInTheDocument();
    fail = false;
    await userEvent.click(other());
    await waitFor(() => expect(screen.queryByText("Indisponível")).not.toBeInTheDocument());
    await userEvent.click((await screen.findAllByRole("button", { name: "Encerrar" }))[0]!);
    await waitFor(() => expect(nav.replace).toHaveBeenCalledWith("/login"));
  });
});

describe("Home", () => {
  it("routes by session", async () => {
    mockApi({}, "customer");
    renderPage(<Home />);
    await waitFor(() => expect(nav.replace).toHaveBeenCalledWith("/minha-conta"));
    mockApi({}, null);
    renderPage(<Home />);
    await waitFor(() => expect(nav.replace).toHaveBeenCalledWith("/login"));
  });
});
