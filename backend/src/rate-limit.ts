export class RateLimiter {
  private buckets = new Map<string, { count: number; resetAt: number }>();
  private windowMs: number;
  private max: number;

  constructor(windowMs: number, max: number) {
    this.windowMs = windowMs;
    this.max = max;
  }

  check(key: string): { allowed: boolean; remaining: number; resetAt: number } {
    const now = Date.now();
    const b = this.buckets.get(key);
    if (!b || now > b.resetAt) {
      const nb = { count: 1, resetAt: now + this.windowMs };
      this.buckets.set(key, nb);
      return { allowed: true, remaining: this.max - 1, resetAt: nb.resetAt };
    }
    if (b.count >= this.max) {
      return { allowed: false, remaining: 0, resetAt: b.resetAt };
    }
    b.count += 1;
    return { allowed: true, remaining: this.max - b.count, resetAt: b.resetAt };
  }
}
