import { describe, expect, it } from "vitest";
import { allowedRoles, NAV } from "@/components/nav";
import { homeFor } from "@/lib/auth";
import { safeNext } from "@/lib/redirect";

describe("route access", () => {
  it("restricts administrative pages to admins", () => {
    for (const path of ["/contas", "/auditoria", "/configuracoes"]) expect(allowedRoles(path)).toEqual(["admin"]);
  });
  it("keeps customers out of staff pages but allows their own areas", () => {
    expect(allowedRoles("/clientes/12")).not.toContain("customer");
    expect(allowedRoles("/painel")).not.toContain("customer");
    expect(allowedRoles("/faturas/3")).toContain("customer");
    expect(allowedRoles("/minha-conta")).toEqual(["customer"]);
    expect(allowedRoles("/notificacoes")).toEqual(["customer"]);
  });
  it("matches the most specific entry and ignores unknown paths", () => {
    expect(allowedRoles("/assinaturas/nova")).toEqual(NAV.find((n) => n.href === "/assinaturas")!.roles);
    expect(allowedRoles("/desconhecido")).toBeNull();
  });
  it("sends each role to its home page", () => {
    expect(homeFor("customer")).toBe("/minha-conta");
    expect(homeFor("admin")).toBe("/painel");
  });
});

describe("safeNext", () => {
  it.each(["/faturas/1", "/clientes?q=a"])("accepts %s", (p) => expect(safeNext(p)).toBe(p));
  it.each([null, "", "https://evil.example", "//evil.example", "/\\evil.example", "/login", "/login?next=/x", "javascript:alert(1)"])(
    "rejects %s", (p) => expect(safeNext(p)).toBeNull());
});
