// Direct-UPI checkout for NON-PLAY distribution.
//
// Money moves outside the app: the app asks for a server-issued order, shows a
// UPI intent/QR built from it, the buyer pays the payee VPA, and an operator
// confirms receipt via POST /upi/orders/:id/confirm (ADMIN_API_KEY) or the
// admin page at /admin/upi. Only then does the server sign an entitlement
// token. A client can never confirm its own payment, and the amount + payee
// come from the server, never the caller.
//
// Orders are ALWAYS written to disk (atomic replace), so a backend restart or a
// buyer closing the app cannot lose a payment that is waiting to be confirmed.
// The buyer can keep polling with the claim secret afterwards and still receive
// the signed unlock.

import { createHash, randomBytes, randomUUID, timingSafeEqual } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";

export type UpiOrderStatus = "pending" | "paid" | "expired";

/** The one product this backend sells. */
export const UPI_PRODUCT_ID = "focusshield_unlock";

export interface UpiOrder {
  id: string;
  reference: string;
  amountPaise: number;
  currency: "INR";
  status: UpiOrderStatus;
  /** SHA-256 of the claim secret handed to the buyer's app at creation. */
  claimHash: string;
  /**
   * SHA-256 of the printed recovery code. Lets a reinstall claim the order
   * with `FS-` reference + code alone. Absent on orders created before this
   * existed (they simply cannot be restored cross-device).
   */
  recoveryHash?: string;
  createdAt: number;
  expiresAt: number;
  paidAt?: number;
}

/** What is safe to return to the app. Never includes the claim hash. */
export interface UpiOrderView {
  orderId: string;
  reference: string;
  amountPaise: number;
  currency: "INR";
  status: UpiOrderStatus;
  createdAt: number;
  expiresAt: number;
  paidAt?: number;
}

const REFERENCE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

export function sha256Hex(input: string): string {
  return createHash("sha256").update(input, "utf8").digest("hex");
}

export function normaliseVpa(vpa: string): string {
  return vpa.trim().toLowerCase();
}

/** Loose VPA shape check; a real PSP validates the handle itself. */
export function isPlausibleVpa(vpa: string): boolean {
  return /^[a-z0-9][a-z0-9._-]{1,60}@[a-z]{2,30}$/.test(normaliseVpa(vpa));
}

export function buildUpiUri(params: {
  payeeVpa: string;
  payeeName: string;
  amountPaise: number;
  reference: string;
}): string {
  const query = new URLSearchParams({
    pa: normaliseVpa(params.payeeVpa),
    pn: params.payeeName,
    am: (params.amountPaise / 100).toFixed(2),
    cu: "INR",
    tn: params.reference,
  });
  return `upi://pay?${query.toString()}`;
}

function makeReference(): string {
  let out = "FS-";
  for (const byte of randomBytes(6)) {
    out += REFERENCE_ALPHABET[byte % REFERENCE_ALPHABET.length];
  }
  return out;
}

const RECOVERY_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

/** 16 unambiguous characters = 80 bits, shown as XXXX-XXXX-XXXX-XXXX. */
export function makeRecoveryCode(): string {
  const bytes = randomBytes(16);
  let raw = "";
  for (const byte of bytes) raw += RECOVERY_ALPHABET[byte % RECOVERY_ALPHABET.length];
  return raw.match(/.{4}/g)!.join("-");
}

/** Accepts the code however the buyer retyped it: dashes, spaces, lower case. */
export function normaliseRecoveryCode(code: string): string {
  return code.replace(/[\s-]/g, "").toUpperCase();
}

export function isPlausibleRecoveryCode(code: string): boolean {
  return /^[A-HJ-NP-Z2-9]{16}$/.test(normaliseRecoveryCode(code));
}

function isOrder(value: unknown): value is UpiOrder {
  if (!value || typeof value !== "object") return false;
  const o = value as Partial<UpiOrder>;
  return (
    typeof o.id === "string" &&
    typeof o.reference === "string" &&
    typeof o.amountPaise === "number" &&
    typeof o.claimHash === "string" &&
    typeof o.createdAt === "number" &&
    typeof o.expiresAt === "number" &&
    (o.status === "pending" || o.status === "paid" || o.status === "expired")
  );
}

export class UpiOrders {
  private readonly orders = new Map<string, UpiOrder>();
  private readonly path?: string;

  constructor(path?: string) {
    this.path = path;
    if (!path || !existsSync(path)) return;
    try {
      const raw = JSON.parse(readFileSync(path, "utf8")) as { orders?: unknown[] };
      for (const order of raw.orders ?? []) {
        if (isOrder(order)) this.orders.set(order.id, order);
      }
    } catch {
      // Corrupt file: start empty rather than refusing to boot.
    }
  }

  /** Write via a temp file + rename so a crash mid-write cannot truncate data. */
  private persist(): void {
    if (!this.path) return;
    mkdirSync(dirname(this.path), { recursive: true });
    const tmp = `${this.path}.tmp`;
    writeFileSync(
      tmp,
      JSON.stringify({ version: 1, orders: [...this.orders.values()] }, null, 2),
      "utf8"
    );
    renameSync(tmp, this.path);
  }

  create(
    amountPaise: number,
    ttlMs: number
  ): { order: UpiOrder; claimToken: string; recoveryCode: string } {
    const claimToken = randomBytes(32).toString("base64url");
    const recoveryCode = makeRecoveryCode();
    const now = Date.now();

    // References are what the operator reads off a bank statement; never reuse
    // one, or a confirmation could unlock the wrong order.
    let reference = makeReference();
    for (let attempt = 0; attempt < 50; attempt++) {
      if (!this.findByReference(reference)) break;
      reference = makeReference();
    }

    const order: UpiOrder = {
      id: randomUUID(),
      reference,
      amountPaise,
      currency: "INR",
      status: "pending",
      claimHash: sha256Hex(claimToken),
      recoveryHash: sha256Hex(normaliseRecoveryCode(recoveryCode)),
      createdAt: now,
      expiresAt: now + ttlMs,
    };
    this.orders.set(order.id, order);
    this.persist();
    return { order, claimToken, recoveryCode };
  }

  /** Expiry is derived on read, so an abandoned order can never stay payable. */
  get(id: string): UpiOrder | null {
    const order = this.orders.get(id.trim());
    if (!order) return null;
    if (order.status === "pending" && Date.now() > order.expiresAt) {
      order.status = "expired";
      this.persist();
    }
    return order;
  }

  claimMatches(order: UpiOrder, claimToken: string): boolean {
    const presented = createHash("sha256").update(claimToken, "utf8").digest();
    const expected = Buffer.from(order.claimHash, "hex");
    return presented.length === expected.length && timingSafeEqual(presented, expected);
  }

  /** Proof for a reinstall: the reference plus the printed recovery code. */
  recoveryMatches(order: UpiOrder, recoveryCode: string): boolean {
    if (!order.recoveryHash) return false;
    const normalised = normaliseRecoveryCode(recoveryCode);
    if (!isPlausibleRecoveryCode(normalised)) return false;
    const presented = createHash("sha256").update(normalised, "utf8").digest();
    const expected = Buffer.from(order.recoveryHash, "hex");
    return presented.length === expected.length && timingSafeEqual(presented, expected);
  }

  /** Lets an operator confirm using the reference they see in their UPI app. */
  findByReference(reference: string): UpiOrder | null {
    const target = reference.trim().toUpperCase();
    if (!target) return null;
    for (const order of this.orders.values()) {
      if (order.reference === target) return this.get(order.id);
    }
    return null;
  }

  /** Accepts an order id (UUID) or an FS- reference. */
  find(key: string): UpiOrder | null {
    return this.get(key) ?? this.findByReference(key);
  }

  /** Newest first, with expiry applied. */
  list(status?: UpiOrderStatus | "all"): UpiOrder[] {
    const all = [...this.orders.values()]
      .map((order) => this.get(order.id) ?? order)
      .sort((a, b) => b.createdAt - a.createdAt);
    if (!status || status === "all") return all;
    return all.filter((order) => order.status === status);
  }

  /**
   * Marks an order paid. `allowExpired` exists because money is real: a buyer
   * can pay minutes after the order expired, and refusing to confirm would
   * take their money without giving the unlock. The operator only uses it when
   * they have actually seen the credit.
   */
  markPaid(
    id: string,
    opts: { allowExpired?: boolean } = {}
  ): { ok: boolean; order?: UpiOrder; reason?: string } {
    const order = this.get(id);
    if (!order) return { ok: false, reason: "not_found" };
    if (order.status === "paid") return { ok: true, order };
    if (order.status === "expired" && !opts.allowExpired) {
      return { ok: false, order, reason: "expired" };
    }
    order.status = "paid";
    order.paidAt = Date.now();
    this.persist();
    return { ok: true, order };
  }

  view(order: UpiOrder): UpiOrderView {
    return {
      orderId: order.id,
      reference: order.reference,
      amountPaise: order.amountPaise,
      currency: order.currency,
      status: order.status,
      createdAt: order.createdAt,
      expiresAt: order.expiresAt,
      ...(order.paidAt ? { paidAt: order.paidAt } : {}),
    };
  }
}
