import { createServer } from "node:http";
import { createApp } from "./app.ts";
import { loadConfig } from "./config.ts";

const app = createApp();
const config = app.config;

const server = createServer(async (req, res) => {
  const proto = req.headers["x-forwarded-proto"] ?? "http";
  const host = req.headers.host ?? `${config.host}:${config.port}`;
  const url = `${proto}://${host}${req.url ?? "/"}`;
  const headers = new Headers();
  for (const [k, v] of Object.entries(req.headers)) {
    if (Array.isArray(v)) v.forEach((x) => headers.append(k, x));
    else if (v !== undefined) headers.set(k, v);
  }
  const body =
    req.method === "GET" || req.method === "HEAD"
      ? undefined
      : await new Promise<Buffer>((resolve) => {
          const chunks: Buffer[] = [];
          req.on("data", (c) => chunks.push(Buffer.from(c)));
          req.on("end", () => resolve(Buffer.concat(chunks)));
        });
  const request = new Request(url, { method: req.method ?? "GET", headers, body });
  const response = await app.handle(request);
  res.statusCode = response.status;
  response.headers.forEach((v, k) => res.setHeader(k, v));
  const buf = Buffer.from(await response.arrayBuffer());
  res.end(buf);
});

server.listen(config.port, config.host, () => {
  // eslint-disable-next-line no-console
  console.log(`FocusShield backend listening on http://${config.host}:${config.port}`);
});
