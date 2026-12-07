// Apple App Store Server API verification.
// Flow:
//   1. Build an ES256 JWT signed with the .p8 private key.
//   2. GET /inApps/v1/transactions/{transactionId} (try production then sandbox).
//   3. Decode the returned signedTransactionInfo JWS payload and inspect
//      bundleId, productId, type, revocationDate, revocationReason.
// Full JWS certificate-chain validation is intentionally not reimplemented
// here; the transaction is re-fetched from Apple's API over TLS, which is the
// authoritative check for a server-side verifier.

import { createSign, createPrivateKey } from "node:crypto";

export interface AppleVerifyResult {
  ok: boolean;
  originalTransactionId?: string;
  transactionId?: string;
  productId?: string;
  bundleId?: string;
  type?: string;
  revocationDate?: number;
  revocationReason?: number;
  error?: string;
}

interface DecodedTransaction {
  transactionId?: string;
  originalTransactionId?: string;
  bundleId?: string;
  productId?: string;
  type?: string;
  purchaseDate?: number;
  revocationDate?: number;
  revocationReason?: number;
}

function b64url(buf: Buffer): string {
  return buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function buildJwt(issuerId: string, keyId: string, privateKeyPem: string, bundleId: string): string | null {
  if (!issuerId || !keyId || !privateKeyPem) return null;
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(Buffer.from(JSON.stringify({ alg: "ES256", kid: keyId, typ: "JWT" })));
  const payload = b64url(
    Buffer.from(
      JSON.stringify({
        iss: issuerId,
        iat: now,
        exp: now + 3600,
        aud: "appstoreconnect-v1",
        bid: bundleId,
      })
    )
  );
  const toSign = `${header}.${payload}`;
  let key;
  try {
    key = createPrivateKey(privateKeyPem);
  } catch {
    return null;
  }
  const signer = createSign("SHA256");
  signer.update(toSign);
  signer.end();
  const sig = signer.sign({ key, dsaEncoding: "ieee-p1363" } as never);
  return `${toSign}.${b64url(sig)}`;
}

function base64UrlDecodeJson<T>(s: string): T | null {
  try {
    const pad = s.length % 4 === 0 ? "" : "=".repeat(4 - (s.length % 4));
    const buf = Buffer.from(s.replace(/-/g, "+").replace(/_/g, "/") + pad, "base64");
    return JSON.parse(buf.toString("utf8")) as T;
  } catch {
    return null;
  }
}

function decodeJwsPayload(jws: string): DecodedTransaction | null {
  const parts = jws.split(".");
  if (parts.length !== 3) return null;
  return base64UrlDecodeJson<DecodedTransaction>(parts[1] as string);
}

export async function verifyAppleTransaction(params: {
  issuerId: string;
  keyId: string;
  privateKeyPem: string;
  bundleId: string;
  environment: "sandbox" | "production";
  transactionId: string;
}): Promise<AppleVerifyResult> {
  const jwt = buildJwt(params.issuerId, params.keyId, params.privateKeyPem, params.bundleId);
  if (!jwt) return { ok: false, error: "apple credentials not configured" };

  const envs: Array<"production" | "sandbox"> =
    params.environment === "production" ? ["production", "sandbox"] : ["sandbox", "production"];

  for (const env of envs) {
    const base =
      env === "production"
        ? "https://api.storekit.itunes.apple.com"
        : "https://api.storekit-sandbox.itunes.apple.com";
    const url = `${base}/inApps/v1/transactions/${encodeURIComponent(params.transactionId)}`;
    let res: Response;
    try {
      res = await fetch(url, { headers: { authorization: `Bearer ${jwt}` } });
    } catch {
      continue;
    }
    if (res.status === 404) continue;
    if (!res.ok) continue;
    const data = (await res.json()) as { signedTransactionInfo?: string };
    if (!data.signedTransactionInfo) return { ok: false, error: "no signedTransactionInfo" };
    const tx = decodeJwsPayload(data.signedTransactionInfo);
    if (!tx) return { ok: false, error: "decode failed" };
    if (tx.bundleId && tx.bundleId !== params.bundleId) {
      return { ok: false, error: "bundle mismatch" };
    }
    const revoked = typeof tx.revocationDate === "number" && tx.revocationDate > 0;
    return {
      ok: !revoked,
      originalTransactionId: tx.originalTransactionId,
      transactionId: tx.transactionId,
      productId: tx.productId,
      bundleId: tx.bundleId,
      type: tx.type,
      revocationDate: tx.revocationDate,
      revocationReason: tx.revocationReason,
      error: revoked ? "revoked" : undefined,
    };
  }
  return { ok: false, error: "transaction not found" };
}
