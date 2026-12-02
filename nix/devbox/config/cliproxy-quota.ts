import { createHash, timingSafeEqual } from "node:crypto";
import { readFile } from "node:fs/promises";
import { join } from "node:path";

function window(
  id: string, kind: "session" | "weekly" | "other", label: string,
  percent: unknown, resetAt: Date,
) {
  if (typeof percent !== "number" || !Number.isFinite(percent) || percent < 0) return [];
  return [{ id, kind, label, usedPercent: Math.min(percent, 100),
    ...(Number.isFinite(resetAt.getTime()) ? { resetsAt: resetAt.toISOString() } : {}),
  }];
}

type CodexWindow = { used_percent?: number; reset_at?: number; limit_window_seconds?: number };
type ClaudeWindow = { utilization?: number; resets_at?: string };
type Usage = {
  rate_limit?: { primary_window?: CodexWindow; secondary_window?: CodexWindow };
  five_hour?: ClaudeWindow;
  seven_day?: ClaudeWindow;
};
export function quotaWindows(provider: "codex" | "claude", usage: Usage) {
  if (provider === "claude") {
    return [
      ...window("session", "session", "5 hours", usage.five_hour?.utilization,
        new Date(usage.five_hour?.resets_at ?? "")),
      ...window("weekly", "weekly", "7 days", usage.seven_day?.utilization,
        new Date(usage.seven_day?.resets_at ?? "")),
    ];
  }
  return (["primary_window", "secondary_window"] as const).flatMap((id) => {
    const data = usage.rate_limit?.[id];
    const seconds = data?.limit_window_seconds;
    const kind = seconds === 18_000 ? "session" : seconds === 604_800 ? "weekly" : "other";
    const label = kind === "session" ? "5 hours" : kind === "weekly" ? "7 days" :
      id === "primary_window" ? "Primary limit" : "Secondary limit";
    return window(id, kind, label, data?.used_percent, new Date((data?.reset_at ?? NaN) * 1000));
  });
}

const READ_INTERVAL = 5 * 60_000;
const MAX_AGE = 20 * 60_000;
const sources = {
  codex: "https://chatgpt.com/backend-api/wham/usage",
  claude: "https://api.anthropic.com/api/oauth/usage",
} as const;
const CODEX_CREDITS_URL = "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits";
type Provider = keyof typeof sources;
type AuthFile = {
  id: string;
  auth_index: string;
  provider: Provider;
  disabled?: boolean;
  id_token?: { chatgpt_account_id?: string };
};
type Reading = { id: string; label: string; windows: ReturnType<typeof quotaWindows> };
export type CachedReading = {
  reading: Reading;
  provider: Provider;
  usage: Usage;
  at: number;
  creditExpiries?: string[];
};

// Return one expiry per available credit. Discard the provider's identifiers.
export function codexCreditExpiries(body: unknown, now = Date.now()): string[] | undefined {
  const credits = (body as { credits?: unknown } | null)?.credits;
  if (!Array.isArray(credits)) return;
  const found = new Map<string, number>();
  for (const credit of credits) {
    if (typeof credit?.id !== "string" || !credit.id || credit.status !== "available" ||
        credit.reset_type !== "codex_rate_limits" || typeof credit.expires_at !== "string") continue;
    const expiry = Date.parse(credit.expires_at);
    if (expiry > now) found.set(credit.id, Math.min(found.get(credit.id) ?? expiry, expiry));
  }
  return [...found.values()].sort((a, b) => a - b).map((expiry) => new Date(expiry).toISOString());
}

const finitePercent = (value: unknown) =>
  typeof value === "number" && Number.isFinite(value) && value >= 0 ? Math.min(value, 100) : undefined;
const positiveInteger = (value: unknown) =>
  typeof value === "number" && Number.isSafeInteger(value) && value > 0 ? value : undefined;

// Project the provider reply onto quota fields. Never keep the original body,
// account identifiers, credentials, plans, or redeemable reset credits.
export function sanitizeUsage(provider: Provider, body: unknown): Usage {
  if (typeof body !== "object" || body === null) return {};
  const usage = body as Usage;
  if (provider === "codex") {
    const prune = (input?: CodexWindow): CodexWindow | undefined => {
      const used_percent = finitePercent(input?.used_percent);
      if (used_percent === undefined) return;
      return { used_percent, reset_at: positiveInteger(input?.reset_at),
        limit_window_seconds: positiveInteger(input?.limit_window_seconds) };
    };
    return { rate_limit: {
      primary_window: prune(usage.rate_limit?.primary_window),
      secondary_window: prune(usage.rate_limit?.secondary_window),
    } };
  }
  const prune = (input?: ClaudeWindow): ClaudeWindow | undefined => {
    const utilization = finitePercent(input?.utilization);
    if (utilization === undefined) return;
    const reset = typeof input?.resets_at === "string" ? Date.parse(input.resets_at) : NaN;
    return { utilization, resets_at: Number.isFinite(reset) ? new Date(reset).toISOString() : undefined };
  };
  return { five_hour: prune(usage.five_hour), seven_day: prune(usage.seven_day) };
}

const HUB_PATH = "/t3-usage-hub/v0/management/";

// Native T3 Code expects two CLIProxyAPI-shaped operations. They are answered
// from cache only. The synthetic identifiers do not map back to auth indices.
export async function hubResponse(request: Request, cache: Iterable<CachedReading>, token?: string) {
  const url = new URL(request.url);
  if (url.search || !url.pathname.startsWith(HUB_PATH)) return new Response(null, { status: 404 });
  const route = url.pathname.slice(HUB_PATH.length);
  const method = route === "auth-files" ? "GET" : route === "api-call" ? "POST" : undefined;
  if (!method || !token) return new Response(null, { status: 404 });
  if (request.method !== method) return new Response(null, { status: 405, headers: { Allow: method } });
  const supplied = Buffer.from(request.headers.get("authorization") ?? "");
  const expected = Buffer.from(`Bearer ${token}`);
  if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) {
    return new Response(null, { status: 401 });
  }
  const now = Date.now();
  const readings = [...cache].filter(({ at }) => now - at <= MAX_AGE);
  const respond = (body: object) => Response.json(body, { headers: { "Cache-Control": "no-store" } });
  if (route === "auth-files") {
    return respond({ files: readings.map(({ provider, reading }) => ({
      provider, id: reading.id, auth_index: reading.id,
    })) });
  }
  const payload = await request.json().catch(() => null);
  if (!payload || typeof payload !== "object" || Array.isArray(payload) ||
      payload.method !== "GET" || typeof payload.auth_index !== "string" ||
      typeof payload.url !== "string" || Object.hasOwn(payload, "data")) {
    return new Response(null, { status: 400 });
  }
  const source = readings.find(({ reading }) => reading.id === payload.auth_index);
  if (!source) return new Response(null, { status: 404 });
  if (payload.url === sources[source.provider]) {
    return respond({ status_code: 200, body: JSON.stringify(source.usage) });
  }
  if (payload.url === CODEX_CREDITS_URL && source.provider === "codex" && source.creditExpiries !== undefined) {
    const credits = source.creditExpiries.filter((expiry) => Date.parse(expiry) > now)
      .map((expires_at, index) => ({ id: `display-only-${index + 1}`, status: "available",
        reset_type: "codex_rate_limits", expires_at }));
    return respond({ status_code: 200, body: JSON.stringify({ credits }) });
  }
  return new Response(null, { status: 404 });
}

async function serve() {
  const credentialDir = process.env.CREDENTIALS_DIRECTORY;
  const runtimeDir = process.env.RUNTIME_DIRECTORY;
  if (!credentialDir || !runtimeDir) throw new Error("Expected a systemd credential and runtime directory");
  const key = (await Bun.file(join(credentialDir, "management-key")).text()).trim();
  if (!/^[\x21-\x7e]+$/.test(key)) throw new Error("Invalid management credential");
  const hubToken = await readFile(join(credentialDir, "hub-key"), "utf8").then((raw) => raw.trim()).catch((error) => {
    if (error.code !== "ENOENT") throw error;
    return undefined;
  });
  if (hubToken !== undefined && (!/^[0-9a-f]{64}$/.test(hubToken) || hubToken === key)) {
    throw new Error("Invalid quota hub credential");
  }

  const management = async (action: "auth-files" | "api-call", body?: object) => {
    const response = await fetch(`http://127.0.0.1:8317/v0/management/${action}`, {
      method: body ? "POST" : "GET",
      headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: body && JSON.stringify(body),
      redirect: "error",
      signal: AbortSignal.timeout(8_000),
      proxy: "",
    });
    if (!response.ok) throw new Error(`management HTTP ${response.status}`);
    return response.json();
  };
  let cache = new Map<string, CachedReading>();
  async function refresh() {
    try {
      const { files } = await management("auth-files") as { files: AuthFile[] };
      const accounts = files.filter((file) => file && !file.disabled &&
        (file.provider === "codex" || file.provider === "claude") &&
        typeof file.id === "string" && typeof file.auth_index === "string" && file.auth_index)
        .sort((a, b) => a.id.localeCompare(b.id));
      const ordinal = { codex: 0, claude: 0 };
      const next = new Map<string, CachedReading>();
      await Promise.all(accounts.map(async (account) => {
        const { provider } = account;
        const id = `${provider}-${createHash("sha256").update(account.id).digest("hex").slice(0, 16)}`;
        const label = `${provider === "codex" ? "Codex" : "Claude"} ${++ordinal[provider]}`;
        const workspace = account.id_token?.chatgpt_account_id;
        const header = provider === "codex" ? {
          "Content-Type": "application/json", "OpenAI-Beta": "codex-1", Originator: "Codex Desktop",
          ...(workspace ? { "Chatgpt-Account-Id": workspace } : {}),
        } : { "anthropic-beta": "oauth-2025-04-20", "User-Agent": "claude-code/2.1.273" };
        // Only the background refresh supplies these fixed URLs and headers.
        const readProvider = async (url: (typeof sources)[Provider] | typeof CODEX_CREDITS_URL): Promise<unknown> => {
          const result = await management("api-call", {
            auth_index: account.auth_index, method: "GET", url,
            header: { Authorization: "Bearer $TOKEN$", ...header },
          }) as { status_code: number; body: string };
          if (!Number.isInteger(result.status_code) || result.status_code < 200 || result.status_code >= 300) {
            throw new Error(`upstream HTTP ${Number(result.status_code)}`);
          }
          return JSON.parse(result.body);
        };
        const readUsage = async () => {
          const usage = sanitizeUsage(provider, await readProvider(sources[provider]));
          const windows = quotaWindows(provider, usage);
          if (!windows.length) throw new Error("No quota windows");
          return { reading: { id, label, windows }, provider, usage, at: Date.now() };
        };
        const [usage, credits] = await Promise.allSettled([
          readUsage(),
          hubToken && provider === "codex" ? readProvider(CODEX_CREDITS_URL).then((body) => codexCreditExpiries(body)) : undefined,
        ]);
        if (usage.status === "rejected") console.warn(`${label}: no new quota reading`);
        if (hubToken && provider === "codex" && (credits.status === "rejected" || credits.value === undefined)) {
          console.warn(`${label}: no new reset credit reading`);
        }
        const reading = usage.status === "fulfilled" ? usage.value : cache.get(id);
        if (reading) next.set(id, { ...reading, creditExpiries: credits.status === "fulfilled" ? credits.value : undefined });
      }));
      cache = next;
    } catch {
      console.warn("Could not refresh the CLIProxyAPI quota account list");
    }
  }

  // Keep the native hub off the inference gateway and off the tailnet.
  // A separate, quota-only key enables this listener. It has no authority at
  // CLIProxyAPI and there is no forwarding path from this listener to it.
  if (hubToken) {
    Bun.serve({
      hostname: "127.0.0.1",
      port: 18320,
      maxRequestBodySize: 8192,
      fetch: (request) => hubResponse(request, cache.values(), hubToken),
    });
  }

  Bun.serve({
    unix: join(runtimeDir, "http.sock"),
    maxRequestBodySize: 8192,
    fetch(request) {
      if (new URL(request.url).pathname !== "/t3-quota") return new Response(null, { status: 404 });
      if (request.method !== "GET") return new Response(null, { status: 405, headers: { Allow: "GET" } });
      const accounts = [...cache.values()].filter(({ at }) => Date.now() - at <= MAX_AGE)
        .map(({ reading }) => reading).sort((a, b) => a.label.localeCompare(b.label));
      if (!accounts.length) return new Response("Quota data unavailable\n", { status: 503 });
      return Response.json({ version: 1, accounts }, { headers: { "Cache-Control": "no-store" } });
    },
  });
  void refresh();
  setInterval(refresh, READ_INTERVAL);
}

if (import.meta.main) await serve();
