// Razorpay integration for automatic UPI confirmation.
//
// Two halves:
//  1. createPaymentLink() opens a hosted checkout (UPI/cards) for one order.
//  2. verifyWebhookSignature() authenticates Razorpay's callback. Only after
//     that does the app mark the order paid — exactly the same confirm path an
//     operator uses, so a paid order always yields the same signed entitlement.
//
// Nothing here trusts a client: the amount comes from the stored order, and the
// webhook body is only accepted with a valid HMAC over the raw bytes.

import { createHmac, timingSafeEqual } from "node:crypto";

export interface RazorpayLink {
  id: string;
  shortUrl: string;
}

export function verifyWebhookSignature(
  rawBody: string,
  signature: string,
  secret: string
): boolean {
  if (!rawBody || !signature || !secret) return false;
  const expected = createHmac("sha256", secret).update(rawBody, "utf8").digest("hex");
  const a = Buffer.from(expected, "utf8");
  const b = Buffer.from(signature.trim().toLowerCase(), "utf8");
  return a.length === b.length && timingSafeEqual(a, b);
}

interface RazorpayClientOptions {
  keyId: string;
  keySecret: string;
  apiBase?: string;
  /** Injectable for tests; defaults to global fetch. */
  fetchImpl?: typeof fetch;
}

export class RazorpayClient {
  private readonly opts: RazorpayClientOptions;

  constructor(opts: RazorpayClientOptions) {
    this.opts = opts;
  }

  private get apiBase(): string {
    return this.opts.apiBase ?? "https://api.razorpay.com";
  }

  async createPaymentLink(input: {
    orderId: string;
    reference: string;
    amountPaise: number;
    description: string;
  }): Promise<RazorpayLink> {
    const auth = Buffer.from(
      `${this.opts.keyId}:${this.opts.keySecret}`,
      "utf8"
    ).toString("base64");
    const doFetch = this.opts.fetchImpl ?? fetch;

    const res = await doFetch(`${this.apiBase}/v1/payment_links`, {
      method: "POST",
      headers: {
        authorization: `Basic ${auth}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({
        amount: input.amountPaise,
        currency: "INR",
        accept_partial: false,
        reference_id: input.reference,
        description: input.description,
        // Notes are what the webhook echoes back, so the order can be matched
        // even if the reference is edited in the dashboard.
        notes: { orderId: input.orderId, reference: input.reference },
      }),
    });

    if (!res.ok) {
      throw new Error(`razorpay payment link failed (${res.status})`);
    }
    const data = (await res.json()) as { id?: unknown; short_url?: unknown };
    if (typeof data.id !== "string" || typeof data.short_url !== "string") {
      throw new Error("razorpay returned an unexpected payment link payload");
    }
    return { id: data.id, shortUrl: data.short_url };
  }
}
