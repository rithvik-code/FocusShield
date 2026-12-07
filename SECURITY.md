# Security

- Entitlement tokens are Ed25519-signed by the backend and verified on-device with an embedded public key.
- Purchase tokens are encrypted at rest (AES-256-GCM) in the backend store.
- No browsing history, DNS queries, or page content is ever transmitted or stored.
- Certificate pinning should be enabled for production backend calls.
- Report vulnerabilities to security@focusshield.example (placeholder).
```
