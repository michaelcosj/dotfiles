import { expect, test } from "bun:test";
import { codexCreditExpiries, hubResponse, quotaWindows, sanitizeUsage, type CachedReading } from "./config/cliproxy-quota";

test("Codex windows use the reported duration and Unix reset time", () => {
  expect(quotaWindows("codex", { rate_limit: {
    primary_window: { used_percent: 0, limit_window_seconds: 18_000, reset_at: 1_800_000_000 },
    secondary_window: { used_percent: 82, limit_window_seconds: 604_800 },
  } })).toEqual([
    { id: "primary_window", kind: "session", label: "5 hours", usedPercent: 0,
      resetsAt: "2027-01-15T08:00:00.000Z" },
    { id: "secondary_window", kind: "weekly", label: "7 days", usedPercent: 82 },
  ]);
});

test("Claude missing readings are omitted rather than treated as zero", () => {
  expect(quotaWindows("claude", {
    five_hour: { resets_at: "2026-12-02T12:00:00Z" },
    seven_day: { utilization: 42, resets_at: "2026-12-08T12:00:00Z" },
  })).toEqual([
    { id: "weekly", kind: "weekly", label: "7 days", usedPercent: 42,
      resetsAt: "2026-12-08T12:00:00.000Z" },
  ]);
});

const token = "fake-fixture-key";
const url = "http://127.0.0.1/t3-usage-hub/v0/management/";
const codexUrl = "https://chatgpt.com/backend-api/wham/usage";
const creditsUrl = "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits";
const providerFixture = {
  codex: {
    plan_type: "private-plan", access_token: "credential-not-for-output",
    rate_limit: {
      primary_window: { used_percent: 42, limit_window_seconds: 2_592_000, reset_at: 1_800_000_000, private: "no" },
      secondary_window: { used_percent: "bad" },
    },
  },
  claude: {
    five_hour: { utilization: 27, resets_at: "2026-12-02T12:00:00Z" },
    seven_day: { utilization: 15, resets_at: "2026-12-08T12:00:00Z" },
    extra_usage: { is_enabled: true },
  },
};
const cache = () => ["codex", "claude"].map((s): CachedReading => {
  const provider = s as "codex" | "claude";
  const usage = sanitizeUsage(provider, providerFixture[provider]);
  return { provider, usage, at: Date.now(), reading: { id: `opaque-${provider}`, label: "private", windows: quotaWindows(provider, usage) } };
});
function request(path: string, method = "GET", payload?: unknown, key = token) {
  return new Request(url + path, { method, headers: { Authorization: `Bearer ${key}` },
    ...(payload === undefined ? {} : { body: JSON.stringify(payload) }) });
}

test("native hub account list has only synthetic IDs and filters stale readings", async () => {
  const list = cache();
  list[1]!.at = 0;
  const res = await hubResponse(request("auth-files"), list, token);
  expect(await res.json()).toEqual({ files: [{ provider: "codex", id: "opaque-codex", auth_index: "opaque-codex" }] });
  expect(res.headers.get("cache-control")).toBe("no-store");
});

test("native hub supplies checked quota fields and durations only", async () => {
  const list = cache();
  const codex = await hubResponse(request("api-call", "POST", {
    auth_index: "opaque-codex", method: "GET", url: codexUrl, header: { Authorization: "ignored" },
  }), list, token);
  const claude = await hubResponse(request("api-call", "POST", {
    auth_index: "opaque-claude", method: "GET", url: "https://api.anthropic.com/api/oauth/usage",
  }), list, token);
  expect(JSON.parse((await codex.json()).body)).toEqual({ rate_limit: {
    primary_window: { used_percent: 42, limit_window_seconds: 2_592_000, reset_at: 1_800_000_000 },
  } });
  expect(JSON.parse((await claude.json()).body)).toEqual({
    five_hour: { utilization: 27, resets_at: "2026-12-02T12:00:00.000Z" },
    seven_day: { utilization: 15, resets_at: "2026-12-08T12:00:00.000Z" },
  });
});

test("Codex reset credits retain only distinct available expiries in order", () => {
  const now = Date.parse("2026-12-02T00:00:00Z");
  const soon = "2026-12-05T00:00:00.000Z";
  const later = "2026-12-09T00:00:00.000Z";
  const credit = { id: "not-for-output", expires_at: later, status: "available",
    reset_type: "codex_rate_limits", private: "unused" };
  expect(codexCreditExpiries({ credits: [credit, { ...credit, id: "other", expires_at: soon },
    { ...credit, id: "third", expires_at: soon }, credit,
    { ...credit, id: "used", status: "redeemed" },
    { ...credit, id: "expired", expires_at: new Date(now).toISOString() },
    { ...credit, id: "invalid", expires_at: "not-a-date" },
    { ...credit, id: "unrelated", reset_type: "unrelated" }, null,
  ] }, now)).toEqual([soon, soon, later]);
  expect(codexCreditExpiries({ credits: [] }, now)).toEqual([]);
  expect(codexCreditExpiries({}, now)).toBeUndefined();
});

test("native hub lists cached credits for Codex only using display-only IDs", async () => {
  const list = cache();
  const future = new Date(Date.now() + 3600_000).toISOString();
  const expired = new Date(Date.now() - 3600_000).toISOString();
  list[0]!.creditExpiries = [expired, future, future];
  list[1]!.creditExpiries = [future];
  const readCredits = (id: string) => hubResponse(request("api-call", "POST", {
    auth_index: id, method: "GET", url: creditsUrl,
  }), list, token);
  const result = await (await readCredits("opaque-codex")).json();
  expect(result.status_code).toBe(200);
  expect(JSON.parse(result.body)).toEqual({ credits: [1, 2].map((n) => ({
    id: `display-only-${n}`, status: "available", reset_type: "codex_rate_limits", expires_at: future,
  })) });
  expect((await readCredits("opaque-claude")).status).toBe(404);
  list[0]!.creditExpiries = [];
  expect(JSON.parse((await (await readCredits("opaque-codex")).json()).body)).toEqual({ credits: [] });
  list[0]!.at = 0;
  expect((await readCredits("opaque-codex")).status).toBe(404);
});

test("native hub denies reset, auth file management, arbitrary URLs, and proxy requests", async () => {
  const list = cache();
  const base = { auth_index: "opaque-codex", method: "GET", url: codexUrl };
  for (const [req, status] of [
    [request("auth-files", "GET", undefined, "wrong-key"), 401],
    [request("auth-files", "DELETE"), 405],
    [request("auth-files?download=true"), 404],
    [request("auth-files/download"), 404],
    [request("reset-quota", "POST", base), 404],
    [request("api-call", "POST", { ...base, url: "http://127.0.0.1:8317/v0/management/auth-files" }), 404],
    [request("api-call", "POST", { ...base, url: creditsUrl }), 404],
    [request("api-call", "POST", { ...base, url: `${creditsUrl}/consume` }), 404],
    [request("api-call", "POST", { ...base, method: "POST", url: `${creditsUrl}/consume`,
      data: JSON.stringify({ credit_id: "display-only-1" }) }), 400],
    [request("api-call", "POST", { ...base, auth_index: "real-proxy-id" }), 404],
    [request("api-call", "POST", { ...base, method: "POST" }), 400],
    [request("api-call", "POST", { ...base, data: "something" }), 400],
    [request("api-call", "POST", null), 400],
  ] as const) expect((await hubResponse(req, list, token)).status).toBe(status);
  expect((await hubResponse(request("auth-files"), list)).status).toBe(404);
});
