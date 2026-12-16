"use client";

import { useCallback, useEffect, useState } from "react";
import { api } from "./api";

type Query = Record<string, string | number | boolean | undefined | null>;
type Result<T> = { key: string; data: T | null; error: unknown };

/**
 * GET with loading/error state, abort on change and a manual reload. State is
 * keyed by request, so `loading` is derived instead of set inside the effect.
 */
export function useResource<T>(path: string | null, query?: Query) {
  const [tick, setTick] = useState(0);
  const [result, setResult] = useState<Result<T> | null>(null);
  const queryJson = JSON.stringify(query ?? {});
  const key = path === null ? "" : `${path}?${queryJson}#${tick}`;

  useEffect(() => {
    if (path === null) return;
    const controller = new AbortController();
    api
      .get<T>(path, JSON.parse(queryJson) as Query, controller.signal)
      .then((data) => setResult({ key, data, error: null }))
      .catch((error) => {
        if (!controller.signal.aborted) setResult((prev) => ({ key, data: prev?.data ?? null, error }));
      });
    return () => controller.abort();
  }, [path, queryJson, key]);

  const reload = useCallback(() => setTick((t) => t + 1), []);
  // Local update after a mutation: settles the current request key, so the
  // page is not left "loading" if this runs before the first fetch resolves.
  const setData = useCallback((data: T) => setResult({ key, data, error: null }), [key]);
  const settled = result?.key === key;
  return {
    // Keeps the previous page's rows while the next one loads (no flicker).
    data: path === null ? null : (result?.data ?? null),
    error: settled ? result.error : null,
    loading: path !== null && !settled,
    reload,
    setData,
  };
}
