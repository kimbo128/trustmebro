<p align="center">
  <img src="docs/images/hero.webp" alt="A smug robot in sunglasses says 'trust me bro' while a human holds up a long receipt with a verified seal" width="760">
</p>

<h1 align="center">TrustMeBro 🤝</h1>

<p align="center">
  <strong>Trust me bro. Now with receipts.</strong><br>
  The first “trust me bro” you can actually check. AI answers with a cryptographic receipt:<br>
  signed on your machine, verified by anyone, forged by no one. Offline. No server, no account, no blockchain.
</p>

<p align="center">
  <a href="https://kimbo128.github.io/trustmebro/"><strong>Check a receipt</strong></a> ·
  <a href="#install">Install the skill</a> ·
  <a href="docs/FAQ.md">FAQ</a> ·
  <a href="https://dev.to/kimbo128/i-made-my-ai-sign-its-answers-now-trust-me-bro-comes-with-receipts-2p96">The story</a> ·
  <a href="SPEC.md">Specification</a> ·
  <a href="test-vectors/">Test vectors</a>
</p>

<p align="center">
  <a href="LICENSE"><img alt="Code: Apache-2.0" src="https://img.shields.io/badge/code-Apache--2.0-2c3e5c"></a>
  <a href="LICENSE-SPEC"><img alt="Spec: CC BY 4.0" src="https://img.shields.io/badge/spec-CC%20BY%204.0-2c3e5c"></a>
  <img alt="Format: AISIG v1 draft" src="https://img.shields.io/badge/format-AISIG%20v1%20draft-b06000">
  <img alt="Works offline" src="https://img.shields.io/badge/works-offline-14a3a3">
  <img alt="Bro: certified" src="https://img.shields.io/badge/bro-cryptographically%20certified-137333">
</p>

<p align="center">
  <img src="docs/images/demo.gif" alt="Demo: the AI answers, the user asks 'trust me bro?', the AI replies with a signed receipt, the verifier says 'Legit, bro', and after editing one word it says 'Somebody edited this, bro'" width="720">
</p>

---

The internet runs on *trust me bro*. Your AI says it a thousand times a day. Now it can finally back it up.

Ask your agent to *sign it*, and it stamps a receipt under the answer. From then on, **trust me bro** means:
this **exact** text, from **this** person, on **this** computer, with **this** AI, at **this** time. Provable by anyone,
in seconds, offline, forever. Change a single comma and the receipt calls it out.

Screenshots can be faked. Receipts can't. Welcome to the era of the **verified bro**.

## Receipts or it didn't happen

````markdown
Q: Is the Great Wall of China visible from space with the naked eye?
A: No. That is a myth. From low orbit it is far too narrow to see.

Trust me, bro. Here's the receipt.

```aisig
AISIG: 1
time: 2026-12-14T08:30:38Z
signer: HOMEro
host: BROS-LAPTOP
model: claude-opus-5-5
purpose: settling-a-bet
content-sha256: d088ce1b888d0f5700c122b21a50101f86e31b340b860484f91335bd3efb07d3
keystore: file
pubkey: MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEsmHE2zLhFr/wX1L62kfU/4f0Y2iB9MGWA9D0R26WZMhNtmXJVn1v0aXOyJSR0icS9pjjeY+KyZ3M9vzhIT4lqw==
sig: MEQCIGTpbSw6HsToxwumhXwM97I8N7CuB0wHbpG4mpYqy30YAiBSzjeOaEzyfE65zhiY8rwCwBjXQLEvP5V4EWDxOBjldw==
```
````

That receipt is real (signed with the public test key). Paste it into the [verifier](https://kimbo128.github.io/trustmebro/):
you get **✅ Legit, bro.** Now change "far too narrow" to "totally visible" and try again: **🤨 Somebody edited this, bro.**

## How it works

<p align="center">
  <img src="docs/images/how-it-works.svg" alt="1 Sign it: the answer is hashed and signed on your PC, key in the TPM. 2 Share it: the receipt travels with the text. 3 Check it: anyone verifies offline. VALID means legit, bro. ALTERED means somebody edited it. INVALID means fake bro." width="100%">
</p>

1. **Sign it.** The tool hashes the answer with SHA-256 and signs the hash together with time, user, computer and model.
   On Windows the key is locked in your PC's security chip (**TPM**) and cannot be exported. Not even you can copy it.
   Bank-grade crypto (ECDSA P-256), bro-grade simplicity.
2. **Share it.** The receipt is plain text. It survives copy and paste, e-mail, Markdown and your colleague's PDF export.
3. **Check it.** Anyone recomputes the hash and checks the signature: in the browser, with the skill, or with plain OpenSSL.
   No service is asked. Takes two seconds.

| Result | Translation | Meaning |
|---|---|---|
| `VALID` | ✅ Legit, bro. | Text unchanged, signed with the key shown. |
| `ALTERED` | 🤨 Somebody edited this, bro. | The receipt is genuine, but the text was changed (or not copied exactly). |
| `INVALID` | 🚨 Fake bro alert. | The receipt itself was forged or tampered with. |
| `MALFORMED` | 🫠 Bro, that's not even a receipt. | Damaged, incomplete or unsupported. |

## Four ways to sign

| You say | What happens |
|---|---|
| *"Trust me bro?"* after an answer | **After the fact.** Chat messages can't be edited, so the AI sends a signed copy of its previous answer, word for word. |
| *"Sign the whole chat."* | **Several messages.** One signed transcript of the conversation, both sides, word for word. Also works for *"the last 3 answers"*. |
| *"Answer X and sign it."* | **Right away.** The answer arrives with its receipt. |
| *"Bro mode on."* | **Every answer, chained.** Each receipt carries a number and the hash of the one before (`seq`, `prev`). Drop an answer, and the gap shows. Rewrite one, and the chain breaks. *"Bro mode off"* ends it. |

Long answers go into a file (`signed-<time>.md`) instead of flooding the chat, and the agent verifies every receipt
before it shows it to you. Bro checks his own receipts.

Check a whole session at once, and the verifier also checks the chain:

```text
Chain 2f9c4b1a7d0e3c55: COMPLETE (seq 1-12)        🔗 Chain complete, bro.
Chain 2f9c4b1a7d0e3c55: INCOMPLETE (missing seq 7)  🕳️ Receipts are missing, bro.
Chain 2f9c4b1a7d0e3c55: BROKEN (seq 4 appears twice) ⛓️‍💥 Somebody rewrote history, bro.
```

## Install

TrustMeBro is an open [Agent Skill](https://agentskills.io), so it works with any agent that supports skills:

| Agent | Install |
|---|---|
| Claude Code | `/plugin install trustmebro --marketplace kimbo128/trustmebro` |
| GitHub Copilot and friends (GitHub CLI) | `gh skill install kimbo128/trustmebro trustmebro` |
| Cursor, Codex, Gemini CLI and many more | `npx skills add kimbo128/trustmebro` |
| Gemini CLI | `gemini skills install https://github.com/kimbo128/trustmebro.git --path skills/trustmebro` |
| Anything else | Copy [`skills/trustmebro/`](skills/trustmebro/) into the agent's skills folder |

Then just ask:

> *"Is the Great Wall visible from space? Sign the answer."*
> *"Trust me bro?"* (after any answer, to get a receipt)
> *"Bro mode on."* (signs every answer from now on, chained)
> *"Check this text."* (followed by a text that ends with an `aisig` block)

No dependencies beyond your operating system:
- Windows: PowerShell, with the key in the TPM.
- Linux and macOS: Bash and OpenSSL.

> [!NOTE]
> Use TrustMeBro in an agent that runs **on your own computer**. In a sandboxed web chat, the scripts would run on some server
> with a throwaway key, and the receipt would vouch for that server instead of for you.

### From the command line

```sh
# Windows (PowerShell 5.1+, key in the TPM)
powershell -NoProfile -ExecutionPolicy Bypass -File skills/trustmebro/trustmebro.ps1 sign   -File answer.md -Model claude-opus-5-5
powershell -NoProfile -ExecutionPolicy Bypass -File skills/trustmebro/trustmebro.ps1 verify -File signed.md

# Linux / macOS (Bash + OpenSSL, key in ~/.aisig)
bash skills/trustmebro/trustmebro.sh sign   answer.md claude-opus-5-5
bash skills/trustmebro/trustmebro.sh verify signed.md

# Bro mode: chained receipts, written to a file
bash skills/trustmebro/trustmebro.sh sign --chain --out signed-1.md answer.md claude-opus-5-5
bash skills/trustmebro/trustmebro.sh verify signed-*.md
```

On Windows the switches are `-Chain` and `-Out <file>`, and `verify` takes several files too.

### In the browser

<p align="center">
  <a href="https://kimbo128.github.io/trustmebro/"><img src="docs/images/verifier.png" alt="The TrustMeBro verifier showing 'Legit, bro.' for a valid receipt" width="640"></a>
</p>

[kimbo128.github.io/trustmebro](https://kimbo128.github.io/trustmebro/) is one static HTML file. Everything runs in your
browser and nothing is sent anywhere. Save [`verify/index.html`](verify/index.html) and it works offline, forever.

### With nothing but OpenSSL

No trust in our code needed either: [Annex B](SPEC.md#annex-b--reference-commands-informative) of the specification shows
how to check a receipt with plain OpenSSL commands.

## What a receipt proves (and what it doesn't)

Big claims, honest fine print. A real bro tells you his limits.

| ✅ Proves | ❌ Does not prove |
|---|---|
| The text is byte-for-byte what the key holder signed | That an AI wrote it (`model` is declared, not measured) |
| Nobody without the private key can create or alter the receipt | That the signing computer's clock was right |
| Which key signed it (shown as a fingerprint) | That the content is true. A signed myth is still a myth. |
| With `seq`/`prev`: whether receipts are missing from a chain | That an unsigned text was *not* produced by an AI |

**Who owns a key** is your call: compare the fingerprint with the one the signer gave you, or use certificates from your
organization's PKI. There is no central registry, no company in the middle and nothing to shut down.

More questions, like *"Can't I just fake the time?"*: see the [FAQ](docs/FAQ.md).

## Under the hood: AISIG

TrustMeBro is the friendly face. Underneath is **AISIG**, a deliberately boring open format ([SPEC.md](SPEC.md)):

- **Self-contained.** Everything needed to verify is in the receipt.
- **Offline and serverless.** Nothing to operate, nothing that can go down.
- **Boring cryptography.** SHA-256, ECDSA P-256 (ES256) or RSA. Built into every OS, every browser and OpenSSL.
- **Decentralized trust.** No CA, trust list or registry built in.
- **Small.** A few text fields, five normalization rules, a complete verifier in about 120 lines of JavaScript.
- **A building block.** Can be carried inside C2PA manifests (SPEC.md, Annex D).

### For the serious people (GxP, ALCOA+)

Yes, there is a grown-up mode. The receipt block never says "bro": it is a plain `aisig` block that fits into validated
processes. Optional fields record the **signer**, **host**, **purpose** (`analysis`, `review`, `approval`, …), the
**prompt hash** and the hashes of the **source documents** an answer relied on. A reviewer can **countersign** by appending
a second receipt. SPEC.md, Annex C maps the format to ALCOA+. TrustMeBro is a component: compliance still depends on
validation, clock control, key management and archiving in your quality system.

## Repository

| Path | Contents |
|---|---|
| [`SPEC.md`](SPEC.md) | The AISIG format, version 1 (draft) |
| [`skills/trustmebro/`](skills/trustmebro/) | Agent skill and Claude Code plugin: `SKILL.md`, `trustmebro.ps1` (Windows, TPM), `trustmebro.sh` (OpenSSL) |
| [`.claude-plugin/`](.claude-plugin/) | Plugin marketplace manifest |
| [`verify/index.html`](verify/index.html) | Browser verifier, live at [kimbo128.github.io/trustmebro](https://kimbo128.github.io/trustmebro/) |
| [`test-vectors/`](test-vectors/) | Conformance vectors with expected results |
| [`tests/run.sh`](tests/run.sh) | Runs all three verifiers against the vectors and cross-checks signing between tools |

```sh
bash tests/run.sh
```

## Contributing

Issues, spec reviews and independent implementations in any language are very welcome. An implementation is conformant
when it passes the [test vectors](test-vectors/). Changes to the format go into `SPEC.md` first. Bro-puns are reviewed
with the same rigor as cryptography.

## License

Specification: [CC BY 4.0](LICENSE-SPEC). Code, skill, verifier and test vectors: [Apache License 2.0](LICENSE).
Status: draft, version 1. Trust us, bro. We have receipts: [the tests](tests/run.sh).
