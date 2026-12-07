import test from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { createApp } from "../src/app.ts";
import { loadConfig, type AppConfig } from "../src/config.ts";
import { MemoryStore } from "../src/store.ts";
import { UpiOrders } from "../src/upi.ts";
import { RazorpayClient, verifyWebhookSignature } from "../src/razorpay.ts";

const ADMIN_KEY = "admin-test-key";
const VPA = "itzrithvik769@okaxis";
const WEBHOOK_SECRET = "whsec_test_123";

function rzpApp(opts: {
  webhookSecret?: string;
  client?: RazorpayClient;
} = {}) {
  const base = loadConfig();
  const config: AppConfig = {
    ...base,
    adminApiKey: ADMIN_KEY,
    upi: {
      ...base.upi,
      payeeVpa: VPA,
      payeeName: "FocusShield",
      amountPaise: 19900,
      orderTtlMs: 60_000,
      enabled: true,
    },
    razorpay: {
      keyId: "rzp_test_key",
      keySecret: "key_secret",
      webhookSecret: opts.webhookSecret ?? WEBHOOK_SECRET,
      enabled: true,
    },
  };
  return createApp({
    config,
    store: new MemoryStore(),
    upiOrders: new UpiOrders(),
    razorpay: opts.client,
  });
}

async function createOrder(app: ReturnType<typeof rzpApp>) {
  const res = await app.handle(
    new Request("http://localhost/upi/orders", { method: "POST", body: "{}" })
  );
  return {
    res,
    data: (await res.json()) as {
      orderId: string;
      reference: string;
      claimToken: string;
      paymentLink?: string | null;
    },
  };
}

function webhookPayload(orderId: string, reference: string, amount = 19900) {
  return JSON.stringify({
    event: "payment_link.paid",
    payload: {
      payment_link: {
        entity: {
          id: "plink_test_1",
          reference_id: reference,
          amount,
          notes: { orderId, reference },
        },
      },
      payment: {
        entity: {
          id: "pay_test_1",
          amount,
          currency: "INR",
          notes: { orderId, reference },
        },
      },
    },
  });
}

function sign(raw: string, secret = WEBHOOK_SECRET) {
  return createHmac("sha256", secret).update(raw).digest("hex");
}

async function postWebhook(
  app: ReturnType<typeof rzpApp>,
  raw: string,
  signature?: string
) {
  return app.handle(
    new Request("http://localhost/webhooks/razorpay", {
      method: "POST",
      headers: { "x-razorpay-signature": signature ?? sign(raw) },
      body: raw,
    })
  );
}

test("signature verification accepts only the exact body", () => {
  const body = '{"event":"payment_link.paid"}';
  assert.equal(verifyWebhookSignature(body, sign(body), WEBHOOK_SECRET), true);
  assert.equal(verifyWebhookSignature(body, sign(body, "wrong"), WEBHOOK_SECRET), false);
  assert.equal(verifyWebhookSignature(body + " ", sign(body), WEBHOOK_SECRET), false);
});

test("a signed webhook marks the order paid and the buyer can claim it", async () => {
  const app = rzpApp();
  const { data } = await createOrder(app);

  const res = await postWebhook(app, webhookPayload(data.orderId, data.reference));
  assert.equal(res.status, 200);

  const claim = await app.handle(
    new Request(
      `http://localhost/upi/orders/${data.orderId}?claim=${encodeURIComponent(data.claimToken)}`
    )
  );
  assert.equal(claim.status, 200);
  const body = (await claim.json()) as {
    unlocked: boolean;
    token: string;
    payload: { platform: string };
  };
  assert.equal(body.unlocked, true);
  assert.equal(body.payload.platform, "upi");
  assert.ok(app.signer.verify(body.token));
});

test("a forged signature is refused and changes nothing", async () => {
  const app = rzpApp();
  const { data } = await createOrder(app);
  const raw = webhookPayload(data.orderId, data.reference);

  const res = await postWebhook(app, raw, sign(raw, "attacker-secret"));
  assert.equal(res.status, 401);

  const claim = await app.handle(
    new Request(
      `http://localhost/upi/orders/${data.orderId}?claim=${encodeURIComponent(data.claimToken)}`
    )
  );
  const body = (await claim.json()) as { status: string; token?: string };
  assert.equal(body.status, "pending");
  assert.equal(body.token, undefined);
});

test("a webhook for an unknown order is ignored safely", async () => {
  const app = rzpApp();
  const res = await postWebhook(
    app,
    webhookPayload("00000000-0000-0000-0000-000000000000", "FS-NOPE01")
  );
  assert.equal(res.status, 200);
  const body = (await res.json()) as { ignored: string };
  assert.equal(body.ignored, "unknown order");
});

test("a mismatched amount never unlocks", async () => {
  const app = rzpApp();
  const { data } = await createOrder(app);

  const res = await postWebhook(
    app,
    webhookPayload(data.orderId, data.reference, 100)
  );
  assert.equal(res.status, 200);
  const body = (await res.json()) as { ignored: string };
  assert.equal(body.ignored, "amount mismatch");

  const claim = await app.handle(
    new Request(
      `http://localhost/upi/orders/${data.orderId}?claim=${encodeURIComponent(data.claimToken)}`
    )
  );
  assert.equal(((await claim.json()) as { status: string }).status, "pending");
});

test("duplicate webhooks are idempotent", async () => {
  const app = rzpApp();
  const { data } = await createOrder(app);
  const raw = webhookPayload(data.orderId, data.reference);

  assert.equal((await postWebhook(app, raw)).status, 200);
  assert.equal((await postWebhook(app, raw)).status, 200);

  const entitlements = await app.store.listEntitlements();
  assert.equal(entitlements.length, 1);
});

test("the webhook is disabled without a secret", async () => {
  const app = rzpApp({ webhookSecret: "" });
  const res = await postWebhook(app, webhookPayload("x", "FS-AAAAAA"));
  assert.equal(res.status, 503);
});

test("a configured client adds a payment link to the order", async () => {
  let seenBody: Record<string, unknown> = {};
  const client = new RazorpayClient({
    keyId: "rzp_test_key",
    keySecret: "key_secret",
    fetchImpl: (async (_url: unknown, init: RequestInit | undefined) => {
      seenBody = JSON.parse(String(init?.body ?? "{}")) as Record<string, unknown>;
      return new Response(
        JSON.stringify({ id: "plink_1", short_url: "https://rzp.io/i/abc123" }),
        { status: 200, headers: { "content-type": "application/json" } }
      );
    }) as typeof fetch,
  });
  const app = rzpApp({ client });
  const { data } = await createOrder(app);

  assert.equal(data.paymentLink, "https://rzp.io/i/abc123");
  assert.equal(seenBody["amount"], 19900);
  assert.equal(seenBody["currency"], "INR");
  assert.ok((seenBody["notes"] as Record<string, unknown>)["orderId"]);
});

test("a Razorpay outage does not block the direct-UPI order", async () => {
  const client = new RazorpayClient({
    keyId: "rzp_test_key",
    keySecret: "key_secret",
    fetchImpl: (async () => new Response("nope", { status: 502 })) as typeof fetch,
  });
  const app = rzpApp({ client });
  const { res, data } = await createOrder(app);

  assert.equal(res.status, 201);
  assert.equal(data.paymentLink, null);
  assert.ok(data.reference.startsWith("FS-"));
});
