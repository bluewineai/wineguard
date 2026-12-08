# Wineguard Agent Instructions

- **Parallel Documentation Rule:** Whenever any CLI flag, `wineguard.yaml` field, API endpoint, or feature behavior is added or modified, you MUST inspect `docs/content/docs/` and update the corresponding Fumadocs pages in the same change.
- **No Hardcoded Policies:** All policy rules must be evaluated declaratively via `cel.dev/cel-go` from `wineguard.yaml`.
- **Encrypted Local State:** Keep `.wineguard/*.vault` and `~/.wineguard/account.vault` encrypted via `cli/internal/vault/crypto.go`.
