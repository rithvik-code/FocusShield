import test from "node:test";
import assert from "node:assert/strict";
import { createApp } from "../src/app.ts";
import { encryptToken } from "../src/crypto-utils.ts";
import { loadConfig } from "../src/config.ts";
import { MemoryStore } from "../src/store.ts";

/// Tests must not write the real data/ files.
function testApp() {
  return createApp({ store: new MemoryStore() });
}

test("health endpoint", async () => {
  const app = testApp();
  const res = await app.handle(new Request("http://localhost/health"));
  assert.equal(res.status, 200);
  const data = (await res.json()) as { ok: boolean };
  assert.equal(data.ok, true);
});

test("blocklist endpoint returns signed bundle", async () => {
  const app = testApp();
  const res = await app.handle(new Request("http://localhost/blocklist"));
  assert.equal(res.status, 200);
  const data = (await res.json()) as { version: string; sha256: string; signature: string; count: number };
  assert.ok(data.version.startsWith("bl-"));
  assert.equal(data.sha256.length, 64);
  assert.ok(data.signature.length > 0);
  assert.ok(data.count > 0);
});

test("verify/google missing fields -> 400", async () => {
  const app = testApp();
  const res = await app.handle(
    new Request("http://localhost/verify/google", { method: "POST", body: JSON.stringify({}) })
  );
  assert.equal(res.status, 400);
});

test("verify/google without service account -> retryable 503, never a fake 'not purchased'", async () => {
  const app = testApp();
  const res = await app.handle(
    new Request("http://localhost/verify/google", {
      method: "POST",
      body: JSON.stringify({ productId: "focusshield_unlock", purchaseToken: "fake-token" }),
    })
  );
  assert.equal(res.status, 503);
  const data = (await res.json()) as { unlocked: boolean; retry?: boolean; status?: string };
  assert.equal(data.unlocked, false);
  assert.equal(data.retry, true);
  assert.equal(data.status, "unavailable");
});

const TOKEN_KEY = Buffer.alloc(32, 7).toString("base64");
const ADMIN_KEY = "test-admin-key";

function adminApp(adminKey = ADMIN_KEY, tokenKey = TOKEN_KEY) {
  return createApp({
    config: { ...loadConfig(), adminApiKey: adminKey, tokenEncryptionKeyBase64: tokenKey },
    store: new MemoryStore(),
  });
}

async function seedEntitlement(app: ReturnType<typeof adminApp>, purchaseToken: string) {
  await app.store.upsertEntitlement({
    id: "ent-1",
    platform: "android",
    productId: "focusshield_unlock",
    originalTransactionId: "GPA.1234-5678",
    purchaseToken: encryptToken(purchaseToken, TOKEN_KEY),
    status: "active",
    createdAt: Date.now(),
    updatedAt: Date.now(),
  });
}

test("entitlements requires admin auth", async () => {
  const app = adminApp();
  const res = await app.handle(new Request("http://localhost/entitlements"));
  assert.equal(res.status, 401);
});

test("entitlements rejects a wrong bearer token", async () => {
  const app = adminApp();
  const res = await app.handle(
    new Request("http://localhost/entitlements", { headers: { authorization: "Bearer nope" } })
  );
  assert.equal(res.status, 401);
});

test("entitlements returns records for the admin bearer", async () => {
  const app = adminApp();
  const res = await app.handle(
    new Request("http://localhost/entitlements", {
      headers: { authorization: `Bearer ${ADMIN_KEY}` },
    })
  );
  assert.equal(res.status, 200);
  const data = (await res.json()) as { entitlements: unknown[] };
  assert.ok(Array.isArray(data.entitlements));
});

test("entitlements is disabled when no admin key is configured", async () => {
  const app = adminApp("");
  const res = await app.handle(
    new Request("http://localhost/entitlements", { headers: { authorization: "Bearer whatever" } })
  );
  assert.equal(res.status, 503);
});

test("restore requires the purchase token as proof", async () => {
  const app = adminApp();
  await seedEntitlement(app, "real-token");
  const res = await app.handle(
    new Request("http://localhost/restore", {
      method: "POST",
      body: JSON.stringify({ platform: "android", originalTransactionId: "GPA.1234-5678" }),
    })
  );
  assert.equal(res.status, 400);
});

test("restore rejects a mismatched purchase token", async () => {
  const app = adminApp();
  await seedEntitlement(app, "real-token");
  const res = await app.handle(
    new Request("http://localhost/restore", {
      method: "POST",
      body: JSON.stringify({
        platform: "android",
        originalTransactionId: "GPA.1234-5678",
        purchaseToken: "forged-token",
      }),
    })
  );
  assert.equal(res.status, 403);
});

test("restore for an unknown transaction does not mint a token", async () => {
  const app = adminApp();
  const res = await app.handle(
    new Request("http://localhost/restore", {
      method: "POST",
      body: JSON.stringify({
        platform: "android",
        originalTransactionId: "GPA.does-not-exist",
        purchaseToken: "anything",
      }),
    })
  );
  assert.equal(res.status, 200);
  const data = (await res.json()) as { unlocked: boolean; token?: string };
  assert.equal(data.unlocked, false);
  assert.equal(data.token, undefined);
});

test("restore with matching proof still fails closed without store verification", async () => {
  const app = adminApp();
  await seedEntitlement(app, "real-token");
  const res = await app.handle(
    new Request("http://localhost/restore", {
      method: "POST",
      body: JSON.stringify({
        platform: "android",
        originalTransactionId: "GPA.1234-5678",
        purchaseToken: "real-token",
      }),
    })
  );
  assert.equal(res.status, 200);
  const data = (await res.json()) as { unlocked: boolean; token?: string };
  // No Google service account configured in tests: store re-verification fails,
  // so no entitlement may be issued.
  assert.equal(data.unlocked, false);
  assert.equal(data.token, undefined);
});
