# AISIG — Signed Receipts for AI Output

**Version:** 1 (Draft 0.1)
**Date:** 2026-12-11
**Status:** Working draft. Not yet stable. AISIG is the name of the format. Its reference implementation is **TrustMeBro** (https://github.com/kimbo128/trustmebro).
**License:** Specification text CC BY 4.0, reference code Apache-2.0.

---

## Abstract

AISIG is a minimal format for attaching a **signed receipt** to anything an AI produces: an answer, a report, a code snippet. A receipt is a small text block at the end of the output. It records a hash of the output, the time, optional context such as the declared model, purpose, signer and source documents, and a digital signature over all of that.

Anyone who has the output with its receipt can later check, offline and without any service, that:

1. the output has not been changed since it was signed,
2. it was signed by the holder of a specific key,
3. the signer's system declared a specific time and context.

AISIG needs no internet, no server, no registry, no blockchain and no account. It uses only SHA-256 and standard signatures (ECDSA P-256 or RSA). Both are available in every operating system and in OpenSSL.

---

## 1. Goals and non-goals

### 1.1 Goals

- **Simple.** One hash, one signature, a few text fields. It can be implemented with standard command-line tools.
- **Offline.** Creating and verifying a receipt needs no network access.
- **Decentralized.** There is no central authority. Each verifier decides which keys it trusts.
- **Portable.** The receipt travels inside the output as plain text and survives copy and paste, e-mail and Markdown rendering.
- **Durable.** Receipts can be verified decades later using only this specification.
- **Useful in regulated environments.** The fields support ALCOA+ data-integrity principles (Annex C).
- **Composable.** AISIG is a building block. It does not compete with C2PA, eIDAS or other provenance systems, and it can be carried inside them (Annex D).

### 1.2 Non-goals

AISIG deliberately does **not**:

- prove that an AI, or a particular model, generated the content (see §12);
- provide an independent, third-party proof of time;
- define a key registry, certificate authority or trust list;
- hide or encrypt the content.

---

## 2. Conventions

The key words MUST, MUST NOT, REQUIRED, SHOULD, SHOULD NOT, MAY and OPTIONAL are to be interpreted as described in RFC 2119 and RFC 8174.

| Term | Meaning |
|---|---|
| **Output** | The text produced by an AI system that is to be signed. |
| **Content** | The normalized bytes of the output that the receipt covers (§5). |
| **Receipt** | The AISIG block containing the fields and the signature. |
| **Signer** | The person or system holding the private key that creates a receipt. |
| **Verifier** | Anyone checking a receipt. |
| **Signing tool** | The software that computes the hash and signature. It is never the AI model itself. |

---

## 3. Overview

```
 AI output ──► normalize ──► SHA-256 ──► content-sha256 ─┐
                                                         ├─► fields ──► sign ──► receipt
 system clock, model, purpose, signer, sources ──────────┘
```

1. The signing tool normalizes the output and computes its SHA-256 hash.
2. It writes the receipt fields, including that hash and the current system time.
3. It signs the field lines with the signer's private key.
4. It appends the receipt to the output.

To verify, anyone recomputes the hash from the output, compares it with the receipt and checks the signature with the public key included in the receipt.

---

## 4. Receipt format

### 4.1 Embedded receipt

An embedded receipt is a fenced code block with the info string `aisig`, placed at the very end of the output:

~~~~
The assay result of batch 24-117 is 99.2 % (n = 6).
This is within the specification of 98.0–102.0 %.

```aisig
AISIG: 1
time: 2026-12-11T15:42:07Z
model: example-model-1
purpose: example
content-sha256: 03a2d104cbf024780daf587e309086e179e608b71c03f1e6e6dae73064944e07
pubkey: MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEsmHE2zLhFr/wX1L62kfU/4f0Y2iB9MGWA9D0R26WZMhNtmXJVn1v0aXOyJSR0icS9pjjeY+KyZ3M9vzhIT4lqw==
sig: MEUCIQCfoScsGPMrPXnsLXfhdYY8yYAmpJNIMESbSEJcWRcP6wIgDPeSR5i6g4FbeUmaIRW85AZdC8Io+v2FZTV4xyybo+w=
```
~~~~

Rules:

- The opening fence MUST be the line `` ```aisig `` exactly, with no indentation and no other characters. The closing fence MUST be the line `` ``` `` exactly.
- Between the fences there MUST be only field lines (§4.4). The first field line MUST be `AISIG: 1` and the last MUST be the `sig` field.
- A code block is used because every Markdown renderer shows it verbatim, so the receipt is not reformatted when displayed or copied.

**Locating receipts.** Receipts are only recognized at the end of a text. A verifier finds them as follows:

1. Remove trailing blank lines. If the last line is not `` ``` ``, there is no receipt.
2. Walk upwards from that line. Every line until a line equal to `` ```aisig `` MUST be a valid field line, and there MUST be at least one; otherwise there is no receipt. The lines between the fences are the receipt.
3. Everything before the opening fence is the receipt's **covered text**.
4. Repeat steps 1 to 3 on the covered text to find earlier receipts (§11.1).

An `aisig` code block that appears in the middle of a text, for example in documentation about AISIG, is not a receipt.

### 4.2 Detached receipt

When the output is a file that cannot carry a text block, such as a PDF, an image or a data file, the receipt MAY be stored in a separate file. That file contains only the field lines, without fences, conventionally named `<filename>.aisig`. For a detached receipt:

- `content-sha256` is the SHA-256 of the file's **raw bytes**, without normalization.
- The field `content-type: raw` MUST be present.

### 4.3 Fields

| Field | Required | Value |
|---|---|---|
| `AISIG` | yes, first line | Specification version. For this version: `1`. |
| `time` | yes | Signer's system time at signing, UTC, exactly `YYYY-MM-DDTHH:MM:SSZ`. |
| `content-sha256` | yes | SHA-256 of the content (§5), 64 lowercase hex characters. |
| `pubkey` | one of `pubkey` / `cert` | Signer's public key: DER-encoded SubjectPublicKeyInfo, Base64. |
| `cert` | one of `pubkey` / `cert` | Signer's X.509 certificate, DER, Base64. Use when the key is issued by a PKI. |
| `sig` | yes, last line | Signature over the signing input (§6), Base64. |
| `model` | no | Identifier of the AI model, **as declared** by the system, e.g. `claude-opus-5-5`. |
| `signer` | no | Name or identifier of the responsible person or system, e.g. the operating-system user account. |
| `host` | no | Name of the computer on which the receipt was created, as declared by that computer. |
| `keystore` | no | Where the private key is kept, as declared by the signing tool: `tpm`, `smartcard`, `hsm`, `os` (non-exportable key in the operating system's key store) or `file`. |
| `purpose` | no | Meaning or intended use of the output, e.g. `draft`, `analysis`, `review`, `approval`. |
| `prompt-sha256` | no | SHA-256 of the normalized prompt or question (§5), 64 lowercase hex characters. |
| `source` | no, repeatable | A document the output relies on: `<sha256-hex> <name>`. The hash is over the document's raw bytes. |
| `seq` | no | Sequence number of this receipt among all receipts made with the same key: decimal, no leading zeros. |
| `prev` | no | SHA-256 of the signing input (§6) of the previous receipt made with the same key, 64 lowercase hex characters. |
| `content-type` | no | `text` (default, normalized as in §5) or `raw` (detached, raw bytes). |
| `x-…` | no | Extension fields (Annex E). |

Each field except `source` MUST appear at most once. Fields MAY appear in any order between the first (`AISIG`) and the last (`sig`) line. The order as written is what gets signed.

### 4.4 Field syntax

A field line is:

```
<name>: <value>
```

- `name` consists of lowercase ASCII letters, digits and `-`. The only exception is `AISIG`.
- Exactly one space follows the colon.
- `value` is a single line of UTF-8 text without control characters and without leading or trailing whitespace. It MUST NOT be empty.
- Base64 values use the standard alphabet with padding (RFC 4648 §4), with no line breaks and no whitespace.
- Field values SHOULD use ASCII where possible. Non-ASCII text, such as names with accents, is allowed. It MUST be written in Unicode NFC so that independent tools produce identical bytes.

---

## 5. Content normalization

Text gets slightly altered as it passes through chat windows, editors and e-mail. AISIG therefore hashes a normalized form of the text. The rules are deliberately few, so they can be implemented in any language, including a shell pipeline.

The **content** of an embedded receipt is derived from its covered text (§4.1) as follows:

1. Interpret the text as UTF-8. Remove a leading byte order mark (U+FEFF) if present.
2. Delete every carriage return (U+000D).
3. On every line, remove trailing spaces (U+0020) and tabs (U+0009).
4. Remove all empty lines at the beginning and at the end.
5. Join the remaining lines with a single line feed (U+000A). There is no line feed after the last line.

`content-sha256` is the SHA-256 of the resulting bytes.

Nothing else is changed. In particular, there is no Unicode normalization and no Markdown processing. Signers MUST hash the output **as raw text**, for AI output usually the Markdown source, not a rendered form. Verifiers SHOULD tell users to copy the raw text, for example with the "copy" button most AI chat interfaces provide, rather than selecting rendered text.

`prompt-sha256` uses the same normalization.

---

## 6. Signing input

The signing input is built from the receipt's field lines:

1. Take all field lines of the receipt **except** the `sig` line, in the order written.
2. Append a single line feed (U+000A) to each line.
3. Concatenate them.

The `sig` value is the signature over exactly these bytes. Because `content-sha256` is one of the signed lines, the signature covers the content.

For the receipt in §4.1, the signing input is the six lines from `AISIG: 1` to the `pubkey` line, each followed by a line feed.

---

## 7. Keys and algorithms

| Key type in `pubkey` / `cert` | Signature algorithm | Signature encoding |
|---|---|---|
| EC key on curve P-256 (secp256r1) | ECDSA with SHA-256 | DER `Ecdsa-Sig-Value` (as produced by OpenSSL) |
| RSA key, modulus ≥ 2048 bits | RSASSA-PKCS1-v1_5 with SHA-256 | Raw signature bytes |

- The key type determines the algorithm. There is no separate algorithm field.
- Signers SHOULD use ECDSA P-256. It gives short receipts and is the same algorithm C2PA uses (ES256).
- RSA is allowed because many organizational smart cards and certificates use it.
- Verifiers MUST support both.
- Later versions MAY add key types, for example post-quantum algorithms. The version field identifies the rules.

**Key fingerprint.** A key is identified by the SHA-256 of its DER SubjectPublicKeyInfo, written as lowercase hex. Verifiers MUST display it.

**Key sources** (informative, from strongest to simplest):

1. A key in a hardware token, smart card, HSM or TPM, issued by an organization's PKI (`cert`). This identifies the signer and the private key cannot be copied.
2. A non-exportable key in the operating system's key store.
3. A key file generated once by the user (`pubkey`). It protects against changes by others, but not against the key holder.

**Requirement:** The private key MUST NOT be exposed to the AI model, for example in a prompt, the context window or a file the model reads. Only the signing tool uses it.

---

## 8. Creating a receipt

A conforming signing tool MUST:

1. Obtain the output as raw text.
2. Normalize it (§5) and compute `content-sha256`.
3. Read `time` from the system clock and convert it to UTC. The time MUST NOT be supplied or invented by the AI model.
4. Add the optional fields that are configured or provided. `model` MUST be the identifier as known to the system, marked in documentation as *declared*.
5. Write the field lines: `AISIG: 1` first, then the other fields, then the key (`pubkey` or `cert`).
6. Build the signing input (§6) and sign it with the private key (§7).
7. Append the `sig` line, wrap everything in the `aisig` fence and add it to the end of the output, separated by one empty line.
8. If `seq` / `prev` are used, store the new sequence number and the SHA-256 of the signing input for the next receipt. Only these values need to be stored, never the content.

The AI model MUST NOT compute hashes or signatures itself. It cannot do so reliably, and its arithmetic cannot be trusted. The model's only role is to call the signing tool and to reproduce its output unchanged.

---

## 9. Verifying a receipt

A conforming verifier MUST:

1. Locate the receipt (§4.1) or read the detached receipt (§4.2).
2. Parse the fields (§4.4). If they are malformed, if a required field is missing or if the version is unsupported, the result is **MALFORMED**.
3. Decode the key from `pubkey` or `cert`, and the signature from `sig`.
4. Rebuild the signing input (§6) and verify the signature (§7). If it fails, the result is **INVALID**: the receipt was forged or modified.
5. Compute the content hash from the covered text (§5), or from the raw file for `content-type: raw`, and compare it with `content-sha256`. If it differs, the result is **ALTERED**: the receipt is genuine but the text has changed since signing, or was copied inexactly.
6. Otherwise the result is **VALID**.

For a VALID receipt, the verifier MUST display:

- the key fingerprint, and the certificate subject if `cert` is present;
- `time`, labelled as the signer's system time;
- `model`, labelled as declared;
- all other fields.

It SHOULD warn if there is text after the last receipt, because that text is not covered.

Whether the key is **trusted** is a separate decision, made by the verifier (§10). A verifier SHOULD present it separately, for example "Signature valid, key 7823…5567, not in your trusted keys".

---

## 10. Trust in keys

AISIG has no central registry and no built-in trust anchors. A valid signature proves only that the holder of that key signed the receipt. The verifier decides who that key belongs to, for example by:

- comparing the fingerprint with keys it already knows (a local list, a colleague, the signer's website);
- validating `cert` against its own trust anchors, such as an organization's PKI;
- applying its organization's policy, for example "only certificates issued by our corporate CA".

Key revocation is handled by the existing PKI, or by the key holder announcing it. It is outside this specification. After a key is reported compromised, receipts made with it cannot be distinguished from forgeries, because `time` is self-declared.

---

## 11. Receipt chains

### 11.1 Countersignatures (review and approval)

A receipt covers everything before it, including earlier receipts. A second party can therefore countersign by appending another receipt, for example a human reviewer with `purpose: review`:

~~~~
<AI output>

```aisig
AISIG: 1
purpose: analysis
...
sig: ...
```

```aisig
AISIG: 1
purpose: review
signer: qa-reviewer-07
...
sig: ...
```
~~~~

The first receipt is created by the AI system and covers the output. The second is created by the reviewer and covers the output plus the first receipt. Each receipt is verified independently against its own covered text. Together they show who signed what, in which order.

### 11.2 Sequences

With `seq` and `prev`, all receipts of one key form a hash chain. Someone who holds several receipts of the chain can see a gap in the numbers, or two receipts that claim the same number. These fields are optional; the reference tools do not create them.

Notes for implementations that use them (informative):

- Two receipts from one key with the same `seq` show that either several writers used the key without coordination, or the key holder signed alternative versions. A verifier cannot tell which. It SHOULD report the fact neutrally, for example "two receipts claim seq 4 from this key", not as tampering.
- Writers that sign in parallel SHOULD either allocate sequence numbers atomically, for example with a lock, or keep separate sequences. A later minor version may add a signed chain identifier for this (Annex E). Until then, separate keys give separate sequences.
- A recipient who sees only one receipt per number cannot detect alternative versions. A countersignature (§11.1) that records the highest `seq` the reviewer has seen for that key would let recipients compare what they saw. This is a candidate extension, not part of version 1.

---

## 12. Security considerations

**What a VALID receipt proves:**

- The content is byte-for-byte what the key holder signed, after normalization.
- The key holder signed it together with the stated fields.
- No one without the private key can create or alter such a receipt.

**What it does not prove:**

- **That an AI produced the content.** The key holder could sign any text. `model` is a declaration.
- **That the time is correct.** `time` comes from the signer's clock. It is as trustworthy as the controls on that clock. In regulated environments, system clocks are synchronized and protected from change by users; outside them, the key holder can set any time.
- **That the content is true or correct.**
- **That unsigned content was not produced by an AI.** Absence of a receipt proves nothing.

**Further considerations:**

- *Multiple versions:* A key holder can sign several alternative outputs and later show only one. Each receipt verifies on its own. `seq` / `prev` (§11.2) reveal this only to someone who holds two receipts that claim the same number, and the reference tools do not create them. Otherwise, detecting withheld versions is the job of the record-keeping system, for example an audit trail that stores every signed output.
- *Key protection:* The security of all receipts depends on the private key. Use non-exportable keys where possible (§7).
- *Copying errors:* Rendered or reformatted text produces ALTERED. This is the expected result whenever bytes changed. It is not a weakness of the signature.
- *Long-term validity:* SHA-256, ECDSA P-256 and RSA-2048 are expected to remain secure for many years, but not forever. Archives with very long retention SHOULD re-protect receipts with newer mechanisms in time, for example archive timestamps (RFC 4998) or a later AISIG version.

---

## 13. Privacy considerations

- AISIG sends nothing anywhere. Receipts exist only where the output is stored or shared.
- A receipt reveals all its fields to anyone who sees the output. Do not put confidential information in `signer`, `purpose` or source names.
- `prompt-sha256` and `source` hashes can be confirmed by anyone who can guess the input. For short or predictable prompts, omit `prompt-sha256` if the prompt is confidential.
- A stable key links all receipts made with it. Use separate keys where linkability is not wanted.

---

## 14. Conformance

- A **signing tool** conforms if it produces receipts according to §4 to §8.
- A **verifier** conforms if it implements §9 and supports both key types of §7.
- Implementations SHOULD pass the test vectors published with this specification (Annex A).

---

## Annex A — Test vector (normative)

**Test key, for testing only, never for real use** (PKCS#8 PEM, EC P-256):

```
-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgqrQzOIu8lSTAv22i
6E8Q5il9lNXBWiglBaoZR7n/Z9GhRANCAASyYcTbMuEWv/BfUvraR9T/h/RjaIH0
wZYD0PRHbpZkyE22ZclWfW/Rpc7IlJHSJxL2mON5j4rJncz2/OEhPiWr
-----END PRIVATE KEY-----
```

Key fingerprint: `7823341fd8c3a4cb3f9cfc53762b73a134378273d97dbcaa9992edc9e61f5567`

**Content after normalization** (two lines, UTF-8, the dash is U+2013, no trailing line feed):

```
The assay result of batch 24-117 is 99.2 % (n = 6).
This is within the specification of 98.0–102.0 %.
```

`content-sha256`: `03a2d104cbf024780daf587e309086e179e608b71c03f1e6e6dae73064944e07`

**Normalization check:** The following input (C-style escapes) MUST normalize to the same content and hash:

```
"\r\n\nThe assay result of batch 24-117 is 99.2 % (n = 6).  \r\nThis is within the specification of 98.0–102.0 %.\t\r\n\r\n\n"
```

**Receipt:** as shown in §4.1. SHA-256 of its signing input: `a8a155ea403334c10563df80a0851945713e869d881a4e3530e147e349a0b9b9`. The receipt MUST verify as VALID. ECDSA signatures are randomized, so a new signature over the same input will differ but MUST also verify.

**Negative tests:**

- changing any character of the content → ALTERED;
- changing any character of a field line other than `sig` → INVALID;
- removing the `AISIG: 1` line → MALFORMED.

---

## Annex B — Reference commands (informative)

Using only OpenSSL and standard POSIX tools. Run with `LC_ALL=C`.

**Create a key (once):**

```sh
openssl ecparam -name prime256v1 -genkey -noout -out aisig.key
openssl ec -in aisig.key -pubout -outform DER | openssl base64 -A    # → pubkey value
```

**Normalize and hash (§5):**

```sh
tr -d '\r' < answer.md | sed 's/[[:blank:]]*$//' | awk 'NF{p=1} p' > norm.tmp
printf '%s' "$(cat norm.tmp)" | openssl dgst -sha256 -r              # → content-sha256
```

`awk` removes leading empty lines; `$(…)` removes trailing ones. A leading BOM must be removed separately if present.

**Sign (§6):**

```sh
printf 'AISIG: 1\ntime: %s\ncontent-sha256: %s\npubkey: %s\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$HASH" "$PUBKEY" > signing-input.txt
openssl dgst -sha256 -sign aisig.key -out sig.der signing-input.txt
openssl base64 -A -in sig.der                                         # → sig value
```

**Verify (§9):**

```sh
printf '%s' "$PUBKEY" | openssl base64 -d -A > pub.der
openssl pkey -pubin -inform DER -in pub.der -out pub.pem
openssl base64 -d -A <<< "$SIG" > sig.der
openssl dgst -sha256 -verify pub.pem -signature sig.der signing-input.txt
```

**Windows PowerShell** can do the same with built-in .NET classes: `SHA256`, `ECDsa` / `RSA`, and certificates from the Windows certificate store or a smart card via `X509Certificate2`. Note that .NET produces ECDSA signatures as raw `r||s` (64 bytes). They MUST be converted to DER before being written to `sig`.

**Reference implementations** in this repository (TrustMeBro):

- `skills/trustmebro/trustmebro.ps1`: Windows, signs with a non-exportable key in the TPM (falls back to the OS key store), and verifies.
- `skills/trustmebro/trustmebro.sh`: Linux, macOS and Git Bash, uses OpenSSL, signs with a key file, and verifies.
- `verify/index.html`: verifies in any browser, offline, with no installation.

---

## Annex C — Mapping to ALCOA+ (informative)

| Principle | How AISIG supports it |
|---|---|
| Attributable | `cert` / `pubkey` (who signed), `signer`, `host`, `keystore`, `model` (declared) |
| Legible | Plain text, readable by humans and machines |
| Contemporaneous | `time` from a controlled system clock, set at the moment of signing |
| Original | `content-sha256` binds the exact output; `source` binds the inputs it relied on |
| Accurate | Any change is detected (ALTERED / INVALID) |
| Complete | Provided by the record-keeping system, for example an audit trail that keeps every signed output. AISIG adds countersignatures that record review; optional `seq` / `prev` (§11.2) can reveal gaps to someone who holds several receipts. |
| Consistent | One format, deterministic normalization, test vectors |
| Enduring / Available | Self-contained, offline-verifiable receipts. **Storage of the output itself remains the responsibility of the record-keeping system.** |

AISIG is a component. Compliance in a regulated environment depends on how it is used: system validation, clock control, key management, archiving and procedures.

---

## Annex D — Relation to C2PA (informative)

AISIG is designed to be carried inside C2PA rather than to compete with it:

- Hash (SHA-256) and preferred signature algorithm (ECDSA P-256 with SHA-256, called ES256 in C2PA) are shared.
- An AISIG receipt can be included in a C2PA manifest as a custom assertion, provisionally labelled `org.aisig.receipt`, with the receipt's field lines as its content.
- A C2PA claim signer can thus attest to an AISIG receipt, adding C2PA's trust model on top of AISIG's self-contained verification.

The exact assertion schema is to be defined against the current C2PA specification in a later draft.

---

## Annex E — Versioning and extensions

- Fields starting with `x-` are extensions. They are signed like any other field. Verifiers MUST ignore extensions they do not understand when determining validity, and SHOULD display them.
- Verifiers MUST also ignore, but display, unknown fields without the `x-` prefix. This allows later minor additions without breaking existing verifiers.
- Changes to normalization, signing input or algorithms require a new version number in the `AISIG` field. Verifiers MUST reject versions they do not implement (MALFORMED).
- Version 1 will not change once it is declared stable.
