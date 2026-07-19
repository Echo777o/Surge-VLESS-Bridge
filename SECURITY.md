# Security

The bridge source repository is public, but the VLESS subscription remains in
the private `Echo777o/Loon_Scripts` repository.

- Never commit GitHub tokens, VLESS UUIDs, private keys, generated mihomo YAML,
  runtime state, logs, or subscription responses.
- Use a fine-grained GitHub token restricted to `Echo777o/Loon_Scripts` with
  read-only Contents permission.
- The installer stores the token in macOS Keychain. The bridge has no plaintext
  token-file fallback.
- The managed local Surge profile and dynamic mapping use mode `600`; the
  complete remote profile is never copied into Bridge logs.
- The mihomo controller uses an owner-only Unix socket. No TCP controller port
  is opened.
- Persistent logs contain errors only, use a 2 MiB limit, and retain three
  rotated backups. Review diagnostics before sharing them.
- Invalid nodes and occupied listener ports are excluded from the active
  runtime mapping so healthy listeners can continue in the shared core.

If a credential is exposed, revoke it in GitHub immediately and create a new
fine-grained token.
