import test from "node:test";
import assert from "node:assert/strict";
import { EntitlementSigner, verifyWithPublicKey } from "../src/entitlement.ts";
import { generateKeyPairSync } from "node:crypto";

test("issue + verify roundtrip", () => {
  const signer = new EntitlementSigner("", "", "kid-1");
  // signer with empty keys uses ephemeral; instead generate via env? Use from seed path by constructing with real key.
  // Re-create with a real seed by generating one.
  const kp = generateKeyPairSync("ed25519");
  const privDer = kp.privateKey.export({ type: "pkcs8", format: "der" }) as Buffer;
  const pubDer = kp.publicKey.export({ type: "spki", format: "der" }) as Buffer;
  const seed = privDer.subarray(privDer.length - 32).toString("base64");
  const pub = pubDer.subarray(pubDer.length - 32).toString("base64");
  const s = new EntitlementSigner(seed, pub, "kid-1");
  const { token, payload } = s.issue({
    platform: "android",
    productId: "focusshield_unlock",
    originalTransactionId: "order-123",
    purchaseToken: "tok",
  });
  assert.equal(payload.status, "active");
  const v = s.verify(token);
  assert.ok(v);
  assert.equal(v?.originalTransactionId, "order-123");
  // client-side verify with public key
  const c = verifyWithPublicKey(token, pub);
  assert.ok(c);
  assert.equal(c?.kid, "kid-1");
});

test("tampered token fails verification", () => {
  const kp = generateKeyPairSync("ed25519");
  const privDer = kp.privateKey.export({ type: "pkcs8", format: "der" }) as Buffer;
  const pubDer = kp.publicKey.export({ type: "spki", format: "der" }) as Buffer;
  const seed = privDer.subarray(privDer.length - 32).toString("base64");
  const pub = pubDer.subarray(pubDer.length - 32).toString("base64");
  const s = new EntitlementSigner(seed, pub, "kid-1");
  const { token } = s.issue({ platform: "ios", productId: "p", originalTransactionId: "tx", purchaseToken: "t" });
  const tampered = token.slice(0, -4) + "AAAA";
  assert.equal(s.verify(tampered), null);
  assert.equal(verifyWithPublicKey(tampered, pub), null);
});
