import { expect, type Page } from "@playwright/test";

export const PASSWORD = process.env.E2E_PASSWORD ?? "";
export const ACCOUNTS = {
  admin: "admin@telesub.example.test",
  attendant: "atendimento@telesub.example.test",
  customer: "cliente@telesub.example.test",
} as const;

export async function login(page: Page, role: keyof typeof ACCOUNTS) {
  if (!PASSWORD) throw new Error("Set E2E_PASSWORD to the DEMO_PASSWORD used for telesub:demo_seed");
  await page.goto("/login");
  await page.getByLabel("E-mail").fill(ACCOUNTS[role]);
  await page.getByLabel("Senha").fill(PASSWORD);
  await page.getByRole("button", { name: "Entrar" }).click();
  await expect(page).toHaveURL(role === "customer" ? /\/minha-conta$/ : /\/painel$/);
}

export function unique(prefix: string) {
  return `${prefix} ${Date.now().toString(36)}${Math.floor(Math.random() * 1e4)}`;
}
