import { expect, test } from "@playwright/test";
import { login, unique } from "./helpers";

const PAGES: [string, string][] = [
  ["/contas", "Contas de acesso"], ["/auditoria", "Auditoria"], ["/configuracoes", "Configurações"],
  ["/descontos", "Descontos"], ["/pagamentos", "Pagamentos"], ["/relatorios", "Relatórios"], ["/seguranca", "Senha e sessões"],
];

test("administration pages load without errors", async ({ page }) => {
  await login(page, "admin");
  for (const [path, heading] of PAGES) {
    await page.goto(path);
    await expect(page.getByRole("heading", { level: 1, name: heading })).toBeVisible();
    await expect(page.locator(".MuiAlert-standardError")).toHaveCount(0);
  }
});

test("admin publishes a plan and a new price version", async ({ page }) => {
  await login(page, "admin");
  const name = unique("Plano E2E");
  await page.goto("/planos");
  await page.getByRole("button", { name: "Novo plano" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Nome").fill(name);
  await dialog.getByLabel("Preço mensal (R$)").fill("79,90");
  await dialog.getByRole("button", { name: "Salvar" }).click();
  await page.getByLabel("Buscar").fill(name);
  const card = page.locator(".MuiCard-root", { hasText: name });
  await expect(card.getByText("R$ 79,90")).toBeVisible();

  // A second price for the same start date is rejected (versions never overlap).
  await card.getByRole("button", { name: "Preço" }).click();
  const priceDialog = page.getByRole("dialog");
  await priceDialog.getByLabel("Preço mensal (R$)").fill("89,90");
  await priceDialog.getByRole("button", { name: "Salvar" }).click();
  await expect(priceDialog.getByText(/Já existe um preço com início nesta data/)).toBeVisible();

  // Scheduling it for a future date works; the current price stays until then.
  const future = new Date(Date.now() + 40 * 86_400_000).toISOString().slice(0, 10);
  await priceDialog.getByLabel("Vigente a partir de").fill(future);
  await priceDialog.getByRole("button", { name: "Salvar" }).click();
  await expect(priceDialog).toBeHidden();
  await expect(card.getByText("R$ 79,90")).toBeVisible();
  await card.getByRole("button", { name: "Histórico" }).click();
  await expect(page.getByRole("dialog").getByText("R$ 89,90")).toBeVisible();
});
