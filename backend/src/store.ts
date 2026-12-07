// Storage abstraction for entitlement records, encrypted purchase tokens,
// and blocklist version metadata. Implementations: MemoryStore (dev/test),
// FileStore (single-node persistence), and (intended) a Postgres adapter
// using sql/schema.sql.

import { readFileSync, writeFileSync, existsSync, mkdirSync, renameSync } from "node:fs";
import { dirname } from "node:path";
import type { EntitlementRecord, Platform } from "./entitlement.ts";

export interface Store {
  getEntitlement(id: string): Promise<EntitlementRecord | null>;
  getEntitlementByOriginalTx(platform: Platform, originalTransactionId: string): Promise<EntitlementRecord | null>;
  upsertEntitlement(rec: EntitlementRecord): Promise<void>;
  listEntitlements(userId?: string): Promise<EntitlementRecord[]>;
  deleteEntitlement(id: string): Promise<void>;

  getBlocklistVersion(): Promise<{ version: string; sha256: string; updatedAt: number } | null>;
  setBlocklistVersion(v: { version: string; sha256: string; updatedAt: number }): Promise<void>;
}

export class MemoryStore implements Store {
  private entitlements = new Map<string, EntitlementRecord>();
  private byTx = new Map<string, string>(); // platform:tx -> id
  private blocklist: { version: string; sha256: string; updatedAt: number } | null = null;

  async getEntitlement(id: string): Promise<EntitlementRecord | null> {
    return this.entitlements.get(id) ?? null;
  }
  async getEntitlementByOriginalTx(platform: Platform, originalTransactionId: string): Promise<EntitlementRecord | null> {
    const id = this.byTx.get(`${platform}:${originalTransactionId}`);
    if (!id) return null;
    return this.entitlements.get(id) ?? null;
  }
  async upsertEntitlement(rec: EntitlementRecord): Promise<void> {
    this.entitlements.set(rec.id, rec);
    this.byTx.set(`${rec.platform}:${rec.originalTransactionId}`, rec.id);
  }
  async listEntitlements(userId?: string): Promise<EntitlementRecord[]> {
    const all = [...this.entitlements.values()];
    return userId ? all.filter((r) => r.userId === userId) : all;
  }
  async deleteEntitlement(id: string): Promise<void> {
    const rec = this.entitlements.get(id);
    if (rec) this.byTx.delete(`${rec.platform}:${rec.originalTransactionId}`);
    this.entitlements.delete(id);
  }
  async getBlocklistVersion() {
    return this.blocklist;
  }
  async setBlocklistVersion(v: { version: string; sha256: string; updatedAt: number }) {
    this.blocklist = v;
  }
}

export class FileStore implements Store {
  private path: string;
  private data: {
    entitlements: Record<string, EntitlementRecord>;
    byTx: Record<string, string>;
    blocklist: { version: string; sha256: string; updatedAt: number } | null;
  };

  constructor(path: string) {
    this.path = path;
    if (existsSync(path)) {
      try {
        this.data = JSON.parse(readFileSync(path, "utf8")) as typeof this.data;
      } catch {
        this.data = { entitlements: {}, byTx: {}, blocklist: null };
      }
    } else {
      this.data = { entitlements: {}, byTx: {}, blocklist: null };
    }
  }

  /** Temp file + rename, so a crash mid-write cannot truncate entitlements. */
  private persist(): void {
    mkdirSync(dirname(this.path), { recursive: true });
    const tmp = `${this.path}.tmp`;
    writeFileSync(tmp, JSON.stringify(this.data, null, 2), "utf8");
    renameSync(tmp, this.path);
  }

  async getEntitlement(id: string): Promise<EntitlementRecord | null> {
    return this.data.entitlements[id] ?? null;
  }
  async getEntitlementByOriginalTx(platform: Platform, originalTransactionId: string): Promise<EntitlementRecord | null> {
    const id = this.data.byTx[`${platform}:${originalTransactionId}`];
    if (!id) return null;
    return this.data.entitlements[id] ?? null;
  }
  async upsertEntitlement(rec: EntitlementRecord): Promise<void> {
    this.data.entitlements[rec.id] = rec;
    this.data.byTx[`${rec.platform}:${rec.originalTransactionId}`] = rec.id;
    this.persist();
  }
  async listEntitlements(userId?: string): Promise<EntitlementRecord[]> {
    const all = Object.values(this.data.entitlements);
    return userId ? all.filter((r) => r.userId === userId) : all;
  }
  async deleteEntitlement(id: string): Promise<void> {
    const rec = this.data.entitlements[id];
    if (rec) delete this.data.byTx[`${rec.platform}:${rec.originalTransactionId}`];
    delete this.data.entitlements[id];
    this.persist();
  }
  async getBlocklistVersion() {
    return this.data.blocklist;
  }
  async setBlocklistVersion(v: { version: string; sha256: string; updatedAt: number }) {
    this.data.blocklist = v;
    this.persist();
  }
}
