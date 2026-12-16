import { describe, expect, it } from "vitest";
import { formatBp, formatCents, formatDate, label, parseMoneyInput, parsePercentInput } from "@/lib/format";

const nbsp = (s: string) => s.replace(/ /g, " ");

describe("formatCents", () => {
  it("formats integer cents as BRL", () => {
    expect(nbsp(formatCents(123456))).toBe("R$ 1.234,56");
    expect(nbsp(formatCents(5))).toBe("R$ 0,05");
    expect(nbsp(formatCents(-990))).toBe("-R$ 9,90");
  });
  it("renders missing values as a dash", () => {
    expect(formatCents(null)).toBe("—");
    expect(formatCents(undefined)).toBe("—");
  });
});

describe("formatDate", () => {
  it("formats ISO dates without timezone shifts", () => {
    expect(formatDate("2026-01-01")).toBe("01/01/2026");
    expect(formatDate("2024-02-29T03:00:00Z")).toBe("29/02/2024");
    expect(formatDate(null)).toBe("—");
  });
});

describe("parseMoneyInput", () => {
  it.each([
    ["99,90", "99.90"], ["1.234,56", "1234.56"], ["R$ 10", "10"], ["10.5", "10.5"], ["0,01", "0.01"],
  ])("parses %s", (input, expected) => expect(parseMoneyInput(input)).toBe(expected));

  it.each(["", "abc", "1,234", "10.999", "-5", "1e3"])("rejects %s", (input) => expect(parseMoneyInput(input)).toBeNull());
});

describe("labels", () => {
  it("translates known values and falls back to the raw value", () => {
    expect(label("invoice", "overdue")).toBe("Vencida");
    expect(label("subscription", "unknown")).toBe("unknown");
    expect(formatBp(1250)).toBe("12,5%");
  });
});

describe("parsePercentInput", () => {
  it.each([
    ["12", 1200], ["12,5", 1250], ["12.5", 1250], ["0,01", 1], ["100", 10000], [" 7,25 % ", 725],
  ])("parses %s", (input, expected) => expect(parsePercentInput(input)).toBe(expected));

  it.each(["", "0", "100,01", "1.000,5", "12,345", "abc", "-5", "1e2"])("rejects %s", (input) => {
    expect(parsePercentInput(input)).toBeNull();
  });
});
