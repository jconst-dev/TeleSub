import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";
import { login } from "./helpers";

// Automated WCAG 2.1 A/AA checks with axe-core. They catch roughly a third of
// accessibility problems (contrast, names, roles, landmarks, labels); keyboard
// flows and screen reader wording are covered by the other specs and by the
// manual review recorded in docs/accessibility.md.
const STAFF = ["/painel", "/clientes", "/assinaturas", "/assinaturas/nova", "/faturas", "/pagamentos", "/planos",
  "/descontos", "/relatorios", "/contas", "/auditoria", "/configuracoes", "/seguranca"];
const CUSTOMER = ["/minha-conta", "/assinaturas", "/faturas", "/notificacoes", "/planos"];

async function audit(page: Page, path: string) {
  await page.goto(path);
  await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
  await expect(page.getByRole("status")).toHaveCount(0);
  const result = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"]).analyze();
  return result.violations.map((v) => `${path} ${v.id} (${v.impact}): ${v.nodes.slice(0, 3).map((n) => n.target.join(" ")).join(" | ")}`);
}

test("login page has no WCAG A/AA violations", async ({ page }) => {
  await page.goto("/login");
  const result = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"]).analyze();
  expect(result.violations.map((v) => v.id)).toEqual([]);
});

test("staff pages have no WCAG A/AA violations", async ({ page }) => {
  await login(page, "admin");
  const found: string[] = [];
  for (const path of STAFF) found.push(...await audit(page, path));
  expect(found).toEqual([]);
});

test("customer pages have no WCAG A/AA violations", async ({ page }) => {
  await login(page, "customer");
  const found: string[] = [];
  for (const path of CUSTOMER) found.push(...await audit(page, path));
  expect(found).toEqual([]);
});
