#!/usr/bin/env bash
# TrustMeBro: AISIG reference tool for Linux, macOS and Git Bash. Needs only: bash, openssl, sed, awk, tr.
# Signs AI output with a key file and verifies AISIG receipts. No network access. Spec: SPEC.md
#
#   trustmebro.sh sign   [--out <file>] <answer-file> <model> [purpose] [prompt-file]
#   trustmebro.sh verify <file-with-receipt>
#   trustmebro.sh info
#
# The private key lives in $AISIG_HOME/key.pem (default ~/.aisig), readable only by the user.
set -eo pipefail
export LC_ALL=C

AISIG_HOME="${AISIG_HOME:-$HOME/.aisig}"
KEY="$AISIG_HOME/key.pem"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

die()    { echo "trustmebro: $*" >&2; exit 3; }
sha256() { openssl dgst -sha256 -r | cut -d' ' -f1; }
b64()    { openssl base64 -A; }
unb64()  { openssl base64 -d -A; }
rtrim()  { local s="$1"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }

# SPEC section 5: drop BOM, delete CR, trim trailing spaces/tabs, drop empty lines at start and end, join with LF
normalize() {
    local bom t
    bom=$(printf '\357\273\277')
    t=$(sed "1s/^$bom//" | tr -d '\r' | sed 's/[[:blank:]]*$//' | awk 'NF{p=1} p')
    printf '%s' "$t"
}

ensure_key() {
    [ -f "$KEY" ] && return
    mkdir -p "$AISIG_HOME"
    chmod 700 "$AISIG_HOME" 2>/dev/null || true
    (umask 077; openssl ecparam -name prime256v1 -genkey -noout | openssl pkcs8 -topk8 -nocrypt -out "$KEY")
    echo "trustmebro: created a new signing key $KEY. Show its fingerprint with: trustmebro.sh info" >&2
}

spki_b64() { openssl pkey -in "$KEY" -pubout -outform DER | b64; }

cmd_sign() {
    local out=""
    if [ "${1:-}" = "--out" ]; then out="${2:-}"; shift 2 || true; [ -n "$out" ] || die "--out needs a file name"; fi
    local file="${1:-}" model="${2:-}" purpose="${3:-}" prompt="${4:-}"
    [ -f "$file" ] && [ -n "$model" ] || die "usage: trustmebro.sh sign [--out <file>] <answer-file> <model> [purpose] [prompt-file]"
    if [ -n "$out" ] && [ -e "$out" ]; then die "$out already exists, not overwriting it"; fi
    ensure_key
    {
        echo "AISIG: 1"
        echo "time: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "signer: $(id -un)"
        echo "host: $(uname -n)"
        echo "model: $model"
        if [ -n "$purpose" ]; then echo "purpose: $purpose"; fi
        if [ -n "$prompt" ]; then echo "prompt-sha256: $(normalize < "$prompt" | sha256)"; fi
        echo "content-sha256: $(normalize < "$file" | sha256)"
        echo "keystore: file"
        echo "pubkey: $(spki_b64)"
    } > "$TMP/input"
    openssl dgst -sha256 -sign "$KEY" -out "$TMP/sig" "$TMP/input"
    {
        echo '```aisig'
        cat "$TMP/input"
        echo "sig: $(b64 < "$TMP/sig")"
        echo '```'
    } > "$TMP/block"
    if [ -n "$out" ]; then
        { printf '%s\n\n' "$(cat "$file")"; cat "$TMP/block"; } > "$out"
        echo "trustmebro: wrote $out" >&2
    fi
    cat "$TMP/block"
}

# Checks one receipt. Arguments: number of covered lines; receipt fields are in the global array FIELDS.
check_receipt() {
    local covered="$1" last=$(( ${#FIELDS[@]} - 1 )) l name value pubkey="" cert="" sig="" hash="" txt bits
    [ "${FIELDS[0]}" = "AISIG: 1" ] || { RESULT=MALFORMED; return; }
    [ "${FIELDS[$last]#sig: }" != "${FIELDS[$last]}" ] || { RESULT=MALFORMED; return; }
    : > "$TMP/signed"
    for l in "${FIELDS[@]}"; do
        name="${l%%: *}"; value="${l#*: }"
        case "$name" in
            pubkey) pubkey="$value" ;;
            cert) cert="$value" ;;
            sig) sig="$value" ;;
            content-sha256) hash="$value" ;;
        esac
        [ "$name" = sig ] || printf '%s\n' "$l" >> "$TMP/signed"
        INFO="$INFO$(printf '  %-16s: %s' "$name" "$value")"$'\n'
    done
    [ -n "$hash" ] && [ -n "$sig" ] && [ -n "$pubkey$cert" ] || { RESULT=MALFORMED; return; }
    if [ -n "$cert" ]; then
        printf '%s' "$cert" | unb64 > "$TMP/cert.der" &&
        openssl x509 -inform DER -in "$TMP/cert.der" -pubkey -noout > "$TMP/pub.pem" 2>/dev/null || { RESULT=MALFORMED; return; }
        INFO="$INFO  certificate     : $(openssl x509 -inform DER -in "$TMP/cert.der" -noout -subject -nameopt oneline 2>/dev/null)"$'\n'
    else
        printf '%s' "$pubkey" | unb64 > "$TMP/spki.der" &&
        openssl pkey -pubin -inform DER -in "$TMP/spki.der" -out "$TMP/pub.pem" 2>/dev/null || { RESULT=MALFORMED; return; }
    fi
    FPR=$(openssl pkey -pubin -in "$TMP/pub.pem" -outform DER | sha256)
    txt=$(openssl pkey -pubin -in "$TMP/pub.pem" -text_pub -noout)
    bits=$(printf '%s' "$txt" | sed -n 's/.*Public-Key: (\([0-9]*\) bit).*/\1/p' | head -1)
    if ! printf '%s' "$txt" | grep -q 'prime256v1' && ! { printf '%s' "$txt" | grep -q 'Modulus' && [ "${bits:-0}" -ge 2048 ]; }; then
        RESULT="MALFORMED (unsupported key type)"; return
    fi
    printf '%s' "$sig" | unb64 > "$TMP/sig.der" || { RESULT=MALFORMED; return; }
    if ! openssl dgst -sha256 -verify "$TMP/pub.pem" -signature "$TMP/sig.der" "$TMP/signed" > /dev/null 2>&1; then
        RESULT=INVALID; return
    fi
    if [ "$covered" -gt 0 ]; then
        l=$(printf '%s\n' "${LINES_[@]:0:$covered}" | normalize | sha256)
    else
        l=$(printf '' | sha256)
    fi
    if [ "$l" = "$hash" ]; then RESULT=VALID; else RESULT=ALTERED; fi
}

cmd_verify() {
    local file="$1" line count end i l n=0 all_valid=1 re='^(AISIG|[a-z0-9-]+): [^[:space:]]'
    [ -f "$file" ] || die "usage: trustmebro.sh verify <file-with-receipt>"
    LINES_=()
    while IFS= read -r line || [ -n "$line" ]; do LINES_+=("${line%$'\r'}"); done < "$file"
    count=${#LINES_[@]}
    while :; do
        end=$((count - 1))
        while [ "$end" -ge 0 ] && [ -z "$(rtrim "${LINES_[$end]}")" ]; do end=$((end - 1)); done
        [ "$end" -ge 1 ] && [ "$(rtrim "${LINES_[$end]}")" = '```' ] || break
        FIELDS=(); i=$((end - 1))
        while [ "$i" -ge 0 ]; do
            l=$(rtrim "${LINES_[$i]}")
            [ "$l" = '```aisig' ] && break
            [[ $l =~ $re ]] || { i=-1; break; }
            FIELDS=("$l" ${FIELDS[@]+"${FIELDS[@]}"}); i=$((i - 1))
        done
        [ "$i" -ge 0 ] && [ "${#FIELDS[@]}" -gt 0 ] || break
        n=$((n + 1)); RESULT=""; INFO=""; FPR=""
        check_receipt "$i"
        [ "$RESULT" = VALID ] || all_valid=0
        echo "Receipt $n (counted from the end): $RESULT"
        [ -z "$FPR" ] || echo "  key fingerprint : $FPR"
        printf '%s' "$INFO" | grep -E '^  (time|signer|host|model|purpose|keystore|certificate) ' || true
        count=$i
    done
    [ "$n" -gt 0 ] || { echo "No AISIG receipt found at the end of the text."; echo "Bro forgot the receipt."; exit 2; }
    echo
    if [ "$all_valid" = 1 ]; then echo "Verdict: legit, bro."; else echo "Verdict: something is off, bro. See above."; fi
    echo
    echo "Notes: time, signer, host and model are declared by the signing PC. VALID means the text is"
    echo "unchanged and was signed with the key above. Whether you trust that key is your decision."
    echo "Independent check without this tool: https://kimbo128.github.io/trustmebro/ or the OpenSSL commands in SPEC.md, Annex B."
    [ "$all_valid" = 1 ] || exit 1
}

cmd_info() {
    ensure_key
    echo "key file        : $KEY"
    echo "key store       : file"
    echo "key fingerprint : $(openssl pkey -in "$KEY" -pubout -outform DER | sha256)"
    echo "pubkey          : $(spki_b64)"
}

case "${1:-}" in
    sign)   shift; cmd_sign "$@" ;;
    verify) cmd_verify "${2:-}" ;;
    info)   cmd_info ;;
    *)      die "usage: trustmebro.sh sign [--out <file>] <answer-file> <model> [purpose] [prompt-file] | verify <file> | info" ;;
esac
