import { readFileSync, existsSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { createHash } from "node:crypto";
import type { EntitlementSigner } from "./entitlement.ts";

const __dirname = dirname(fileURLToPath(import.meta.url));

export interface BlocklistBundle {
  version: string;
  sha256: string;
  count: number;
  // newline-separated host patterns
  data: string;
  signature: string; // base64url Ed25519 over "version\nsha256"
  issuedAt: number;
}

function loadBaseList(): string[] {
  const candidates = [
    join(__dirname, "..", "data", "blocklist-sources", "base.txt"),
    join(process.cwd(), "data", "blocklist-sources", "base.txt"),
  ];
  for (const p of candidates) {
    if (existsSync(p)) {
      return readFileSync(p, "utf8")
        .split(/\r?\n/)
        .map((l) => l.trim())
        .filter((l) => l && !l.startsWith("#"));
    }
  }
  // Fallback minimal list so the endpoint always works.
  return ["doubleclick.net", "googlesyndication.com", "googleadservices.com", "facebook.com/tr", "amazon-adsystem.com"];
}

export function buildBlocklistBundle(signer: EntitlementSigner): BlocklistBundle {
  const hosts = loadBaseList();
  const data = hosts.join("\n");
  const sha256 = createHash("sha256").update(data, "utf8").digest("hex");
  const version = `bl-${sha256.slice(0, 12)}`;
  const issuedAt = Date.now();
  const signature = signer.signBlocklist(`${version}\n${sha256}`);
  return { version, sha256, count: hosts.length, data, signature, issuedAt };
}

// Add signing helper to EntitlementSigner via prototype augmentation is awkward;
// instead implement a standalone signer function using a passed key. We'll instead
// store the signer and call a method. Patch EntitlementSigner below by exporting
// a helper that takes the signer.

export function signBlocklistString(signer: EntitlementSigner, canonical: string): string {
  return signer.signBlocklist(canonical);
}
