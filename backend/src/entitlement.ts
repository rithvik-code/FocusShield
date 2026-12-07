import { createPrivateKey, createPublicKey, sign, verify, createHash, generateKeyPairSync } from "node:crypto";

export type Platform = "android" | "ios" | "upi";
export type EntitlementStatus = "active" | "revoked" | "refunded" | "pending";

export interface EntitlementPayload {
  v: 1;
  sub: string;
  platform: Platform;
  productId: string;
  status: EntitlementStatus;
  issuedAt: number;
  originalTransactionId: string;
  kid: string;
}

export interface EntitlementRecord {
  id: string;
  platform: Platform;
  productId: string;
  originalTransactionId: string;
  purchaseToken: string;
  status: EntitlementStatus;
  userId?: string;
  createdAt: number;
  updatedAt: number;
}

export interface IssueEntitlementInput {
  platform: Platform;
  productId: string;
  originalTransactionId: string;
  purchaseToken: string;
  userId?: string;
}

const B64URL = (buf: Buffer): string =>
  buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

const FROM_B64URL = (s: string): Buffer => {
  const pad = s.length % 4 === 0 ? "" : "=".repeat(4 - (s.length % 4));
  return Buffer.from(s.replace(/-/g, "+").replace(/_/g, "/") + pad, "base64");
};

export function sha256Hex(input: string): string {
  return createHash("sha256").update(input).digest("hex");
}

function seedToPkcs8Der(seed: Buffer): Buffer {
  const prefix = Buffer.from("302e020100300506032b657004220420", "hex");
  return Buffer.concat([prefix, seed]);
}

export class EntitlementSigner {
  private readonly privateKey: ReturnType<typeof createPrivateKey>;
  private readonly publicKey: ReturnType<typeof createPublicKey>;
  private readonly keyId: string;

  constructor(privateKeyBase64: string, publicKeyBase64: string, keyId: string) {
    this.keyId = keyId || "dev-kid-1";
    if (!privateKeyBase64 || !publicKeyBase64) {
      const kp = generateKeyPairSync("ed25519");
      this.privateKey = kp.privateKey;
      this.publicKey = kp.publicKey;
      // eslint-disable-next-line no-console
      console.warn("[entitlement] no key configured; using ephemeral dev keypair.");
      return;
    }
    const seedOrDer = Buffer.from(privateKeyBase64, "base64");
    let priv: ReturnType<typeof createPrivateKey>;
    if (seedOrDer.length === 32) {
      priv = createPrivateKey({ key: seedToPkcs8Der(seedOrDer), format: "der", type: "pkcs8" });
    } else {
      priv = createPrivateKey({ key: seedOrDer, format: "der", type: "pkcs8" });
    }
    this.privateKey = priv;
    const pubBytes = Buffer.from(publicKeyBase64, "base64");
    // public key raw 32 bytes -> spki der
    let pub: ReturnType<typeof createPublicKey>;
    if (pubBytes.length === 32) {
      const spkiPrefix = Buffer.from("302a300506032b6570032100", "hex");
      pub = createPublicKey({ key: Buffer.concat([spkiPrefix, pubBytes]), format: "der", type: "spki" });
    } else {
      pub = createPublicKey({ key: pubBytes, format: "der", type: "spki" });
    }
    this.publicKey = pub;
  }

  issue(input: IssueEntitlementInput): { token: string; payload: EntitlementPayload } {
    const sub = "ent:" + sha256Hex(`${input.platform}:${input.originalTransactionId}`).slice(0, 32);
    const payload: EntitlementPayload = {
      v: 1,
      sub,
      platform: input.platform,
      productId: input.productId,
      status: "active",
      issuedAt: Date.now(),
      originalTransactionId: input.originalTransactionId,
      kid: this.keyId,
    };
    const payloadB64 = B64URL(Buffer.from(JSON.stringify(payload), "utf8"));
    const sig = sign(null, Buffer.from(payloadB64, "utf8"), this.privateKey);
    const token = `${payloadB64}.${B64URL(sig)}`;
    return { token, payload };
  }

  verify(token: string): EntitlementPayload | null {
    const parts = token.split(".");
    if (parts.length !== 2) return null;
    const [payloadB64, sigB64] = parts as [string, string];
    let payload: EntitlementPayload;
    try {
      payload = JSON.parse(Buffer.from(FROM_B64URL(payloadB64)).toString("utf8")) as EntitlementPayload;
    } catch {
      return null;
    }
    const ok = verify(null, Buffer.from(payloadB64, "utf8"), this.publicKey, FROM_B64URL(sigB64));
    if (!ok) return null;
    if (payload.v !== 1) return null;
    return payload;
  }

  signBlocklist(canonical: string): string {
    const sig = sign(null, Buffer.from(canonical, "utf8"), this.privateKey);
    return sig.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }

  publicKeyBase64(): string {
    try {
      const der = this.publicKey.export({ type: "spki", format: "der" }) as Buffer;
      // raw key is last 32 bytes
      return B64URL(der.subarray(der.length - 32));
    } catch {
      return "";
    }
  }
}

export function verifyWithPublicKey(token: string, publicKeyBase64: string): EntitlementPayload | null {
  try {
    const pubBytes = Buffer.from(publicKeyBase64, "base64");
    let pub: ReturnType<typeof createPublicKey>;
    if (pubBytes.length === 32) {
      const spkiPrefix = Buffer.from("302a300506032b6570032100", "hex");
      pub = createPublicKey({ key: Buffer.concat([spkiPrefix, pubBytes]), format: "der", type: "spki" });
    } else {
      pub = createPublicKey({ key: pubBytes, format: "der", type: "spki" });
    }
    const parts = token.split(".");
    if (parts.length !== 2) return null;
    const [payloadB64, sigB64] = parts as [string, string];
    const payload = JSON.parse(Buffer.from(FROM_B64URL(payloadB64)).toString("utf8")) as EntitlementPayload;
    const ok = verify(null, Buffer.from(payloadB64, "utf8"), pub, FROM_B64URL(sigB64));
    if (!ok) return null;
    if (payload.v !== 1) return null;
    return payload;
  } catch {
    return null;
  }
}

export function b64urlEncode(buf: Buffer): string {
  return B64URL(buf);
}
export function b64urlDecode(s: string): Buffer {
  return FROM_B64URL(s);
}
