# Security

The bridge source repository is public, but the VLESS subscription remains in
the private `Echo777o/Loon_Scripts` repository.

- Never commit GitHub tokens, VLESS UUIDs, private keys, generated mihomo YAML,
  runtime state, logs, or subscription responses.
- Use a fine-grained GitHub token restricted to `Echo777o/Loon_Scripts` with
  read-only Contents permission.
- The installer stores the token in macOS Keychain. The bridge has no plaintext
  token-file fallback.
- The mihomo controller uses an owner-only Unix socket. No TCP controller port
  is opened.

If a credential is exposed, revoke it in GitHub immediately and create a new
fine-grained token.
