import { act, render, renderHook, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { setCsrfToken } from "@/lib/api";
import { AuthProvider, useAuth } from "@/lib/auth";
import { useDebounced } from "@/lib/useDebounced";
import { useResource } from "@/lib/useResource";

const json = (status: number, body?: unknown) =>
  new Response(body === undefined ? null : JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

describe("useResource", () => {
  it("loads, exposes errors, reloads and skips null paths", async () => {
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(json(200, { value: 1 }))
      .mockResolvedValueOnce(json(500, { error: { code: "internal_error", message: "x" } }))
      .mockResolvedValueOnce(json(200, { value: 2 }));
    vi.stubGlobal("fetch", fetchMock);

    const { result } = renderHook(() => useResource<{ value: number }>("/thing", { q: "a" }));
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.data).toEqual({ value: 1 }));
    expect(fetchMock.mock.calls[0]?.[0]).toBe("/api/v1/thing?q=a");

    act(() => result.current.reload());
    await waitFor(() => expect(result.current.error).toBeTruthy());
    expect(result.current.data).toEqual({ value: 1 }); // previous data kept while showing the error

    act(() => result.current.reload());
    await waitFor(() => expect(result.current.data).toEqual({ value: 2 }));
    expect(result.current.error).toBeNull();

    const idle = renderHook(() => useResource(null));
    expect(idle.result.current).toMatchObject({ loading: false, data: null });
  });
});

describe("useResource.setData", () => {
  it("settles the current request even before the first fetch resolves", async () => {
    let resolve: (r: Response) => void = () => {};
    vi.stubGlobal("fetch", vi.fn(() => new Promise<Response>((r) => { resolve = r; })));
    const { result } = renderHook(() => useResource<{ value: number }>("/thing"));
    expect(result.current.loading).toBe(true);
    act(() => result.current.setData({ value: 9 }));
    expect(result.current).toMatchObject({ loading: false, data: { value: 9 }, error: null });
    await act(async () => resolve(json(200, { value: 1 })));
    await waitFor(() => expect(result.current.data).toEqual({ value: 1 }));
  });
});

describe("useDebounced", () => {
  it("emits the last value after the delay", () => {
    vi.useFakeTimers();
    const { result, rerender } = renderHook(({ v }) => useDebounced(v, 300), { initialProps: { v: "a" } });
    rerender({ v: "ab" });
    rerender({ v: "abc" });
    expect(result.current).toBe("a");
    act(() => vi.advanceTimersByTime(300));
    expect(result.current).toBe("abc");
    vi.useRealTimers();
  });
});

function Probe() {
  const { user, loading, login, logout, can } = useAuth();
  if (loading) return <p>carregando</p>;
  return (
    <div>
      <p>{user ? `logado:${user.role}:${can("admin") ? "admin" : "não-admin"}` : "anônimo"}</p>
      <button onClick={() => login("a@example.test", "senha-segura-123")}>entrar</button>
      <button onClick={() => logout()}>sair</button>
    </div>
  );
}

describe("AuthProvider", () => {
  it("restores, logs in, logs out and reacts to 401 broadcasts", async () => {
    setCsrfToken(null);
    const user = { id: 1, name: "Ana", email: "a@example.test", role: "admin", status: "active", customer_id: null, last_login_at: null };
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(json(401, { error: { code: "unauthenticated", message: "x" } })) // initial session
      .mockResolvedValueOnce(json(200, { csrf_token: "t0" })) // csrf before login
      .mockResolvedValueOnce(json(200, { user, csrf_token: "t1" })) // login
      .mockResolvedValueOnce(json(204)); // logout
    vi.stubGlobal("fetch", fetchMock);

    render(<AuthProvider><Probe /></AuthProvider>);
    expect(await screen.findByText("anônimo")).toBeInTheDocument();

    await userEvent.click(screen.getByText("entrar"));
    expect(await screen.findByText("logado:admin:admin")).toBeInTheDocument();

    await userEvent.click(screen.getByText("sair"));
    expect(await screen.findByText("anônimo")).toBeInTheDocument();
    const logoutCall = fetchMock.mock.calls[3] as [string, RequestInit & { headers: Record<string, string> }];
    expect(logoutCall[1].method).toBe("DELETE");
    expect(logoutCall[1].headers["X-CSRF-Token"]).toBe("t1"); // token rotated by login is used

    fetchMock.mockResolvedValueOnce(json(200, { csrf_token: "t2" })).mockResolvedValueOnce(json(200, { user, csrf_token: "t3" }));
    await userEvent.click(screen.getByText("entrar"));
    expect(await screen.findByText(/logado/)).toBeInTheDocument();
    act(() => { window.dispatchEvent(new CustomEvent("telesub:unauthorized")); });
    expect(await screen.findByText("anônimo")).toBeInTheDocument();
  });

  it("fails loudly when used outside the provider", () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    expect(() => renderHook(() => useAuth())).toThrow(/AuthProvider/);
  });
});
