import { expect, test } from "@playwright/test";
import { login } from "./helpers";

test("customer sees only their own area", async ({ page }) => {
  await login(page, "customer");
  const nav = page.getByRole("navigation", { name: "Menu principal" });
  await expect(nav.getByRole("link", { name: "Minha conta" })).toBeVisible();
  await expect(nav.getByRole("link", { name: "Clientes" })).toHaveCount(0);
  await expect(nav.getByRole("link", { name: "Auditoria" })).toHaveCount(0);
  await page.goto("/clientes");
  await expect(page.getByText("Você não tem permissão para acessar esta página.")).toBeVisible();
  await page.goto("/minha-conta");
  await expect(page.getByRole("heading", { name: "Assinaturas" })).toBeVisible();
  await page.getByRole("link", { name: /^\d+ notificações não lidas$/ }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Notificações" })).toBeVisible();
});

test("attendant cannot reach administration pages", async ({ page }) => {
  await login(page, "attendant");
  await page.goto("/contas");
  await expect(page.getByText("Você não tem permissão para acessar esta página.")).toBeVisible();
  await page.goto("/planos");
  await expect(page.getByRole("button", { name: /Novo plano/ })).toHaveCount(0);
});

test("API denies a customer even when the UI is bypassed", async ({ page }) => {
  await login(page, "customer");
  const status = await page.evaluate(async () => (await fetch("/api/v1/customers")).status);
  expect(status).toBe(403);
});
