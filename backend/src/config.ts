// FocusShield backend configuration. All secrets come from environment variables.
// Never hardcode secrets; the client only ever receives the public key + tokens.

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
  corsOrigin: string;
  /** Bearer secret for admin-only routes. Empty disables those routes. */
  adminApiKey: string;
}

function env(name: string, fallback = ""): string {
  return process.env[name] ?? fallback;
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
    corsOrigin: env("CORS_ORIGIN", "http://localhost:8080"),
    adminApiKey: env("ADMIN_API_KEY"),
  };
}
