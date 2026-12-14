# Test vectors

Conformance vectors for AISIG. `expected.txt` lists the result every verifier must report for each file.

**The `*.pem` files are private keys published on purpose, for testing only.** They let anyone reproduce the vectors (see SPEC.md, Annex A). Never use them to sign anything real. Receipts signed with these keys prove nothing about who signed them.

`chain-*.md` form one chain (seq 1 to 3, plus a forged seq 2). `chains.txt` lists file sets and the chain status every
verifier must report for them when they are verified together (SPEC.md, §11.3).

`transcript.md` is a signed transcript of several messages (skill mode A+). Its last copied message ends with a receipt
of its own, followed by the closing line, so verifiers must report exactly one receipt.
