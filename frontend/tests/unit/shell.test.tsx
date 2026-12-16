import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it } from "vitest";
import { apiError, mockApi, nav, renderPage, userFor } from "./harness";
import LoginPage from "@/app/login/page";
import { AppShell } from "@/components/AppShell";

describe("LoginPage", () => {
  it("logs in and sends staff to the dashboard", async () => {
    const api = mockApi({ "POST /auth/login": { user: userFor("attendant"), csrf_token: "rotated" } }, null);
    renderPage(<LoginPage />, { path: "/login" });
    const submit = await screen.findByRole("button", { name: "Entrar" });
    expect(submit).toBeDisabled();
    await userEvent.type(screen.getByLabelText(/E-mail/), "  attendant@example.test ");
    await userEvent.type(screen.getByLabelText(/Senha/), "secret-pass");
    await userEvent.click(submit);
    await waitFor(() => expect(nav.replace).toHaveBeenCalledWith("/painel"));
    const login = api.calls.find((c) => c.method === "POST" && c.path === "/auth/login")!;
    expect(login.body).toEqual({ email: "attendant@example.test", password: "secret-pass" });
    expect(login.headers["X-CSRF-Token"]).toBe("csrf-test");
  });

  it("honours a safe ?next= and ignores an external one", async () => {
    mockApi({}, "customer");
    renderPage(<LoginPage />, { path: "/login", search: "next=/faturas/3" });
    await waitFor(() => expect(nav.replace).toHaveBeenCalledWith("/faturas/3"));

    mockApi({}, "customer");
    renderPage(<LoginPage />, { path: "/login", search: "next=https://evil.example" });
    await waitFor(() => expect(nav.replace).toHaveBeenCalledWith("/minha-conta"));
  });

  it("shows invalid credentials and rate limit messages", async () => {
    let attempt = 0;
    mockApi({
      "POST /auth/login": () => (++attempt === 1 ? apiError(401, "invalid_credentials") : apiError(429, "rate_limited")),
    }, null);
    renderPage(<LoginPage />, { path: "/login" });
    await userEvent.type(await screen.findByLabelText(/E-mail/), "x@example.test");
    await userEvent.type(screen.getByLabelText(/Senha/), "wrong");
    await userEvent.click(screen.getByRole("button", { name: "Entrar" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("E-mail ou senha inválidos.");
    await userEvent.click(screen.getByRole("button", { name: "Entrar" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Muitas tentativas");
    expect(nav.replace).not.toHaveBeenCalled();
  });
});

describe("AppShell", () => {
  it("redirects anonymous visitors to login keeping the target", async () => {
    mockApi({}, null);
    renderPage(<AppShell><p>conteúdo</p></AppShell>, { path: "/faturas" });
    await waitFor(() => expect(nav.replace).toHaveBeenCalledWith("/login?next=%2Ffaturas"));
    expect(screen.queryByText("conteúdo")).not.toBeInTheDocument();
  });

  it("shows only the menu entries of the role and marks the current one", async () => {
    mockApi({}, "attendant");
    renderPage(<AppShell><p>conteúdo</p></AppShell>, { path: "/clientes/4" });
    expect(await screen.findByText("conteúdo")).toBeInTheDocument();
    const menu = screen.getAllByRole("navigation", { name: "Menu principal" })[0]!;
    expect(within(menu).getByRole("link", { name: "Clientes" })).toHaveAttribute("aria-current", "page");
    expect(within(menu).queryByRole("link", { name: "Auditoria" })).not.toBeInTheDocument();
    expect(within(menu).queryByRole("link", { name: "Minha conta" })).not.toBeInTheDocument();
  });

  it("blocks a page the role may not open", async () => {
    mockApi({}, "attendant");
    renderPage(<AppShell><p>conteúdo</p></AppShell>, { path: "/configuracoes" });
    expect(await screen.findByText("Você não tem permissão para acessar esta página.")).toBeInTheDocument();
    expect(screen.queryByText("conteúdo")).not.toBeInTheDocument();
  });

  it("shows the customer's unread count and logs out", async () => {
    const api = mockApi({ "GET /notifications": { data: [], meta: { unread: 3 } } }, "customer");
    renderPage(<AppShell><p>conteúdo</p></AppShell>, { path: "/minha-conta" });
    expect(await screen.findByRole("link", { name: "3 notificações não lidas" })).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Menu da conta" }));
    await userEvent.click(await screen.findByRole("menuitem", { name: "Sair" }));
    await waitFor(() => expect(nav.replace).toHaveBeenCalledWith("/login"));
    expect(api.calls.some((c) => c.method === "DELETE" && c.path === "/auth/session")).toBe(true);
  });
});
