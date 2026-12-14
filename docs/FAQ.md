# FAQ: questions bro gets asked

Short, honest answers. The details are in [SPEC.md](../SPEC.md).

### The `model` field just says whatever the signer wants, right?

Right. `model`, `time`, `signer` and `host` are **declared** by the signing computer, and the verifier labels them that way.
What the receipt does prove: this exact text was signed with this key, and nobody changed it afterwards. TrustMeBro makes
a person accountable for a text. It does not read the AI's mind.

### So I could sign text the AI never wrote?

Yes, and then it's your key on the line. A receipt is a statement made by the key holder: *"this is what my AI produced,
at this time."* That's the same deal as a signature on paper: the pen doesn't check whether you're telling the truth,
but you can't deny later that you signed it.

### Can I fake the time?

You can set your own PC's clock wrong, yes. The receipt records the signing computer's clock. In regulated environments
clocks are controlled and validated anyway. If you need to prove a date to outsiders, you can add an archive timestamp
later. AISIG does not need one to work.

### Can I sign a whole conversation, not just one answer?

Yes. Say "sign the whole chat" or "sign the last 3 answers". The AI copies the messages word for word, both sides, into
one transcript and signs that, usually as a file. It only copies what it still has word for word. If an agent has already
summarized older parts of a long chat, it tells you instead of rebuilding them from memory.

### What if someone just leaves out the awkward answers?

Turn on bro mode ("bro mode on"). Every receipt then carries a running number and the hash of the previous receipt.
Verify all files of a session together, and a missing number shows up as `INCOMPLETE`, a swapped or rewritten answer
as `BROKEN`. The one thing a chain can't see is an answer missing after the last one you were shown, so ask for the
latest number.

### Why no blockchain or timestamp server?

Because it should work offline, cost nothing, need no account and still work in 30 years when some service has shut
down. Everything needed to verify is inside the receipt. SHA-256 and ECDSA come with every OS, every browser and OpenSSL.

### What if I lose my PC or my key?

Your old receipts stay verifiable forever, because the public key is inside each receipt. You just get a new key for new
receipts. Tell people your new fingerprint (`trustmebro.ps1 info` or `trustmebro.sh info`).

### How safe is the key?

On Windows it is created in the TPM (your PC's security chip) and cannot be exported, not even by you. On Linux and macOS
it is a key file readable only by your user account.

### Does a receipt reveal who I am?

By default the receipt contains `signer` (user name) and `host` (computer name). Keep that in mind before you post a
receipt publicly. The key fingerprint identifies the signer anyway.

### Does it work in ChatGPT or Claude on the web?

Not in a useful way. Web chats run scripts in a sandbox on some server, so the receipt would be signed with a throwaway
key. Use an agent that runs on your own computer: Claude Code, Codex CLI, Gemini CLI, Copilot CLI, Cursor and others.

### I copied the answer and now it says "Somebody edited this, bro". But I didn't!

Chat windows sometimes change text when you select and copy the rendered version (bullets, quotes, line breaks). Use the
chat's **copy button**, which copies the raw text. Line endings and trailing spaces don't matter: AISIG normalizes them.

### How is this different from AI watermarking or C2PA?

Watermarks try to guess *statistically* whether a text came from an AI. A receipt proves that one *specific* text was
signed by one specific key, unchanged. C2PA is a rich provenance standard for media files. An AISIG receipt is a tiny
building block for text and can be carried inside C2PA (SPEC.md, Annex D). They complement each other.

### Is it GxP / Part 11 compliant?

It is a component that supports ALCOA+ (attributable, contemporaneous, original, accurate; see SPEC.md, Annex C).
Compliance still depends on your validation, clock control, key management and archiving.

### Why the silly name?

Because you remember it. The receipt itself never says "bro": it is a plain `aisig` block with a sober specification,
fit for an audit trail.
