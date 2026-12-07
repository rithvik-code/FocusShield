import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createApp } from "../src/app.ts";
import { loadConfig, type AppConfig } from "../src/config.ts";
import { MemoryStore } from "../src/store.ts";
import { UpiOrders, UPI_PRODUCT_ID } from "../src/upi.ts";

const ADMIN_KEY = "admin-test-key";
const VPA = "itzrithvik769@okaxis";

function upiApp(overrides: Partial<AppConfig["upi"]> = {}, adminKey = ADMIN_KEY) {
  const base = loadConfig();
  const config: AppConfig = {
    ...base,
    adminApiKey: adminKey,
    upi: {
      ...base.upi,
      payeeVpa: VPA,
      payeeName: "FocusShield",
      amountPaise: 19900,
      orderTtlMs: 60_000,
      enabled: true,
      ...overrides,
    },
  };
  return createApp({ config, store: new MemoryStore(), upiOrders: new UpiOrders() });
}

async function createOrder(app: ReturnType<typeof upiApp>, body: unknown = {}) {
  const res = await app.handle(
    new Request("http://localhost/upi/orders", { method: "POST", body: JSON.stringify(body) })
  );
  return {
    res,
    data: (await res.json()) as {
      orderId: string;
      reference: string;
      amountPaise: number;
      claimToken: string;
      recoveryCode: string;
      upiUri: string;
      payeeVpa: string;
      status: string;
    },
  };
}

function restoreOrder(
  app: ReturnType<typeof upiApp>,
  reference: string,
  recoveryCode: string
) {
  return app.handle(
    new Request("http://localhost/upi/restore", {
      method: "POST",
      body: JSON.stringify({ reference, recoveryCode }),
    })
  );
}

function getOrder(app: ReturnType<typeof upiApp>, orderId: string, claim?: string) {
  const query = claim === undefined ? "" : `?claim=${encodeURIComponent(claim)}`;
  return app.handle(new Request(`http://localhost/upi/orders/${orderId}${query}`));
}

function confirmOrder(app: ReturnType<typeof upiApp>, orderId: string, key?: string) {
  const headers: Record<string, string> = {};
  if (key !== undefined) headers["authorization"] = `Bearer ${key}`;
  return app.handle(
    new Request(`http://localhost/upi/orders/${orderId}/confirm`, { method: "POST", headers })
  );
}

test("upi order uses the server price and payee, ignoring client input", async () => {
  const app = upiApp();
  const { res, data } = await createOrder(app, { amountPaise: 1, payeeVpa: "attacker@bank" });

  assert.equal(res.status, 201);
  assert.equal(data.amountPaise, 19900);
  assert.equal(data.payeeVpa, VPA);
  assert.match(data.reference, /^FS-[A-Z0-9]{6}$/);
  assert.ok(data.claimToken.length >= 32);
  assert.ok(data.upiUri.startsWith("upi://pay?"));
  assert.ok(decodeURIComponent(data.upiUri).includes(`pa=${VPA}`));
  assert.ok(decodeURIComponent(data.upiUri).includes(data.reference));
  assert.equal(data.status, "pending");
});

test("reading an order requires its claim secret", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);

  assert.equal((await getOrder(app, data.orderId)).status, 403);
  assert.equal((await getOrder(app, data.orderId, "wrong-secret")).status, 403);
  assert.equal((await getOrder(app, data.orderId, data.claimToken)).status, 200);
});

test("a pending order never yields an unlock", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);

  const res = await getOrder(app, data.orderId, data.claimToken);
  const body = (await res.json()) as { unlocked?: boolean; token?: string; status: string };
  assert.equal(body.status, "pending");
  assert.equal(body.unlocked, undefined);
  assert.equal(body.token, undefined);
});

test("only an admin can confirm payment", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);

  assert.equal((await confirmOrder(app, data.orderId)).status, 401);
  assert.equal((await confirmOrder(app, data.orderId, "wrong-key")).status, 401);

  const unconfigured = upiApp({}, "");
  const other = await createOrder(unconfigured);
  assert.equal((await confirmOrder(unconfigured, other.data.orderId, "anything")).status, 503);

  assert.equal((await confirmOrder(app, data.orderId, ADMIN_KEY)).status, 200);
});

test("a confirmed order issues a verifiable signed unlock, idempotently", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);

  await confirmOrder(app, data.orderId, ADMIN_KEY);

  for (let attempt = 0; attempt < 2; attempt++) {
    const res = await getOrder(app, data.orderId, data.claimToken);
    assert.equal(res.status, 200);
    const body = (await res.json()) as {
      unlocked: boolean;
      token: string;
      productId: string;
      originalTransactionId: string;
    };
    assert.equal(body.unlocked, true);
    assert.equal(body.productId, UPI_PRODUCT_ID);
    assert.equal(body.originalTransactionId, data.reference);

    const payload = app.signer.verify(body.token);
    assert.ok(payload, "token must verify against the signing key");
    assert.equal(payload!.platform, "upi");
    assert.equal(payload!.productId, UPI_PRODUCT_ID);
    assert.equal(payload!.status, "active");
  }
});

test("an operator can confirm using the reference shown in their UPI app", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);

  const res = await confirmOrder(app, data.reference, ADMIN_KEY);
  assert.equal(res.status, 200);

  const status = await getOrder(app, data.orderId, data.claimToken);
  const body = (await status.json()) as { unlocked: boolean };
  assert.equal(body.unlocked, true);
});

test("the pending-orders list is admin-only", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);

  const anonymous = await app.handle(new Request("http://localhost/upi/orders"));
  assert.equal(anonymous.status, 401);

  const res = await app.handle(
    new Request("http://localhost/upi/orders", {
      headers: { authorization: `Bearer ${ADMIN_KEY}` },
    })
  );
  assert.equal(res.status, 200);
  const body = (await res.json()) as { orders: { reference: string; orderId: string }[] };
  assert.equal(body.orders.length, 1);
  assert.equal(body.orders[0]!.reference, data.reference);
  // The claim secret is never exposed to the operator either.
  assert.equal((body.orders[0] as { claimToken?: string }).claimToken, undefined);
});

test("an expired order cannot be confirmed and gives no unlock", async () => {
  const app = upiApp({ orderTtlMs: -1 });
  const { data } = await createOrder(app);

  assert.equal((await confirmOrder(app, data.orderId, ADMIN_KEY)).status, 409);

  const res = await getOrder(app, data.orderId, data.claimToken);
  const body = (await res.json()) as { status: string; unlocked?: boolean; token?: string };
  assert.equal(body.status, "expired");
  assert.equal(body.unlocked, undefined);
  assert.equal(body.token, undefined);
});

test("upi checkout is off unless a payee VPA is configured", async () => {
  const app = upiApp({ payeeVpa: "", enabled: false });
  const res = await app.handle(
    new Request("http://localhost/upi/orders", { method: "POST", body: "{}" })
  );
  assert.equal(res.status, 503);
});

test("orders and their paid state survive a backend restart", async () => {
  const dir = mkdtempSync(join(tmpdir(), "focusshield-upi-"));
  try {
    const base = loadConfig();
    const config: AppConfig = {
      ...base,
      adminApiKey: ADMIN_KEY,
      storePath: join(dir, "store.json"),
      upi: { ...base.upi, payeeVpa: VPA, enabled: true, amountPaise: 19900 },
    };
    const ordersPath = join(dir, "upi-orders.json");

    const before = createApp({ config, upiOrders: new UpiOrders(ordersPath) });
    const { data } = await createOrder(before);
    assert.equal((await confirmOrder(before, data.reference, ADMIN_KEY)).status, 200);

    // Fresh instances, same files: this is a restart, not the same process.
    const after = createApp({ config, upiOrders: new UpiOrders(ordersPath) });
    const res = await after.handle(
      new Request(
        `http://localhost/upi/orders/${data.orderId}?claim=${encodeURIComponent(data.claimToken)}`
      )
    );
    assert.equal(res.status, 200);
    const body = (await res.json()) as { unlocked: boolean; token: string; status: string };
    assert.equal(body.status, "paid");
    assert.equal(body.unlocked, true);
    assert.ok(after.signer.verify(body.token));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("a pending order is still readable after a restart", async () => {
  const dir = mkdtempSync(join(tmpdir(), "focusshield-upi-"));
  try {
    const path = join(dir, "upi-orders.json");
    const first = new UpiOrders(path);
    const created = first.create(19900, 60_000);

    const second = new UpiOrders(path);
    const reloaded = second.get(created.order.id);
    assert.ok(reloaded, "the order must exist after reloading from disk");
    assert.equal(reloaded!.reference, created.order.reference);
    assert.equal(second.claimMatches(reloaded!, created.claimToken), true);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("a payment that lands after the TTL can be confirmed explicitly", async () => {
  const app = upiApp({ orderTtlMs: -1 });
  const { data } = await createOrder(app);

  // Default: expired orders are not confirmable.
  assert.equal((await confirmOrder(app, data.orderId, ADMIN_KEY)).status, 409);

  // The operator has seen the credit, so late confirmation is allowed.
  const late = await app.handle(
    new Request(`http://localhost/upi/orders/${data.reference}/confirm?allowExpired=1`, {
      method: "POST",
      headers: { authorization: `Bearer ${ADMIN_KEY}` },
    })
  );
  assert.equal(late.status, 200);
  const lateBody = (await late.json()) as { status: string; paidAt?: number };
  assert.equal(lateBody.status, "paid");
  assert.ok(lateBody.paidAt);

  const status = await getOrder(app, data.orderId, data.claimToken);
  const body = (await status.json()) as { unlocked: boolean };
  assert.equal(body.unlocked, true);
});

test("the status filter accepts all/pending/paid/expired", async () => {
  const app = upiApp();
  const a = await createOrder(app);
  await createOrder(app);
  await confirmOrder(app, a.data.reference, ADMIN_KEY);

  const list = async (status: string) => {
    const res = await app.handle(
      new Request(`http://localhost/upi/orders?status=${status}`, {
        headers: { authorization: `Bearer ${ADMIN_KEY}` },
      })
    );
    assert.equal(res.status, 200);
    return ((await res.json()) as { orders: unknown[] }).orders.length;
  };

  assert.equal(await list("all"), 2);
  assert.equal(await list("paid"), 1);
  assert.equal(await list("pending"), 1);
  assert.equal(await list("expired"), 0);
});

test("every order gets a recovery code, and it is never exposed in views", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);

  assert.match(data.recoveryCode, /^[A-HJ-NP-Z2-9]{4}(-[A-HJ-NP-Z2-9]{4}){3}$/);

  const res = await app.handle(
    new Request("http://localhost/upi/orders?status=all", {
      headers: { authorization: `Bearer ${ADMIN_KEY}` },
    })
  );
  const body = (await res.json()) as { orders: Record<string, unknown>[] };
  assert.equal(body.orders[0]!["recoveryCode"], undefined);
  assert.equal(body.orders[0]!["recoveryHash"], undefined);
});

test("restore gives no unlock until the payment is confirmed", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);

  const res = await restoreOrder(app, data.reference, data.recoveryCode);
  assert.equal(res.status, 200);
  const body = (await res.json()) as {
    status: string;
    unlocked: boolean;
    token?: string;
  };
  assert.equal(body.status, "pending");
  assert.equal(body.unlocked, false);
  assert.equal(body.token, undefined);
});

test("restore claims a confirmed order on a fresh install", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);
  assert.equal((await confirmOrder(app, data.reference, ADMIN_KEY)).status, 200);

  // Typed however the buyer retypes it: lower case, no dashes.
  const messy = data.recoveryCode.replace(/-/g, "").toLowerCase();
  const res = await restoreOrder(app, data.reference.toLowerCase(), messy);
  assert.equal(res.status, 200);
  const body = (await res.json()) as {
    unlocked: boolean;
    token: string;
    originalTransactionId: string;
    payload: { platform: string };
  };
  assert.equal(body.unlocked, true);
  assert.equal(body.originalTransactionId, data.reference);
  assert.equal(body.payload.platform, "upi");
  assert.ok(app.signer.verify(body.token));
});

test("restore rejects a wrong code or an unknown reference the same way", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);
  await confirmOrder(app, data.reference, ADMIN_KEY);

  assert.equal((await restoreOrder(app, data.reference, "AAAA-BBBB-CCCC-DDDD")).status, 403);
  assert.equal((await restoreOrder(app, "FS-NOPE00", data.recoveryCode)).status, 403);
  assert.equal((await restoreOrder(app, data.reference, "")).status, 400);
});

test("restore works after a backend restart", async () => {
  const dir = mkdtempSync(join(tmpdir(), "focusshield-upi-"));
  try {
    const base = loadConfig();
    const config: AppConfig = {
      ...base,
      adminApiKey: ADMIN_KEY,
      storePath: join(dir, "store.json"),
      upi: { ...base.upi, payeeVpa: VPA, enabled: true, amountPaise: 19900 },
    };
    const ordersPath = join(dir, "upi-orders.json");

    const before = createApp({ config, upiOrders: new UpiOrders(ordersPath) });
    const { data } = await createOrder(before);
    assert.equal((await confirmOrder(before, data.reference, ADMIN_KEY)).status, 200);

    const after = createApp({ config, upiOrders: new UpiOrders(ordersPath) });
    const res = await restoreOrder(after, data.reference, data.recoveryCode);
    assert.equal(res.status, 200);
    const body = (await res.json()) as { unlocked: boolean; token: string };
    assert.equal(body.unlocked, true);
    assert.ok(after.signer.verify(body.token));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("restore attempts are rate limited", async () => {
  const app = upiApp();
  const { data } = await createOrder(app);

  let last = 0;
  for (let i = 0; i < 11; i++) {
    last = (await restoreOrder(app, data.reference, "AAAA-BBBB-CCCC-DDDD")).status;
  }
  assert.equal(last, 429);
});

test("the admin page is served without leaking the admin key", async () => {
  const app = upiApp();
  const res = await app.handle(new Request("http://localhost/admin/upi"));
  assert.equal(res.status, 200);
  assert.match(res.headers.get("content-type") ?? "", /text\/html/);
  const html = await res.text();
  assert.ok(html.includes("UPI orders"));
  assert.ok(html.includes(VPA));
  assert.ok(html.includes("Confirm paid"));
  assert.equal(html.includes(ADMIN_KEY), false);
});
