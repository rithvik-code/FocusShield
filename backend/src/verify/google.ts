// Google Play Developer API verification.
// Flow:
//   1. Build a service-account JWT (RS256) and exchange it for an access token.
//   2. GET purchases.products.get for the (productId, purchaseToken).
//   3. Map purchaseState: 0 = purchased, 1 = canceled, 2 = pending.
//   4. Optionally acknowledge the purchase server-side.

import { createSign } from "node:crypto";

export interface GoogleVerifyResult {
  ok: boolean;
  purchaseState: 0 | 1 | 2;
  orderId?: string;
  acknowledgementState?: number;
  consumed?: boolean;
  error?: string;
  /// True when we could not reach a verdict (missing credentials, OAuth or
  /// Google outage). Callers must not report this as "not purchased": the
  /// customer may well have paid, so the client should retry later.
  transient?: boolean;
}

interface ServiceAccount {
  client_email: string;
  private_key: string;
  token_uri?: string;
}

function parseServiceAccount(json: string): ServiceAccount | null {
  if (!json) return null;
  try {
    const o = JSON.parse(json) as ServiceAccount;
    if (!o.client_email || !o.private_key) return null;
    return o;
  } catch {
    return null;
  }
}

function b64url(buf: Buffer): string {
  return buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function getAccessToken(sa: ServiceAccount): Promise<string | null> {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(Buffer.from(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const claim = b64url(
    Buffer.from(
      JSON.stringify({
        iss: sa.client_email,
        scope: "https://www.googleapis.com/auth/androidpublisher",
        aud: sa.token_uri ?? "https://oauth2.googleapis.com/token",
        iat: now,
        exp: now + 3600,
      })
    )
  );
  const toSign = `${header}.${claim}`;
  const signer = createSign("RSA-SHA256");
  signer.update(toSign);
  signer.end();
  const sig = signer.sign(sa.private_key);
  const jwt = `${toSign}.${b64url(sig)}`;

  const res = await fetch(sa.token_uri ?? "https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }).toString(),
  });
  if (!res.ok) return null;
  const data = (await res.json()) as { access_token?: string };
  return data.access_token ?? null;
}

export async function verifyGooglePurchase(params: {
  serviceAccountJson: string;
  packageName: string;
  productId: string;
  purchaseToken: string;
}): Promise<GoogleVerifyResult> {
  const sa = parseServiceAccount(params.serviceAccountJson);
  if (!sa) {
    return { ok: false, purchaseState: 2, error: "service account not configured", transient: true };
  }

  let token: string | null;
  try {
    token = await getAccessToken(sa);
  } catch {
    token = null;
  }
  if (!token) return { ok: false, purchaseState: 2, error: "oauth token fetch failed", transient: true };

  const url = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(
    params.packageName
  )}/purchases/products/${encodeURIComponent(params.productId)}/tokens/${encodeURIComponent(params.purchaseToken)}`;

  let res: Response;
  try {
    res = await fetch(url, { headers: { authorization: `Bearer ${token}` } });
  } catch {
    return { ok: false, purchaseState: 2, error: "google api unreachable", transient: true };
  }
  if (!res.ok) {
    // 400/404 mean the token itself is invalid; everything else (auth
    // problems, throttling, 5xx) is our side of the fence.
    const transient = res.status !== 400 && res.status !== 404;
    return { ok: false, purchaseState: 2, error: `google api ${res.status}`, transient };
  }
  let data: {
    purchaseState?: number;
    orderId?: string;
    acknowledgementState?: number;
    consumed?: boolean;
  };
  try {
    data = (await res.json()) as typeof data;
  } catch {
    return { ok: false, purchaseState: 2, error: "google api invalid response", transient: true };
  }
  const ps = (data.purchaseState === 0 || data.purchaseState === 1 || data.purchaseState === 2
    ? data.purchaseState
    : 2) as 0 | 1 | 2;
  return {
    ok: ps === 0,
    purchaseState: ps,
    orderId: data.orderId,
    acknowledgementState: data.acknowledgementState,
    consumed: data.consumed,
  };
}

export async function acknowledgeGooglePurchase(params: {
  serviceAccountJson: string;
  packageName: string;
  productId: string;
  purchaseToken: string;
}): Promise<boolean> {
  const sa = parseServiceAccount(params.serviceAccountJson);
  if (!sa) return false;
  const token = await getAccessToken(sa);
  if (!token) return false;
  const url = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(
    params.packageName
  )}/purchases/products/${encodeURIComponent(params.productId)}/tokens/${encodeURIComponent(params.purchaseToken)}:acknowledge`;
  const res = await fetch(url, {
    method: "POST",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({}),
  });
  return res.ok || res.status === 204;
}
