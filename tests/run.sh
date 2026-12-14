#!/usr/bin/env bash
# Conformance tests: every verifier against test-vectors/expected.txt, then cross-checks
# (receipts signed by one tool must verify with all others).
# Usage: bash tests/run.sh
set -o pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C
OUT=tests/out; rm -rf "$OUT"; mkdir -p "$OUT"
FAILED=0
HAVE_PS=0; command -v powershell >/dev/null 2>&1 && HAVE_PS=1
HAVE_NODE=0; command -v node >/dev/null 2>&1 && HAVE_NODE=1
ps1() { powershell -NoProfile -ExecutionPolicy Bypass -File skills/trustmebro/trustmebro.ps1 "$@"; }
results() { grep -o '^Receipt [0-9]* (counted from the end): [A-Z]*' | sed 's/.*: //' | tr '\n' ' ' | sed 's/ $//'; }
check() {  # name, file, expected
    if [ "$3" = "$4" ]; then echo "ok   $1  $2: $4"; else echo "FAIL $1  $2: got '$4', expected '$3'"; FAILED=1; fi
}

echo "== Test vectors"
while read -r file expected; do
    case "$file" in ''|'#'*) continue ;; esac
    check bash "$file" "$expected" "$(bash skills/trustmebro/trustmebro.sh verify "test-vectors/$file" | results)"
    if [ "$HAVE_PS" = 1 ]; then
        got=$(ps1 verify -File "test-vectors/$file" | tr -d '\r' | results)
        # The PowerShell tool verifies P-256 keys only; RSA receipts are reported as MALFORMED (unsupported key type).
        case "$file" in valid-rsa.md) expected=MALFORMED ;; valid-chain.md) expected="MALFORMED VALID" ;; esac
        check ps1 "$file" "$expected" "$got"
    fi
done < <(sed 's/  */ /g' test-vectors/expected.txt)
[ "$HAVE_NODE" = 1 ] && { node tests/web-core.test.mjs || FAILED=1; }

echo "== Chains"
chain_status() { grep -o '^Chain [0-9a-f]*: [A-Z]*' | sed 's/.*: //' | tr '\n' ' ' | sed 's/ $//'; }
while read -r expected files; do
    case "$expected" in ''|'#'*) continue ;; esac
    set -- $files; paths=(); for f in "$@"; do paths+=("test-vectors/$f"); done
    check bash "$files" "$expected" "$(bash skills/trustmebro/trustmebro.sh verify "${paths[@]}" | chain_status)"
    [ "$HAVE_PS" = 1 ] && check ps1 "$files" "$expected" "$(ps1 verify -File "${paths[@]}" | tr -d '\r' | chain_status)"
    [ "$HAVE_NODE" = 1 ] && check web "$files" "$expected" "$(node tests/web-core.test.mjs "${paths[@]}" | chain_status)"
done < <(sed 's/  */ /g' test-vectors/chains.txt)

echo "== Cross-checks"
# Non-ASCII on purpose: several scripts, emoji, CRLF and trailing spaces in the content, non-ASCII in a field.
printf 'Grüezi! Die Prüfung von Charge 24-117 ergibt 99.2 %%.\r\nDas liegt innerhalb der Spezifikation 98.0–102.0 %%.  \r\n批次合格。 الدفعة مطابقة. Партия соответствует. बैच पास। ✅🧪\r\n' > "$OUT/answer.md"
PURPOSE='Prüfung 検証 تحقق проверка ✅'
AISIG_HOME="$OUT/home" bash skills/trustmebro/trustmebro.sh sign "$OUT/answer.md" test-model "$PURPOSE" > "$OUT/r-bash.txt"
{ cat "$OUT/answer.md"; echo; cat "$OUT/r-bash.txt"; } > "$OUT/signed-bash.md"
check bash "sign(bash)->verify(bash)" VALID "$(bash skills/trustmebro/trustmebro.sh verify "$OUT/signed-bash.md" | results)"
[ "$HAVE_NODE" = 1 ] && check web "sign(bash)->verify(web)" "$OUT/signed-bash.md: VALID" "$(node tests/web-core.test.mjs "$OUT/signed-bash.md")"
# chained signing with --out: two receipts, verified together by every tool
for i in 1 2; do AISIG_HOME="$OUT/home" bash skills/trustmebro/trustmebro.sh sign --chain --out "$OUT/chain-bash-$i.md" "$OUT/answer.md" test-model >/dev/null 2>&1; done
check bash "chain(bash)->verify(bash)" COMPLETE "$(bash skills/trustmebro/trustmebro.sh verify "$OUT"/chain-bash-*.md | chain_status)"
[ "$HAVE_NODE" = 1 ] && check web "chain(bash)->verify(web)" COMPLETE "$(node tests/web-core.test.mjs "$OUT"/chain-bash-*.md | chain_status)"
[ "$HAVE_PS" = 1 ] && check ps1 "chain(bash)->verify(ps1)" COMPLETE "$(ps1 verify -File "$OUT"/chain-bash-*.md | tr -d '\r' | chain_status)"
if [ "$HAVE_PS" = 1 ]; then
    check ps1 "sign(bash)->verify(ps1)" VALID "$(ps1 verify -File "$OUT/signed-bash.md" | tr -d '\r' | results)"
    ps1 sign -File "$OUT/answer.md" -Model test-model -Purpose "$PURPOSE" -KeyName AISIG-selftest | tr -d '\r' > "$OUT/r-ps1.txt"
    { cat "$OUT/answer.md"; echo; cat "$OUT/r-ps1.txt"; } > "$OUT/signed-ps1.md"
    check ps1 "sign(ps1)->verify(ps1)" VALID "$(ps1 verify -File "$OUT/signed-ps1.md" | tr -d '\r' | results)"
    check bash "sign(ps1)->verify(bash)" VALID "$(bash skills/trustmebro/trustmebro.sh verify "$OUT/signed-ps1.md" | results)"
    [ "$HAVE_NODE" = 1 ] && check web "sign(ps1)->verify(web)" "$OUT/signed-ps1.md: VALID" "$(node tests/web-core.test.mjs "$OUT/signed-ps1.md")"
    for i in 1 2; do ps1 sign -File "$OUT/answer.md" -Model test-model -Chain -Out "$OUT/chain-ps1-$i.md" -KeyName AISIG-selftest >/dev/null 2>&1; done
    check ps1 "chain(ps1)->verify(ps1)" COMPLETE "$(ps1 verify -File "$OUT"/chain-ps1-*.md | tr -d '\r' | chain_status)"
    check bash "chain(ps1)->verify(bash)" COMPLETE "$(bash skills/trustmebro/trustmebro.sh verify "$OUT"/chain-ps1-*.md | chain_status)"
    [ "$HAVE_NODE" = 1 ] && check web "chain(ps1)->verify(web)" COMPLETE "$(node tests/web-core.test.mjs "$OUT"/chain-ps1-*.md | chain_status)"
    # remove the temporary test key and its chain state again
    powershell -NoProfile -Command 'Remove-Item -ErrorAction SilentlyContinue "$env:LOCALAPPDATA\AISIG\AISIG-selftest.chain"; foreach ($p in (New-Object System.Security.Cryptography.CngProvider("Microsoft Platform Crypto Provider")), [System.Security.Cryptography.CngProvider]::MicrosoftSoftwareKeyStorageProvider) { if ([System.Security.Cryptography.CngKey]::Exists("AISIG-selftest", $p)) { [System.Security.Cryptography.CngKey]::Open("AISIG-selftest", $p).Delete() } }'
fi

echo
if [ "$FAILED" = 0 ]; then echo "All tests passed."; else echo "Some tests FAILED."; exit 1; fi
