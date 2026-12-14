---
name: trustmebro
description: Signs an AI answer with an AISIG receipt (a block at the end of the answer that proves this user, on this computer, produced exactly this text with this AI at this time) and verifies AISIG receipts. Use when the user asks to sign, seal or "belegen" an answer, asks "trust me bro?" or wants receipts, or wants to check/verify a text that ends with an ```aisig block. Works offline.
license: Apache-2.0
compatibility: Windows needs PowerShell 5.1 or later; Linux and macOS need bash and OpenSSL. Runs locally, no network access. Not useful in sandboxed web chats, because the signing key must live on the user's own computer.
metadata:
  author: kimbo128
  version: "1.1"
  homepage: https://github.com/kimbo128/trustmebro
---

# TrustMeBro: sign and verify AI answers

Trust me bro. Now with receipts. This skill adds a small AISIG receipt block at the end of an answer. Anyone can later
check, offline, that the text is unchanged and was signed with this user's key on this computer at the stated time.
Format specification: https://github.com/kimbo128/trustmebro/blob/main/SPEC.md

## Data flow (what this skill does on the computer)

- **No network access.** Nothing is sent anywhere.
- **Reads** only the answer text you write to a temporary file, and optionally a prompt file.
- **Writes** the temporary files, which are deleted afterwards, and a signed answer file only when the user gets one.
  On first use it creates one signing key:
  - Windows: in the TPM, or in the Windows key store if there is no TPM. The key is non-exportable and bound to this user account.
  - Linux and macOS: the file `~/.aisig/key.pem`, readable only by the user.
- The tools are the two scripts next to this file: `trustmebro.ps1` (Windows) and `trustmebro.sh` (Linux, macOS). Both are short and readable.
- On Windows, `-ExecutionPolicy Bypass` applies only to that single PowerShell process.

In the commands below, `<dir>` is the directory containing this SKILL.md.

## Which tool

- **Windows:** always `trustmebro.ps1`, also when your shell is Git Bash. Only it keeps the key in the TPM; `trustmebro.sh` would create a plain key file.
- **Linux, macOS, WSL:** `trustmebro.sh` (needs `openssl`).

## When to use

**One receipt covers exactly one answer.** Sign only when the user asks for it. Never on your own initiative.

- **After the fact:** the user asks about your previous answer, e.g. "trust me bro?", "sign that", "signiere das",
  "receipts please". Chat messages cannot be changed, so you send a new, signed copy of that one answer, **exactly as it
  was**, character for character.
- **Right away:** the user asks for a signed answer up front, e.g. "answer X and sign it". Sign the answer you write.
- **Several messages or the whole chat:** not supported, on purpose. Copying many messages by retyping them cannot be
  proven exact, and long chats get summarized. Say so briefly and offer to sign the last answer. If the user wants every
  answer signed from now on, sign each answer on its own when you write it.
- **Text you did not write** (pasted by the user, from another AI, a web page): sign it only if the user insists, with
  `<model>` set to what the user says produced it, or `unknown`. Never with your own model name.
- **Not on the user's computer:** if you run in a hosted sandbox (e.g. a web chat with code execution), say before
  signing that the key is a throwaway key on that server, so the receipt only shows the text is unchanged since signing,
  not who signed it.

**Verify** when the user asks to check a text that ends with an `` ```aisig `` block, or gives a file to check.

## Sign

1. Take the exact answer text (see above) and write it to a temporary file with a unique name, e.g. `tmb-<random>.md` in
   the temp directory (`%TEMP%` on Windows, `/tmp` elsewhere), encoded as UTF-8.
2. Run the tool. It writes the answer together with its receipt to `<signed-file>`, which must not exist yet: normally a
   second temporary file such as `tmb-<random>-signed.md`.
   - `<model>` is the exact model identifier you are running as, taken from your system context. Never guess a different one; use `unknown` if you do not know it.
   - `purpose` is optional. Set it only if the user states one, e.g. `draft`, `analysis`, `review`, `approval`.
   - Windows:
     `powershell -NoProfile -ExecutionPolicy Bypass -File "<dir>/trustmebro.ps1" sign -File "<tmp-file>" -Model "<model>" -Out "<signed-file>" [-Purpose "<purpose>"]`
   - Linux, macOS:
     `bash "<dir>/trustmebro.sh" sign --out "<signed-file>" "<tmp-file>" "<model>" ["<purpose>"]`
3. **Self-check:** run `verify` on `<signed-file>` (see below). It must report VALID. If it does not, do not present the
   receipt; tell the user that signing failed and show the tool output.
4. Reply:
   - **In the chat** (normal case): reproduce the content of `<signed-file>` exactly: the answer, one empty line, the
     complete `` ```aisig `` block. Write nothing after the block, not even a joke. Any text after it is not covered,
     and verifiers will not find the receipt.
   - **As a file**, when the answer is long (more than about 60 lines) or the user asks for a file: use
     `signed-<UTC time as yyyyMMddTHHmmssZ>.md` in the current working directory (or the folder the user names) as
     `<signed-file>`. Reply briefly with the file path, the self-check result and the key fingerprint; do not paste the
     receipt into the chat. Mention that the file, not the chat message, is the signed version.
5. Delete the temporary files. Keep a signed file the user got.

**First signature:** if the tool prints `trustmebro: created a new signing key …` on stderr, tell the user, in a separate
message before the signed answer, that a signing key was created for them on this computer. Show its fingerprint with
`trustmebro.ps1 info` or `trustmebro.sh info`. They can give that fingerprint to people who should recognize their receipts.

## Verify

1. If the user gives a file path, use that file. Otherwise write the text the user provided, **exactly** including the receipt block, to a temporary file with a unique name.
2. Run:
   - Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File "<dir>/trustmebro.ps1" verify -File "<file>"`
   - Linux, macOS: `bash "<dir>/trustmebro.sh" verify "<file>"`
3. Show the tool's **complete output** in a code block, unchanged. Then explain it in the user's language. You may open
   with one short, light line in the spirit of the project (e.g. "Legit, bro." or "Somebody edited this, bro."), then be precise:
   - **VALID** (legit, bro): the text is unchanged and was signed with the key shown.
   - **ALTERED** (somebody edited this, bro): the receipt is genuine, but the text was changed or not copied exactly. Suggest copying the raw text with the chat's copy button.
   - **INVALID** (fake bro alert): the receipt was forged or modified.
   - **MALFORMED**: the receipt is damaged or incomplete.
   - **MALFORMED (unsupported key type …)**: the Windows tool checks P-256 keys only. For RSA keys or certificates, use the verifier page https://kimbo128.github.io/trustmebro/ or `trustmebro.sh`.
   - **No AISIG receipt found at the end of the text**: the block is missing, or there is text after it, e.g. a closing remark the user pasted along. Often the text was selected with the mouse in a chat window: that copies the rendered view, which drops the `` ``` `` fence lines and joins lines. Ask for the text copied with the chat's copy button, ending with the block.
   - **Several receipts** ("Receipt 1 (counted from the end)", "Receipt 2 …"): the text was countersigned, e.g. by a reviewer. Each receipt is judged separately; receipt 1 is the last one.
   - Exit code 0 means all receipts are VALID, 1 means at least one is not, and 2 means none was found.

   Keep jokes out of anything formal: if the user works in a regulated or professional context, or asks for a report, skip the banter.
4. Delete the temporary file if you created one.
5. Mention that anyone can check independently, without AI: with the verifier page https://kimbo128.github.io/trustmebro/ (a single HTML file that also works offline when saved), or with the OpenSSL commands in Annex B of the specification.

## Rules

- Never compute hashes or signatures yourself, and never decide a result yourself. Only the tool's output counts. If the tool cannot run, say so; do not guess.
- Never change a single character of a signed answer, including its formatting, after signing.
- Never read, print or copy the private key.
- Time, user, computer and model in a receipt are declared by this computer. On Windows, `signer` is `DOMAIN\user`; on Linux and macOS it is the user name. A receipt proves that the text is unchanged and was signed with this key. It does not prove that the content is true. Receipts, not vibes.
