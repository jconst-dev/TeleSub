import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it } from "vitest";
import { apiError, money, mockApi, nav, page, renderPage, userFor } from "./harness";
import { customer, invoice, subscription, subscriptionSummary } from "./fixtures";
import SubscriptionsPage from "@/app/(app)/assinaturas/page";
import NewSubscriptionPage from "@/app/(app)/assinaturas/nova/page";
import SubscriptionDetailPage from "@/app/(app)/assinaturas/[id]/page";
import type { CatalogItem, Quote, SubscriptionChange } from "@/lib/types";

const item = (type: "plan" | "pack" | "service", id: number, name: string, cents: number, extra: Partial<CatalogItem> = {}): CatalogItem =>
  ({ id, type, name, description: null, status: "active", price: money(cents), lock_version: 0, ...extra });

const catalog = {
  "GET /plans": page([item("plan", 2, "Plano Família", 12990)]),
  "GET /packs": page([item("pack", 5, "Pacote Esportes", 8990, { services: [{ id: 9, name: "Canal Esportes" }] })]),
  "GET /services": page([item("service", 9, "Canal Esportes", 1990), item("service", 10, "Tela extra", 990)]),
};

const quote = (extra: Partial<Quote> = {}): Quote => ({
  lines: [{ kind: "plan", description: "Plano Família", amount: money(12990) }],
  subtotal: money(12990), discount: money(0), total: money(12990), redundant_extras: [], duplicate_extra_ids: [],
  fingerprint: "fp-1", valid_until: "2026-12-16T12:00:00Z", notice: "Valores de demonstração.", ...extra,
});

async function pick(label: string, option: RegExp | string) {
  await userEvent.click(screen.getByRole("combobox", { name: label }));
  await userEvent.click(await screen.findByRole("option", { name: option }));
}

describe("SubscriptionsPage", () => {
  it("searches by customer for staff", async () => {
    const api = mockApi({ "GET /subscriptions": page([subscriptionSummary({ legacy_migrated: true })]) }, "attendant");
    renderPage(<SubscriptionsPage />, { path: "/assinaturas" });
    expect(await screen.findByText("Ana Exemplo")).toBeInTheDocument();
    expect(screen.getByText(/legado/)).toBeInTheDocument();
    await userEvent.type(screen.getByLabelText("Buscar cliente"), "ana");
    await waitFor(() => expect(api.gets("/subscriptions").at(-1)?.query.get("q")).toBe("ana"));
  });

  it("shows customers their own contracts without search or creation", async () => {
    mockApi({ "GET /subscriptions": page([subscriptionSummary()]) }, "customer");
    renderPage(<SubscriptionsPage />, { path: "/assinaturas" });
    expect(await screen.findByRole("heading", { name: "Minhas assinaturas" })).toBeInTheDocument();
    expect(screen.queryByLabelText("Buscar cliente")).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Nova assinatura" })).not.toBeInTheDocument();
    expect(screen.queryByRole("columnheader", { name: "Cliente" })).not.toBeInTheDocument();
  });
});

describe("NewSubscriptionPage", () => {
  it("quotes on the server and creates the contract with the quote fingerprint", async () => {
    const api = mockApi({
      ...catalog,
      "GET /customers/7": customer(),
      "GET /customers": page([customer()]),
      "POST /quote": (c: { body: unknown }) => {
        const b = c.body as { extra_ids: number[]; discount_code?: string };
        return quote(b.extra_ids.length ? { redundant_extras: [], total: money(13980), fingerprint: "fp-2" } : {});
      },
      "POST /subscriptions": { status: 201, body: subscription({ id: 44 }) },
    }, "attendant");
    renderPage(<NewSubscriptionPage />, { path: "/assinaturas/nova", search: "customer_id=7" });
    expect(await screen.findByDisplayValue("Ana Exemplo — ana@example.test")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Confirmar contratação" })).toBeDisabled();
    expect(screen.getByText("Escolha um plano ou pacote.")).toBeInTheDocument();

    await pick("Plano", /Plano Família/);
    expect(await screen.findByText("Valores de demonstração.", { exact: false })).toBeInTheDocument();
    await userEvent.click(screen.getByRole("checkbox", { name: /Tela extra/ }));
    await waitFor(() => expect(screen.getByText("R$ 139,80")).toBeInTheDocument());

    const confirm = screen.getByRole("button", { name: "Confirmar contratação" });
    await waitFor(() => expect(confirm).toBeEnabled());
    await userEvent.click(confirm);
    await waitFor(() => expect(nav.push).toHaveBeenCalledWith("/assinaturas/44"));
    const create = api.writes().find((c) => c.path === "/subscriptions")!;
    expect(create.body).toEqual({ customer_id: 7, plan_id: 2, pack_id: null, extra_ids: [10], activate: true, quote_fingerprint: "fp-2" });
    expect(create.headers["Idempotency-Key"]).toMatch(/.+/);
  });

  it("warns about extras already included in the pack and shows quote errors", async () => {
    mockApi({
      ...catalog,
      "GET /customers": page([customer()]),
      "POST /quote": (c: { body: unknown }) => {
        const b = c.body as { discount_code?: string };
        if (b.discount_code) return apiError(422, "discount_invalid", "Código de desconto inválido.");
        return quote({ redundant_extras: [{ id: 9, name: "Canal Esportes" }] });
      },
    }, "attendant");
    renderPage(<NewSubscriptionPage />, { path: "/assinaturas/nova" });
    await userEvent.click(await screen.findByRole("radio", { name: "Pacote" }));
    await pick("Pacote", /Pacote Esportes/);
    expect(screen.getByText("Inclui: Canal Esportes")).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: /já incluído no pacote/ })).toBeInTheDocument();
    expect(await screen.findByText(/Já incluído no pacote: Canal Esportes/)).toBeInTheDocument();
    await userEvent.type(screen.getByLabelText("Código de desconto"), "nada");
    expect(screen.getByLabelText("Código de desconto")).toHaveValue("NADA");
    expect(await screen.findByText(/desconto/i, { selector: ".MuiAlert-message" })).toBeInTheDocument();
  });
});

const scheduled = (extra: Partial<SubscriptionChange> = {}): SubscriptionChange => ({
  id: 90, action: "cancel", status: "scheduled", effective_on: "2026-12-31", reason: "Mudança", payload: {},
  actor: "Equipe", actor_id: 50, created_at: "2026-12-10T10:00:00Z", ...extra,
});

describe("SubscriptionDetailPage", () => {
  const routes = (extra = {}) => ({ "GET /invoices": page([invoice()]), ...catalog, ...extra });

  it("suspends with a reason and refreshes the contract from the response", async () => {
    const api = mockApi(routes({
      "GET /subscriptions/11": subscription(),
      "POST /subscriptions/11/suspend": subscription({ status: "suspended", suspended_on: "2026-12-16", suspension_reason: "Pedido" }),
    }), "attendant");
    renderPage(<SubscriptionDetailPage />, { params: { id: "11" } });
    expect(await screen.findByRole("heading", { name: "Assinatura #11" })).toBeInTheDocument();
    expect(await screen.findByText("TS-2026-000021")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Suspender" }));
    await userEvent.type(within(screen.getByRole("dialog")).getByLabelText("Motivo"), "Pedido");
    await userEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Suspender" }));
    expect(await screen.findByText("Assinatura atualizada.")).toBeInTheDocument();
    expect(api.writes()[0]!.body).toEqual({ reason: "Pedido" });
    expect(screen.getByRole("button", { name: "Reativar" })).toBeInTheDocument();
    expect(screen.getByText(/Pedido/, { selector: "dd" })).toBeInTheDocument();
  });

  it("changes the plan immediately (staff only option) with the server quote", async () => {
    const api = mockApi(routes({
      "GET /subscriptions/11": subscription(),
      "POST /quote": quote(),
      "POST /subscriptions/11/change": subscription(),
    }), "admin");
    renderPage(<SubscriptionDetailPage />, { params: { id: "11" } });
    await userEvent.click(await screen.findByRole("button", { name: "Alterar" }));
    await pick("Plano", /Plano Família/);
    await userEvent.click(screen.getByRole("radio", { name: /Imediatamente/ }));
    await userEvent.click(screen.getByRole("button", { name: "Confirmar alteração" }));
    await waitFor(() => expect(api.writes().some((c) => c.path === "/subscriptions/11/change")).toBe(true));
    const change = api.writes().find((c) => c.path === "/subscriptions/11/change")!;
    expect(change.body).toEqual({ timing: "immediate", plan_id: 2, pack_id: null, extra_ids: [] });
    expect(change.headers["Idempotency-Key"]).toMatch(/.+/);
  });

  it("lets a customer only cancel at period end and surfaces API conflicts", async () => {
    const api = mockApi(routes({
      "GET /subscriptions/11": subscription(),
      "POST /subscriptions/11/cancel": apiError(409, "invoices_overdue", "Existem faturas vencidas."),
    }), "customer", userFor("customer", { id: 3 }));
    renderPage(<SubscriptionDetailPage />, { params: { id: "11" } });
    await userEvent.click(await screen.findByRole("button", { name: "Cancelar" }));
    const dialog = screen.getByRole("dialog");
    expect(within(dialog).queryByRole("radio", { name: /Agora/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Suspender" })).not.toBeInTheDocument();
    await userEvent.click(within(dialog).getByRole("button", { name: "Cancelar assinatura" }));
    expect(await within(dialog).findByRole("alert")).toBeInTheDocument();
    expect(api.writes()[0]!.body).toEqual({ at: "period_end" });
  });

  it("offers discarding a schedule only to staff or to the customer who scheduled it", async () => {
    mockApi(routes({ "GET /subscriptions/11": subscription({ scheduled_change: scheduled({ actor_id: 50 }) }) }),
      "customer", userFor("customer", { id: 3 }));
    const first = renderPage(<SubscriptionDetailPage />, { params: { id: "11" } });
    expect(await screen.findByText(/em 31\/12\/2026/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Descartar" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Alterar" })).not.toBeInTheDocument();
    first.unmount();

    const api = mockApi(routes({
      "GET /subscriptions/11": subscription({ scheduled_change: scheduled({ actor_id: 3 }) }),
      "DELETE /subscriptions/11/scheduled_change": subscription(),
    }), "customer", userFor("customer", { id: 3 }));
    renderPage(<SubscriptionDetailPage />, { params: { id: "11" } });
    await userEvent.click(await screen.findByRole("button", { name: "Descartar" }));
    await userEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Descartar" }));
    await waitFor(() => expect(screen.queryByText(/em 31\/12\/2026/)).not.toBeInTheDocument());
    expect(api.writes()[0]!.method).toBe("DELETE");
  });

  it("activates a migrated pending contract and shows history", async () => {
    mockApi(routes({
      "GET /subscriptions/11": subscription({
        status: "pending", legacy_migrated: true, legacy_total: money(5000), current_period_start: null,
        history: [scheduled({ status: "applied", action: "activate", actor: null })],
      }),
      "POST /subscriptions/11/activate": subscription(),
    }), "attendant");
    renderPage(<SubscriptionDetailPage />, { params: { id: "11" } });
    expect(await screen.findByText(/total legado registrado: R\$ 50,00/)).toBeInTheDocument();
    expect(screen.getByText("Sistema")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Ativar" }));
    await userEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Ativar" }));
    expect(await screen.findByText("Assinatura atualizada.")).toBeInTheDocument();
  });
});
