import type { Envelope } from "./types";

export class ApiError extends Error {
  constructor(
    readonly tag: string,
    readonly status: number,
    readonly body: Record<string, unknown>,
  ) {
    super(tag);
  }
}

export async function getJson<T>(
  path: string,
  params: Record<string, string | number | undefined> = {},
): Promise<Envelope<T>> {
  const query = new URLSearchParams();
  for (const [key, value] of Object.entries(params)) {
    if (value !== undefined) query.set(key, String(value));
  }
  const suffix = query.size > 0 ? `?${query}` : "";
  const response = await fetch(`${path}${suffix}`, { headers: { Accept: "application/json" } });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    throw new ApiError(String(body._tag ?? body.error ?? "RequestFailed"), response.status, body);
  }
  return body as Envelope<T>;
}
