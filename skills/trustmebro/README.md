# TrustMeBro skill

Trust me bro. Now with receipts. This agent skill signs AI answers with an AISIG receipt and verifies receipts. A receipt is a short text block at the end of an answer. It proves that exactly this text was signed with this user's key, on this computer, at the stated time, with the declared AI model. Signing and verifying run locally and offline, with no network access and no dependencies beyond the operating system.

- `SKILL.md`: instructions for the agent.
- `trustmebro.ps1`: Windows (PowerShell 5.1+). The signing key is created in the TPM and cannot be exported.
- `trustmebro.sh`: Linux and macOS (bash and OpenSSL). The key is stored in `~/.aisig/key.pem`.

Use it in an agent that runs on your own computer (Claude Code, Codex CLI, Gemini CLI, Copilot CLI, Cursor and others). Sandboxed web chats are not suitable, because the key must stay on your machine.

Install in Claude Code:

```
/plugin install trustmebro --marketplace kimbo128/trustmebro
```

Other agents: `gh skill install kimbo128/trustmebro trustmebro` or `npx skills add kimbo128/trustmebro`.

Specification, verifier page and test vectors: https://github.com/kimbo128/trustmebro. License: Apache-2.0.
