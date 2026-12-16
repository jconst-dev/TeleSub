import { expect, test } from "@playwright/test";
import { login, unique } from "./helpers";

test("attendant registers a customer, contracts a plan, and the invoice is paid (simulation)", async ({ page }) => {
  await login(page, "attendant");
  const name = unique("Cliente E2E");
  const email = `${name.split(" ").pop()}@example.test`;

  await page.goto("/clientes");
  await page.getByRole("button", { name: "Novo cliente" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Nome").fill(name);
  await dialog.getByLabel("E-mail").fill(email);
  await dialog.getByLabel("Data de nascimento").fill("1990-05-20");
  await dialog.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByRole("heading", { name })).toBeVisible();

  await page.getByRole("link", { name: "Nova assinatura" }).click();
  await expect(page.getByLabel("Cliente")).toHaveValue(new RegExp(name));
  await page.getByRole("combobox", { name: "Plano" }).click();
  await page.getByRole("option").first().click();
  await expect(page.getByText("Total mensal")).toBeVisible();
  await page.getByRole("button", { name: "Confirmar contratação" }).click();

  await expect(page).toHaveURL(/\/assinaturas\/\d+$/);
  await expect(page.getByText("Ativa", { exact: true })).toBeVisible();
  await page.getByRole("link", { name: /^TS-\d{4}-\d+$/ }).first().click();
  await expect(page).toHaveURL(/\/faturas\/\d+$/);
  await expect(page.getByText(/Documento de demonstração/)).toBeVisible();

  await page.getByRole("button", { name: "Pagar (simulação)" }).click();
  await page.getByRole("dialog").getByRole("button", { name: /^Pagar / }).click();
  await expect(page.getByText("Paga", { exact: true }).first()).toBeVisible();
});

test("quote warns about extras already included in a pack", async ({ page }) => {
  await login(page, "admin");
  await page.goto("/assinaturas/nova");
  await page.getByRole("radio", { name: "Pacote" }).check();
  await page.getByRole("combobox", { name: "Pacote" }).click();
  await page.getByRole("option").first().click();
  const included = page.getByText(/— já incluído no pacote/).first();
  await included.click();
  await expect(page.getByText(/Já incluído no pacote/)).toBeVisible();
});
