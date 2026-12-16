import { expect, test } from "@playwright/test";
import { ACCOUNTS, login } from "./helpers";

test("rejects invalid credentials without revealing which field is wrong", async ({ page }) => {
  await page.goto("/login");
  await page.getByLabel("E-mail").fill(ACCOUNTS.admin);
  await page.getByLabel("Senha").fill("wrong-password-123");
  await page.getByRole("button", { name: "Entrar" }).click();
  await expect(page.locator("form").getByRole("alert")).toHaveText("E-mail ou senha inválidos.");
});

test("redirects anonymous visitors to the login page, then back", async ({ page }) => {
  await page.goto("/faturas");
  await expect(page).toHaveURL(/\/login\?next=%2Ffaturas/);
});

test("admin signs in, sees the dashboard and signs out", async ({ page }) => {
  await login(page, "admin");
  await expect(page.getByRole("heading", { level: 1 })).toContainText("Olá");
  await expect(page.getByText("Receita recorrente (MRR)")).toBeVisible();
  await page.getByRole("button", { name: "Menu da conta" }).click();
  await page.getByRole("menuitem", { name: "Sair" }).click();
  await expect(page).toHaveURL(/\/login/);
  await page.goto("/painel");
  await expect(page).toHaveURL(/\/login/);
});
