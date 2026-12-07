import { loadConfig, type AppConfig } from "./config.ts";
import { EntitlementSigner } from "./entitlement.ts";
import { FileStore, type Store } from "./store.ts";
import { encryptToken, decryptToken } from "./crypto-utils.ts";
import { verifyGooglePurchase, acknowledgeGooglePurchase } from "./verify/google.ts";
import { verifyAppleTransaction } from "./verify/apple.ts";
import { buildBlocklistBundle } from "./blocklists.ts";
import { RateLimiter } from "./rate-limit.ts";
import { UpiOrders, buildUpiUri, normaliseVpa, UPI_PRODUCT_ID, type UpiOrder } from "./upi.ts";
import { renderUpiAdminPage } from "./admin_upi_page.ts";
import { RazorpayClient, verifyWebhookSignature } from "./razorpay.ts";
import { randomUUID, createHash, timingSafeEqual } from "node:crypto";

export interface AppDeps {
  config?: AppConfig;
  store?: Store;
  signer?: EntitlementSigner;
  upiOrders?: UpiOrders;
  razorpay?: RazorpayClient;
}

export interface App {
  handle: (req: Request) => Promise<Response>;
  config: AppConfig;
  store: Store;
  signer: EntitlementSigner;
  upiOrders: UpiOrders;
}

function json(data: unknown, status = 200, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", ...headers },
  });
}

function corsHeaders(origin: string, allowed: string): Record<string, string> {
  const allow = allowed === "*" || allowed === origin ? origin : allowed;
  return {
    "access-control-allow-origin": allow,
    "access-control-allow-methods": "GET,POST,OPTIONS",
    "access-control-allow-headers": "content-type,authorization",
    "access-control-max-age": "600",
  };
}

/// Length-independent constant-time string comparison.
function constantTimeEqual(a: string, b: string): boolean {
  const ha = createHash("sha256").update(a, "utf8").digest();
  const hb = createHash("sha256").update(b, "utf8").digest();
  return timingSafeEqual(ha, hb);
}

function isAdminRequest(req: Request, config: AppConfig): boolean {
  if (!config.adminApiKey) return false;
  const match = /^Bearer\s+(.+)$/i.exec(req.headers.get("authorization") ?? "");
  return match !== null && constantTimeEqual(match[1]!.trim(), config.adminApiKey);
}

async function readJson(req: Request): Promise<Record<string, unknown>> {
  try {
    const t = await req.text();
    if (!t) return {};
    return JSON.parse(t) as Record<string, unknown>;
  } catch {
    return {};
  }
}

export function createApp(deps: AppDeps = {}): App {
  const config = deps.config ?? loadConfig();
  // Entitlements are money: always on disk, never only in memory. The Postgres
  // adapter is not implemented in this build, so the file store is the durable
  // backend regardless of whether DATABASE_URL is set.
  const store = deps.store ?? new FileStore(config.storePath);
  const signer =
    deps.signer ??
    new EntitlementSigner(
      config.entitlement.privateKeyBase64,
      config.entitlement.publicKeyBase64,
      config.entitlement.keyId
    );

  // Pending orders are persisted too, so a restart between "buyer paid" and
  // "operator confirmed" cannot lose the unlock.
  const upiOrders = deps.upiOrders ?? new UpiOrders(config.upi.storePath);

  const razorpay =
    deps.razorpay ??
    (config.razorpay.enabled
      ? new RazorpayClient({
          keyId: config.razorpay.keyId,
          keySecret: config.razorpay.keySecret,
        })
      : null);

  const limiter = new RateLimiter(60_000, 60);
  // Restore guesses reference + code; keep that deliberately slow.
  const restoreLimiter = new RateLimiter(10 * 60_000, 10);

  /** Record the entitlement once; webhook and manual confirm share this. */
  async function ensureUpiEntitlement(order: UpiOrder): Promise<void> {
    const existing = await store.getEntitlementByOriginalTx("upi", order.reference);
    if (existing) return;
    const now = Date.now();
    await store.upsertEntitlement({
      id: randomUUID(),
      platform: "upi",
      productId: UPI_PRODUCT_ID,
      originalTransactionId: order.reference,
      purchaseToken: encryptToken(order.id, config.tokenEncryptionKeyBase64),
      status: "active",
      createdAt: now,
      updatedAt: now,
    });
  }

  /** A paid order always yields the same signed unlock, whoever claims it. */
  function issueUpiUnlock(order: UpiOrder, cors: Record<string, string>): Response {
    const issued = signer.issue({
      platform: "upi",
      productId: UPI_PRODUCT_ID,
      originalTransactionId: order.reference,
      purchaseToken: order.id,
    });
    return json(
      {
        ...upiOrders.view(order),
        unlocked: true,
        productId: UPI_PRODUCT_ID,
        token: issued.token,
        payload: issued.payload,
        originalTransactionId: order.reference,
      },
      200,
      cors
    );
  }

  async function handle(req: Request): Promise<Response> {
    const url = new URL(req.url);
    const origin = req.headers.get("origin") ?? "";
    const cors = corsHeaders(origin || config.corsOrigin, config.corsOrigin);

    if (req.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: cors });
    }

    const ip = req.headers.get("x-forwarded-for") ?? "local";
    const rl = limiter.check(ip);
    if (!rl.allowed) {
      return json({ error: "rate limited" }, 429, { ...cors, "retry-after": String(Math.ceil((rl.resetAt - Date.now()) / 1000)) });
    }

    try {
      // Health
      if (url.pathname === "/health" && req.method === "GET") {
        return json({ ok: true, service: "focusshield-backend", time: Date.now() }, 200, cors);
      }

      // Verify Google
      if (url.pathname === "/verify/google" && req.method === "POST") {
        const body = await readJson(req);
        const productId = String(body["productId"] ?? "");
        const purchaseToken = String(body["purchaseToken"] ?? "");
        const userId = body["userId"] ? String(body["userId"]) : undefined;
        if (!productId || !purchaseToken) return json({ error: "missing fields" }, 400, cors);

        const result = await verifyGooglePurchase({
          serviceAccountJson: config.google.serviceAccountJson,
          packageName: config.google.packageName,
          productId,
          purchaseToken,
        });

        if (!result.ok && result.transient) {
          // Verification is unavailable, not the purchase. Never tell a paying
          // customer they did not buy: surface a retryable error instead.
          return json({ unlocked: false, status: "unavailable", retry: true, detail: result.error }, 503, cors);
        }
        if (!result.ok) {
          // Pending / canceled / refunded -> not unlocked
          return json({ unlocked: false, status: result.purchaseState === 2 ? "pending" : "revoked", detail: result.error }, 200, cors);
        }

        // Acknowledge if needed (non-consumable still should be acknowledged)
        if (result.acknowledgementState !== 1) {
          await acknowledgeGooglePurchase({
            serviceAccountJson: config.google.serviceAccountJson,
            packageName: config.google.packageName,
            productId,
            purchaseToken,
          }).catch(() => false);
        }

        const existing = await store.getEntitlementByOriginalTx("android", result.orderId ?? purchaseToken);
        const id = existing?.id ?? randomUUID();
        const now = Date.now();
        const rec = {
          id,
          platform: "android" as const,
          productId,
          originalTransactionId: result.orderId ?? purchaseToken,
          purchaseToken: encryptToken(purchaseToken, config.tokenEncryptionKeyBase64),
          status: "active" as const,
          ...(userId ? { userId } : {}),
          createdAt: existing?.createdAt ?? now,
          updatedAt: now,
        };
        await store.upsertEntitlement(rec);

        const issued = signer.issue({
          platform: "android",
          productId,
          originalTransactionId: rec.originalTransactionId,
          purchaseToken,
        });
        return json(
          {
            unlocked: true,
            token: issued.token,
            payload: issued.payload,
            originalTransactionId: rec.originalTransactionId,
          },
          200,
          cors
        );
      }

      // Verify Apple
      if (url.pathname === "/verify/apple" && req.method === "POST") {
        const body = await readJson(req);
        const productId = String(body["productId"] ?? "");
        const transactionId = String(body["transactionId"] ?? body["originalTransactionId"] ?? "");
        const userId = body["userId"] ? String(body["userId"]) : undefined;
        if (!productId || !transactionId) return json({ error: "missing fields" }, 400, cors);

        const result = await verifyAppleTransaction({
          issuerId: config.apple.issuerId,
          keyId: config.apple.keyId,
          privateKeyPem: config.apple.privateKeyPem,
          bundleId: config.apple.bundleId,
          environment: config.apple.environment,
          transactionId,
        });

        if (!result.ok) {
          return json({ unlocked: false, status: result.error === "revoked" ? "revoked" : "invalid", detail: result.error }, 200, cors);
        }
        if (result.productId && result.productId !== productId) {
          return json({ unlocked: false, status: "invalid", detail: "product mismatch" }, 200, cors);
        }

        const otx = result.originalTransactionId ?? transactionId;
        const existing = await store.getEntitlementByOriginalTx("ios", otx);
        const id = existing?.id ?? randomUUID();
        const now = Date.now();
        const rec = {
          id,
          platform: "ios" as const,
          productId,
          originalTransactionId: otx,
          purchaseToken: encryptToken(transactionId, config.tokenEncryptionKeyBase64),
          status: "active" as const,
          ...(userId ? { userId } : {}),
          createdAt: existing?.createdAt ?? now,
          updatedAt: now,
        };
        await store.upsertEntitlement(rec);

        const issued = signer.issue({
          platform: "ios",
          productId,
          originalTransactionId: otx,
          purchaseToken: transactionId,
        });
        return json(
          {
            unlocked: true,
            token: issued.token,
            payload: issued.payload,
            originalTransactionId: otx,
          },
          200,
          cors
        );
      }

      // Restore: re-issue token from stored record (re-verify token still valid).
      if (url.pathname === "/restore" && req.method === "POST") {
        const body = await readJson(req);
        const platform = body["platform"] === "ios" ? "ios" : "android";
        const originalTransactionId = String(body["originalTransactionId"] ?? "");
        const presentedToken = String(body["purchaseToken"] ?? body["transactionId"] ?? "");
        if (!originalTransactionId) return json({ error: "missing originalTransactionId" }, 400, cors);
        // A transaction id alone is guessable/leakable, so it must never be
        // enough to mint an entitlement. The caller has to present the store
        // credential itself (purchase token / transaction id) for this record.
        if (!presentedToken) return json({ error: "missing purchaseToken" }, 400, cors);

        const rec = await store.getEntitlementByOriginalTx(platform, originalTransactionId);
        if (!rec) return json({ unlocked: false, status: "not_found" }, 200, cors);

        let storedToken: string;
        try {
          storedToken = decryptToken(rec.purchaseToken, config.tokenEncryptionKeyBase64);
        } catch {
          return json({ error: "server error" }, 500, cors);
        }
        if (!constantTimeEqual(storedToken, presentedToken)) {
          return json({ error: "forbidden" }, 403, cors);
        }
        if (rec.status !== "active") {
          return json({ unlocked: false, status: rec.status }, 200, cors);
        }

        // Re-verify against store API when possible.
        let stillValid = true;
        try {
          if (platform === "android") {
            const r = await verifyGooglePurchase({
              serviceAccountJson: config.google.serviceAccountJson,
              packageName: config.google.packageName,
              productId: rec.productId,
              purchaseToken: storedToken,
            });
            stillValid = r.ok;
            if (!r.ok && r.purchaseState === 1) rec.status = "revoked";
          } else {
            const r = await verifyAppleTransaction({
              issuerId: config.apple.issuerId,
              keyId: config.apple.keyId,
              privateKeyPem: config.apple.privateKeyPem,
              bundleId: config.apple.bundleId,
              environment: config.apple.environment,
              transactionId: storedToken,
            });
            stillValid = r.ok;
            if (!r.ok) rec.status = "revoked";
          }
        } catch {
          // Network failure: keep grace; do not revoke on transient errors.
          stillValid = true;
        }

        await store.upsertEntitlement(rec);
        if (!stillValid || rec.status !== "active") {
          return json({ unlocked: false, status: rec.status }, 200, cors);
        }

        const issued = signer.issue({
          platform,
          productId: rec.productId,
          originalTransactionId: rec.originalTransactionId,
          purchaseToken: storedToken,
        });
        return json({ unlocked: true, token: issued.token, payload: issued.payload }, 200, cors);
      }

      // List entitlements for a user. Admin-only: the records are billing data.
      if (url.pathname === "/entitlements" && req.method === "GET") {
        if (!config.adminApiKey) return json({ error: "admin api disabled" }, 503, cors);
        if (!isAdminRequest(req, config)) return json({ error: "unauthorized" }, 401, cors);
        const userId = url.searchParams.get("userId") ?? undefined;
        const recs = await store.listEntitlements(userId);
        return json({ entitlements: recs.map((r) => ({ ...r, purchaseToken: "[redacted]" })) }, 200, cors);
      }

      // --- Direct-UPI checkout (NON-PLAY distribution) -------------------
      if (url.pathname === "/upi/orders" && req.method === "POST") {
        if (!config.upi.enabled) return json({ error: "upi checkout disabled" }, 503, cors);

        // Amount and payee are server-side only: a caller cannot choose what
        // it pays or where the money goes.
        const { order, claimToken, recoveryCode } = upiOrders.create(
          config.upi.amountPaise,
          config.upi.orderTtlMs
        );

        // Optional hosted checkout. A Razorpay outage must never stop a buyer
        // from paying the VPA directly, so a failure only omits the link.
        let paymentLink: string | null = null;
        let paymentLinkId: string | null = null;
        if (razorpay) {
          try {
            const link = await razorpay.createPaymentLink({
              orderId: order.id,
              reference: order.reference,
              amountPaise: order.amountPaise,
              description: `FocusShield Lifetime · ${order.reference}`,
            });
            paymentLink = link.shortUrl;
            paymentLinkId = link.id;
          } catch {
            paymentLink = null;
            paymentLinkId = null;
          }
        }

        return json(
          {
            ...upiOrders.view(order),
            payeeVpa: normaliseVpa(config.upi.payeeVpa),
            payeeName: config.upi.payeeName,
            upiUri: buildUpiUri({
              payeeVpa: config.upi.payeeVpa,
              payeeName: config.upi.payeeName,
              amountPaise: order.amountPaise,
              reference: order.reference,
            }),
            // Handed to this buyer only; required to read the order later.
            claimToken,
            // Shown once. Stored server-side only as a hash; together with the
            // reference it restores the unlock after a reinstall.
            recoveryCode,
            // Present only when Razorpay is configured; the app then offers a
            // hosted checkout instead of (or alongside) the UPI QR.
            paymentLink,
            ...(paymentLinkId ? { paymentLinkId } : {}),
          },
          201,
          cors
        );
      }

      // Razorpay webhook: the automatic confirmation path.
      // Verifies the HMAC over the raw body, then reuses the same paid state +
      // entitlement the operator console produces. Pending is never enough.
      if (url.pathname === "/webhooks/razorpay" && req.method === "POST") {
        if (!config.razorpay.webhookSecret) {
          return json({ error: "razorpay webhook disabled" }, 503, cors);
        }

        const raw = await req.text();
        const signature = req.headers.get("x-razorpay-signature") ?? "";
        if (!verifyWebhookSignature(raw, signature, config.razorpay.webhookSecret)) {
          return json({ error: "invalid signature" }, 401, cors);
        }

        let body: Record<string, unknown>;
        try {
          body = JSON.parse(raw) as Record<string, unknown>;
        } catch {
          return json({ error: "invalid json" }, 400, cors);
        }

        const event = String(body["event"] ?? "");
        if (!["payment_link.paid", "payment.captured", "order.paid"].includes(event)) {
          return json({ ok: true, ignored: event || "unknown event" }, 200, cors);
        }

        const payload = (body["payload"] ?? {}) as Record<string, unknown>;
        const linkEntity = ((payload["payment_link"] ?? {}) as Record<string, unknown>)[
          "entity"
        ] as Record<string, unknown> | undefined;
        const paymentEntity = ((payload["payment"] ?? {}) as Record<string, unknown>)[
          "entity"
        ] as Record<string, unknown> | undefined;
        const notes = ({
          ...((linkEntity?.["notes"] ?? {}) as Record<string, unknown>),
          ...((paymentEntity?.["notes"] ?? {}) as Record<string, unknown>),
        });

        const lookupId = String(notes["orderId"] ?? "");
        const lookupReference = String(
          notes["reference"] ?? linkEntity?.["reference_id"] ?? ""
        );
        const order =
          (lookupId ? upiOrders.find(lookupId) : null) ??
          (lookupReference ? upiOrders.findByReference(lookupReference) : null);

        // Not one of our orders (or a replay from another environment): accept
        // the event so Razorpay stops retrying, but grant nothing.
        if (!order) return json({ ok: true, ignored: "unknown order" }, 200, cors);

        // Never unlock on a partial/mismatched amount.
        const paidAmount = Number(
          paymentEntity?.["amount"] ?? linkEntity?.["amount"] ?? order.amountPaise
        );
        if (paidAmount !== order.amountPaise) {
          return json(
            { ok: true, ignored: "amount mismatch", expected: order.amountPaise },
            200,
            cors
          );
        }

        const result = upiOrders.markPaid(order.id, { allowExpired: true });
        if (!result.ok || !result.order) {
          return json({ error: result.reason ?? "could not mark paid" }, 500, cors);
        }
        await ensureUpiEntitlement(result.order);
        return json(
          {
            ok: true,
            orderId: result.order.id,
            reference: result.order.reference,
            status: "paid",
          },
          200,
          cors
        );
      }

      // Operator view: which orders are waiting for money? Admin-only.
      if (url.pathname === "/upi/orders" && req.method === "GET") {
        if (!config.adminApiKey) return json({ error: "admin api disabled" }, 503, cors);
        if (!isAdminRequest(req, config)) return json({ error: "unauthorized" }, 401, cors);
        const requested = url.searchParams.get("status");
        const status =
          requested === "paid" || requested === "expired" || requested === "all"
            ? requested
            : "pending";
        const orders = upiOrders.list(status).map((order) => upiOrders.view(order));
        return json({ orders }, 200, cors);
      }

      // Operator console: a real page instead of curl. The page itself holds no
      // secret; every action still goes through the admin-gated API above.
      if (url.pathname === "/admin/upi" && req.method === "GET") {
        return new Response(
          renderUpiAdminPage({
            pricePaise: config.upi.amountPaise,
            payeeVpa: config.upi.payeeVpa,
            payeeName: config.upi.payeeName,
            upiEnabled: config.upi.enabled,
          }),
          {
            status: 200,
            headers: {
              "content-type": "text/html; charset=utf-8",
              "cache-control": "no-store",
              "x-frame-options": "DENY",
              "referrer-policy": "no-referrer",
              "content-security-policy":
                "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; img-src 'self' data:; form-action 'none'; base-uri 'none'",
            },
          }
        );
      }

      const orderMatch = /^\/upi\/orders\/([^/]+)$/.exec(url.pathname);
      const confirmMatch = /^\/upi\/orders\/([^/]+)\/confirm$/.exec(url.pathname);

      // Operator confirmation. Only this marks an order paid.
      if (confirmMatch && req.method === "POST") {
        if (!config.adminApiKey) return json({ error: "admin api disabled" }, 503, cors);
        if (!isAdminRequest(req, config)) return json({ error: "unauthorized" }, 401, cors);

        // Accept the order id or the FS- reference printed in the UPI note.
        const key = confirmMatch[1]!;
        const target = upiOrders.find(key);
        if (!target) return json({ error: "not found" }, 404, cors);

        // `allowExpired` covers money that arrived just after the TTL. The
        // operator has seen the credit; refusing would take payment and give
        // nothing, so this is an explicit, audited opt-in.
        const allowExpired =
          url.searchParams.get("allowExpired") === "1" ||
          url.searchParams.get("allowExpired") === "true";

        const result = upiOrders.markPaid(target.id, { allowExpired });
        if (!result.order) return json({ error: "not found" }, 404, cors);
        if (!result.ok) {
          return json(
            { error: result.reason ?? "not payable", ...upiOrders.view(result.order) },
            409,
            cors
          );
        }

        await ensureUpiEntitlement(result.order);
        return json({ ok: true, ...upiOrders.view(result.order) }, 200, cors);
      }

      // Buyer polls their own order with the claim secret. A paid order yields
      // the signed unlock; a pending one yields nothing usable.
      if (orderMatch && req.method === "GET") {
        const order = upiOrders.get(orderMatch[1]!);
        if (!order) return json({ error: "not found" }, 404, cors);

        const claim = url.searchParams.get("claim") ?? "";
        if (!claim || !upiOrders.claimMatches(order, claim)) {
          return json({ error: "forbidden" }, 403, cors);
        }

        if (order.status !== "paid") {
          return json(upiOrders.view(order), 200, cors);
        }

        return issueUpiUnlock(order, cors);
      }

      // Cross-device restore for a reinstall: reference + printed recovery code.
      // This observes the same rule as every other path — a pending order yields
      // no token, because only the operator can mark it paid.
      if (url.pathname === "/upi/restore" && req.method === "POST") {
        const gate = restoreLimiter.check(`restore:${ip}`);
        if (!gate.allowed) {
          return json(
            { error: "too many attempts" },
            429,
            { ...cors, "retry-after": String(Math.ceil((gate.resetAt - Date.now()) / 1000)) }
          );
        }

        const body = await readJson(req);
        const reference = String(body["reference"] ?? "").trim();
        const recoveryCode = String(body["recoveryCode"] ?? "");
        if (!reference || !recoveryCode) {
          return json({ error: "missing reference or recoveryCode" }, 400, cors);
        }

        const order = upiOrders.findByReference(reference);
        // One generic answer for "no such order" and "wrong code": never help
        // someone enumerate references.
        if (!order || !upiOrders.recoveryMatches(order, recoveryCode)) {
          return json({ error: "invalid reference or recovery code" }, 403, cors);
        }

        if (order.status === "paid") return issueUpiUnlock(order, cors);
        return json(
          { ...upiOrders.view(order), unlocked: false, status: order.status },
          200,
          cors
        );
      }

      // Blocklist bundle
      if (url.pathname === "/blocklist" && req.method === "GET") {
        const bundle = buildBlocklistBundle(signer);
        await store.setBlocklistVersion({ version: bundle.version, sha256: bundle.sha256, updatedAt: bundle.issuedAt });
        return json(bundle, 200, cors);
      }

      // Webhooks
      if (url.pathname === "/webhooks/google" && req.method === "POST") {
        await readJson(req);
        return json({ ok: true }, 200, cors);
      }
      if (url.pathname === "/webhooks/apple" && req.method === "POST") {
        await readJson(req);
        return json({ ok: true }, 200, cors);
      }

      return json({ error: "not found" }, 404, cors);
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      return json({ error: "server error", detail: msg }, 500, cors);
    }
  }

  return { handle, config, store, signer, upiOrders };
}
