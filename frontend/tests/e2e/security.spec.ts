import { expect, test, type Page } from "@playwright/test";
import { login } from "./helpers";

const STAFF_PAGES = [
  "/painel", "/clientes", "/assinaturas", "/assinaturas/nova", "/faturas", "/pagamentos", "/planos", "/pacotes",
  "/servicos-adicionais", "/descontos", "/relatorios", "/contas", "/auditoria", "/configuracoes", "/seguranca",
];

// Collects CSP violations reported by the browser while the page is used.
function watchViolations(page: Page) {
  const violations: string[] = [];
  page.on("console", (msg) => {
    if (/Content Security Policy|Refused to (execute|apply|load)/i.test(msg.text())) violations.push(msg.text());
  });
  page.on("pageerror", (err) => violations.push(`pageerror: ${err.message}`));
  return violations;
}

test("pages are served with a per-request nonce CSP and no inline-script allowance", async ({ request }) => {
  const first = (await request.get("/login")).headers()["content-security-policy"] ?? "";
  const second = (await request.get("/login")).headers()["content-security-policy"] ?? "";
  const scriptSrc = first.split(";").find((d) => d.trim().startsWith("script-src")) ?? "";
  const styleSrc = first.split(";").find((d) => d.trim().startsWith("style-src ")) ?? "";

  expect(scriptSrc).toMatch(/'nonce-[A-Za-z0-9+/=]+'/);
  expect(scriptSrc).not.toContain("unsafe-inline");
  expect(styleSrc).toMatch(/'nonce-/);
  expect(styleSrc).not.toContain("unsafe-inline");
  expect(first).toContain("frame-ancestors 'none'");
  expect(second).not.toEqual(first);

  const api = (await request.get("/api/v1/health/live")).headers()["content-security-policy"];
  expect(api).toContain("default-src 'none'");
});

test("staff pages render under the strict CSP without violations", async ({ page }) => {
  const violations = watchViolations(page);
  await login(page, "admin");
  for (const path of STAFF_PAGES) {
    await page.goto(path);
    await expect(page.locator("main")).toBeVisible();
    await page.waitForLoadState("networkidle");
  }
  // MUI's style tags carry the nonce the server issued.
  const unnonced = await page.locator("style:not([nonce])").count();
  expect(unnonced).toBe(0);
  expect(violations).toEqual([]);
});

test("customer pages render under the strict CSP without violations", async ({ page }) => {
  const violations = watchViolations(page);
  await login(page, "customer");
  for (const path of ["/minha-conta", "/assinaturas", "/faturas", "/notificacoes", "/seguranca"]) {
    await page.goto(path);
    await expect(page.locator("main")).toBeVisible();
    await page.waitForLoadState("networkidle");
  }
  expect(violations).toEqual([]);
});
