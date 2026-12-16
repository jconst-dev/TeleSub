import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it } from "vitest";
import { apiError, mockApi, page, renderPage, type Call } from "./harness";
import { invoice, payment } from "./fixtures";
import InvoicesPage from "@/app/(app)/faturas/page";
import InvoiceDetailPage from "@/app/(app)/faturas/[id]/page";
import PaymentsPage from "@/app/(app)/pagamentos/page";

describe("InvoicesPage", () => {
  it("lists invoices and sends the status filter to the API", async () => {
    const api = mockApi({ "GET /invoices": (c: { query: URLSearchParams }) =>
      page(c.query.get("status") === "paid" ? [] : [invoice()]) });
    renderPage(<InvoicesPage />, { path: "/faturas" });
    expect(await screen.findByRole("link", { name: "TS-2026-000021" })).toHaveAttribute("href", "/faturas/21");
    await userEvent.click(screen.getByRole("combobox", { name: "Situação" }));
    await userEvent.click(await screen.findByRole("option", { name: "Pagas" }));
    expect(await screen.findByText("Nenhum registro encontrado.")).toBeInTheDocument();
    expect(api.gets("/invoices").at(-1)?.query.get("status")).toBe("paid");
  });

  it("lets an admin enqueue the billing run with an idempotency key", async () => {
    const api = mockApi({ "GET /invoices": page([]), "POST /invoices/billing_runs": { status: 202, body: { status: "enqueued", job_id: "j1" } } });
    renderPage(<InvoicesPage />, { path: "/faturas" });
    await userEvent.click(await screen.findByRole("button", { name: "Executar faturamento" }));
    await userEvent.click(screen.getByRole("button", { name: "Executar" }));
    expect(await screen.findByText(/Faturamento enfileirado/)).toBeInTheDocument();
    const run = api.writes()[0]!;
    expect(run.path).toBe("/invoices/billing_runs");
    expect(run.headers["Idempotency-Key"]).toMatch(/.+/);
  });

  it("hides the billing run from attendants and titles the customer view", async () => {
    mockApi({ "GET /invoices": page([]) }, "attendant");
    const { unmount } = renderPage(<InvoicesPage />, { path: "/faturas" });
    expect(await screen.findByRole("heading", { name: "Faturas" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Executar faturamento" })).not.toBeInTheDocument();
    unmount();
    mockApi({ "GET /invoices": page([]) }, "customer");
    renderPage(<InvoicesPage />, { path: "/faturas" });
    expect(await screen.findByRole("heading", { name: "Minhas faturas" })).toBeInTheDocument();
  });

  it("shows the API error with a retry", async () => {
    let fail = true;
    mockApi({ "GET /invoices": () => (fail ? apiError(500, "storage_offline", "Falhou") : page([invoice()])) });
    renderPage(<InvoicesPage />, { path: "/faturas" });
    expect(await screen.findByText("Falhou")).toBeInTheDocument();
    fail = false;
    await userEvent.click(screen.getByRole("button", { name: "Tentar novamente" }));
    expect(await screen.findByText("TS-2026-000021")).toBeInTheDocument();
  });
});

describe("InvoiceDetailPage", () => {
  it("pays an open invoice with the chosen simulated outcome", async () => {
    let paid = false;
    const api = mockApi({
      "GET /invoices/21": () => invoice(paid ? { status: "paid", display_status: "paid", paid_at: "2026-12-16T10:00:00Z" } : {}),
      "POST /invoices/21/pay": () => { paid = true; return { status: 201, body: payment({ status: "succeeded" }) }; },
    }, "customer");
    renderPage(<InvoiceDetailPage />, { path: "/faturas/21", params: { id: "21" } });
    expect(await screen.findByRole("heading", { name: "Fatura TS-2026-000021" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Anular" })).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Pagar (simulação)" }));
    await userEvent.click(screen.getByRole("button", { name: /Pagar R\$/ }));
    expect(await screen.findByText("Pagamento aprovado (simulação).")).toBeInTheDocument();
    const pay = api.writes()[0]!;
    expect(pay.body).toEqual({ outcome: "succeeded", amount_cents: 12990 });
    expect(pay.headers["Idempotency-Key"]).toMatch(/.+/);
    await waitFor(() => expect(screen.queryByRole("button", { name: "Pagar (simulação)" })).not.toBeInTheDocument());
    expect(screen.getByText("Paga em")).toBeInTheDocument();
  });

  it("reports a declined payment and keeps the same key on retry of the same dialog", async () => {
    const api = mockApi({
      "GET /invoices/21": invoice(),
      "POST /invoices/21/pay": () => apiError(409, "invoice_not_open", "Fatura não está em aberto."),
    }, "customer");
    renderPage(<InvoiceDetailPage />, { params: { id: "21" } });
    await userEvent.click(await screen.findByRole("button", { name: "Pagar (simulação)" }));
    await userEvent.click(screen.getByRole("radio", { name: "Recusado" }));
    const confirm = screen.getByRole("button", { name: /Pagar R\$/ });
    await userEvent.click(confirm);
    expect(await within(screen.getByRole("dialog")).findByText(/Fatura não está em aberto|não está/)).toBeInTheDocument();
    await userEvent.click(confirm);
    await waitFor(() => expect(api.writes()).toHaveLength(2));
    const [a, b] = api.writes() as [Call, Call];
    expect(a.body).toMatchObject({ outcome: "failed" });
    expect(a.headers["Idempotency-Key"]).toBe(b.headers["Idempotency-Key"]);
  });

  it("lets an admin void with a mandatory reason", async () => {
    const api = mockApi({ "GET /invoices/21": invoice(), "POST /invoices/21/void": invoice({ status: "void" }) });
    renderPage(<InvoiceDetailPage />, { params: { id: "21" } });
    await userEvent.click(await screen.findByRole("button", { name: "Anular" }));
    const dialog = screen.getByRole("dialog");
    const confirm = within(dialog).getByRole("button", { name: "Anular" });
    expect(confirm).toBeDisabled();
    await userEvent.type(within(dialog).getByLabelText("Motivo (obrigatório)"), "  Emitida em duplicidade ");
    await userEvent.click(confirm);
    expect(await screen.findByText("Fatura anulada.")).toBeInTheDocument();
    expect(api.writes()[0]!.body).toEqual({ reason: "Emitida em duplicidade" });
  });

  it("hides payment while a simulated payment is pending and lists attempts", async () => {
    mockApi({ "GET /invoices/21": invoice({
      discount: { cents: 1000, currency: "BRL" }, adjustments: { cents: -500, currency: "BRL" },
      payments: [payment(), payment({ id: 32, status: "failed", reference: "SIM-32", failure_reason: "saldo" })],
    }) });
    renderPage(<InvoiceDetailPage />, { params: { id: "21" } });
    expect(await screen.findByText("SIM-31")).toBeInTheDocument();
    expect(screen.getByText(/pagamento simulado pendente/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Pagar (simulação)" })).not.toBeInTheDocument();
    expect(screen.getByText("Descontos")).toBeInTheDocument();
    expect(screen.getByText("Ajustes")).toBeInTheDocument();
  });
});

describe("PaymentsPage", () => {
  it("lets staff approve a pending simulated payment", async () => {
    const api = mockApi({ "GET /payments": page([payment(), payment({ id: 33, status: "succeeded", reference: "SIM-33" })]),
      "POST /payments/31/resolve": payment({ status: "succeeded" }) }, "attendant");
    renderPage(<PaymentsPage />, { path: "/pagamentos" });
    expect(await screen.findByText("SIM-33")).toBeInTheDocument();
    expect(screen.getAllByRole("button", { name: "Aprovar" })).toHaveLength(1);
    await userEvent.click(screen.getByRole("button", { name: "Aprovar" }));
    expect(screen.getByRole("dialog")).toHaveTextContent("Aprovar pagamento simulado");
    await userEvent.click(screen.getByRole("button", { name: "Confirmar" }));
    expect(await screen.findByText("Pagamento resolvido.")).toBeInTheDocument();
    expect(api.writes()[0]!.body).toEqual({ outcome: "succeeded" });
    expect(api.writes()[0]!.headers["Idempotency-Key"]).toMatch(/.+/);
  });

  it("does not offer resolution to customers", async () => {
    mockApi({ "GET /payments": page([payment()]) }, "customer");
    renderPage(<PaymentsPage />, { path: "/pagamentos" });
    expect(await screen.findByText("SIM-31")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Aprovar" })).not.toBeInTheDocument();
  });
});
