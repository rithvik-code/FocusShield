// FocusShield backend configuration. All secrets come from environment variables.
// Never hardcode secrets; the client only ever receives the public key + tokens.

import { isPlausibleVpa, normaliseVpa } from "./upi.ts";

export interface AppConfig {
  port: number;
  host: string;
  nodeEnv: "development" | "production" | "test";
  entitlement: {
    privateKeyBase64: string;
    publicKeyBase64: string;
    keyId: string;
  };
  tokenEncryptionKeyBase64: string;
  google: {
    serviceAccountJson: string;
    packageName: string;
  };
  apple: {
    issuerId: string;
    keyId: string;
    privateKeyPem: string;
    bundleId: string;
    environment: "sandbox" | "production";
  };
  databaseUrl: string;
  /** JSON file holding entitlement records; always written, survives restarts. */
  storePath: string;
  corsOrigin: string;
  /** Bearer secret for admin-only routes. Empty disables those routes. */
  adminApiKey: string;
  /** Direct-UPI checkout (non-Play distribution). */
  upi: {
    payeeVpa: string;
    payeeName: string;
    amountPaise: number;
    orderTtlMs: number;
    /** Pending/paid orders on disk, so a restart cannot lose a payment. */
    storePath: string;
    /** Enabled only when a plausible payee VPA is configured. */
    enabled: boolean;
  };
  /** Razorpay hosted checkout + signed webhook (automatic confirmation). */
  razorpay: {
    keyId: string;
    keySecret: string;
    /** HMAC secret set on the webhook in the Razorpay dashboard. */
    webhookSecret: string;
    /** Payment links are offered only when both API keys exist. */
    enabled: boolean;
  };
}

function env(name: string, fallback = ""): string {
  return process.env[name] ?? fallback;
}

function upiConfig(): AppConfig["upi"] {
  const rawVpa = env("UPI_PAYEE_VPA");
  const payeeVpa = normaliseVpa(rawVpa);
  const amountPaise = Math.max(100, Math.floor(Number(env("UPI_PRICE_PAISE", "19900")) || 19900));
  const ttlMinutes = Math.max(5, Math.floor(Number(env("UPI_ORDER_TTL_MINUTES", "30")) || 30));
  return {
    payeeVpa,
    payeeName: env("UPI_PAYEE_NAME", "FocusShield"),
    amountPaise,
    orderTtlMs: ttlMinutes * 60_000,
    storePath: env("UPI_ORDER_STORE_PATH", "./data/upi-orders.json"),
    enabled: isPlausibleVpa(payeeVpa),
  };
}

function razorpayConfig(): AppConfig["razorpay"] {
  const keyId = env("RAZORPAY_KEY_ID").trim();
  const keySecret = env("RAZORPAY_KEY_SECRET").trim();
  return {
    keyId,
    keySecret,
    webhookSecret: env("RAZORPAY_WEBHOOK_SECRET").trim(),
    enabled: keyId.length > 0 && keySecret.length > 0,
  };
}

export function loadConfig(): AppConfig {
  const nodeEnvRaw = env("NODE_ENV", "development");
  const nodeEnv: AppConfig["nodeEnv"] =
    nodeEnvRaw === "production" || nodeEnvRaw === "test" ? nodeEnvRaw : "development";
  return {
    port: Number(env("PORT", "8787")) || 8787,
    host: env("HOST", "127.0.0.1"),
    nodeEnv,
    entitlement: {
      privateKeyBase64: env("ENTITLEMENT_PRIVATE_KEY_BASE64"),
      publicKeyBase64: env("ENTITLEMENT_PUBLIC_KEY_BASE64"),
      keyId: env("ENTITLEMENT_KEY_ID", "dev-kid-1"),
    },
    tokenEncryptionKeyBase64: env("TOKEN_ENCRYPTION_KEY"),
    google: {
      serviceAccountJson: env("GOOGLE_SERVICE_ACCOUNT_JSON"),
      packageName: env("GOOGLE_PACKAGE_NAME", "com.focusshield.app"),
    },
    apple: {
      issuerId: env("APPLE_ISSUER_ID"),
      keyId: env("APPLE_KEY_ID"),
      privateKeyPem: env("APPLE_PRIVATE_KEY_PEM"),
      bundleId: env("APPLE_BUNDLE_ID", "com.focusshield.app"),
      environment: env("APPLE_ENVIRONMENT", "sandbox") === "production" ? "production" : "sandbox",
    },
    databaseUrl: env("DATABASE_URL"),
    storePath: env("STORE_PATH", "./data/store.json"),
    corsOrigin: env("CORS_ORIGIN", "http://localhost:8080"),
    adminApiKey: env("ADMIN_API_KEY"),
    upi: upiConfig(),
    razorpay: razorpayConfig(),
  };
}
