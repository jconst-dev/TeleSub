import { expect, test } from "@playwright/test";
import { login } from "./helpers";

const PAGES = ["/painel", "/clientes", "/assinaturas", "/faturas", "/planos", "/relatorios"];

test("staff pages fit the viewport without horizontal page scroll", async ({ page }) => {
  await login(page, "admin");
  for (const path of PAGES) {
    await page.goto(path);
    await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
    const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    expect(overflow, `horizontal overflow on ${path}`).toBeLessThanOrEqual(1);
  }
});

test("navigation is reachable on every viewport", async ({ page, isMobile }) => {
  await login(page, "customer");
  const viewport = page.viewportSize()!;
  if (isMobile || viewport.width < 900) {
    await page.getByRole("button", { name: "Abrir menu" }).click();
  }
  await page.getByRole("link", { name: "Faturas" }).filter({ visible: true }).first().click();
  await expect(page).toHaveURL(/\/faturas$/);
  await expect(page.getByRole("heading", { name: "Minhas faturas" })).toBeVisible();
});
