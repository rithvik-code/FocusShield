import { generateKeyPairSync } from "node:crypto";
import { writeFileSync } from "node:fs";

const { publicKey, privateKey } = generateKeyPairSync("ed25519");
const pubDer = publicKey.export({ type: "spki", format: "der" }) as Buffer;
const privDer = privateKey.export({ type: "pkcs8", format: "der" }) as Buffer;
// Extract raw 32-byte seed (last 32 bytes of pkcs8 der) and raw public key (last 32 bytes of spki der).
const seed = privDer.subarray(privDer.length - 32);
const pubRaw = pubDer.subarray(pubDer.length - 32);

const seedB64 = seed.toString("base64");
const pubB64 = pubRaw.toString("base64");

const envLines = [
  `ENTITLEMENT_PRIVATE_KEY_BASE64=${seedB64}`,
  `ENTITLEMENT_PUBLIC_KEY_BASE64=${pubB64}`,
  `ENTITLEMENT_KEY_ID=dev-kid-1`,
];
writeFileSync(".env.keys", envLines.join("\n") + "\n", "utf8");
console.log("Generated .env.keys (merge into .env).");
console.log("Public key (embed in client AppConfig):", pubB64);
console.log("Seed length:", seed.length, "pub length:", pubRaw.length);
