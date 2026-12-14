#!/usr/bin/env bash
# TrustMeBro: AISIG reference tool for Linux, macOS and Git Bash. Needs only: bash, openssl, sed, awk, tr.
# Signs AI output with a key file and verifies AISIG receipts. No network access. Spec: SPEC.md
#
#   trustmebro.sh sign   [--chain] [--out <file>] <answer-file> <model> [purpose] [prompt-file]
#   trustmebro.sh verify <file-with-receipt>...
#   trustmebro.sh info
#
#   --chain       add seq/prev so that receipts form a hash chain (SPEC section 11.2)
#   --out <file>  also write the answer followed by its receipt to <file> (must not exist yet)
#
# The private key lives in $AISIG_HOME/key.pem (default ~/.aisig), readable only by the user.
# With --chain, $AISIG_HOME/chain stores the key fingerprint, the last seq and the hash of its
# signing input. Never any content.
set -eo pipefail
export LC_ALL=C

AISIG_HOME="${AISIG_HOME:-$HOME/.aisig}"
KEY="$AISIG_HOME/key.pem"
CHAIN_STATE="$AISIG_HOME/chain"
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
    local chain=0 out="" args=() file model purpose prompt fpr seq=1 prev="" st_fpr st_seq st_sih
    while [ $# -gt 0 ]; do
        case "$1" in
            --chain) chain=1 ;;
            --out)   out="${2:-}"; [ -n "$out" ] || die "--out needs a file name"; shift ;;
            *)       args+=("$1") ;;
        esac
        shift
    done
    file="${args[0]:-}"; model="${args[1]:-}"; purpose="${args[2]:-}"; prompt="${args[3]:-}"
    [ -f "$file" ] && [ -n "$model" ] || die "usage: trustmebro.sh sign [--chain] [--out <file>] <answer-file> <model> [purpose] [prompt-file]"
    [ -z "$out" ] || [ ! -e "$out" ] || die "$out already exists, not overwriting it"
    ensure_key
    if [ "$chain" = 1 ]; then
        fpr=$(openssl pkey -in "$KEY" -pubout -outform DER | sha256)
        if [ -f "$CHAIN_STATE" ] && read -r st_fpr st_seq st_sih < "$CHAIN_STATE" && [ "$st_fpr" = "$fpr" ]; then
            seq=$((st_seq + 1)); prev="$st_sih"
        fi
    fi
    {
        echo "AISIG: 1"
        echo "time: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "signer: $(id -un)"
        echo "host: $(uname -n)"
        echo "model: $model"
        if [ -n "$purpose" ]; then echo "purpose: $purpose"; fi
        if [ -n "$prompt" ]; then echo "prompt-sha256: $(normalize < "$prompt" | sha256)"; fi
        if [ "$chain" = 1 ]; then echo "seq: $seq"; fi
        if [ -n "$prev" ]; then echo "prev: $prev"; fi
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
    if [ "$chain" = 1 ]; then
        echo "$fpr $seq $(sha256 < "$TMP/input")" > "$CHAIN_STATE"
    fi
    cat "$TMP/block"
}

# Checks one receipt. Arguments: number of covered lines; receipt fields are in the global array FIELDS.
check_receipt() {
    local covered="$1" last=$(( ${#FIELDS[@]} - 1 )) l name value pubkey="" cert="" sig="" hash="" txt bits
    SEQ=""; PREV=""; SIH=""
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
            seq) SEQ="$value" ;;
            prev) PREV="$value" ;;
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
    SIH=$(sha256 < "$TMP/signed")
    if [ "$covered" -gt 0 ]; then
        l=$(printf '%s\n' "${LINES_[@]:0:$covered}" | normalize | sha256)
    else
        l=$(printf '' | sha256)
    fi
    if [ "$l" = "$hash" ]; then RESULT=VALID; else RESULT=ALTERED; fi
}

# SPEC section 11.3. Input lines: <fingerprint> <seq> <prev or -> <sha256 of signing input>
check_chains() {
    sort -u "$1" | sort -k1,1 -k2,2n | awk '
        function flush() {
            if (cf != "" && n >= 2) {
                if (status == "") status = (missing != "" ? "INCOMPLETE (missing seq " missing ")" : "COMPLETE (seq " first "-" ls ")")
                print "Chain " substr(cf, 1, 16) ": " status
            }
        }
        {
            if ($1 != cf) { flush(); cf = $1; n = 0; status = ""; missing = "" }
            s = $2 + 0; n++
            if (n == 1) first = s
            else if (s == ls) { if (status == "") status = "BROKEN (seq " s " appears twice)" }
            else if (s == ls + 1) { if ($3 != lh && status == "") status = "BROKEN (prev of seq " s " does not match seq " ls ")" }
            else { for (i = ls + 1; i < s; i++) missing = missing (missing == "" ? "" : ", ") i }
            ls = s; lh = $4
        }
        END { flush() }'
}

cmd_verify() {
    local file line count end i l n=0 nf all_valid=1 re='^(AISIG|[a-z0-9-]+): [^[:space:]]' chains
    [ $# -gt 0 ] || die "usage: trustmebro.sh verify <file-with-receipt>..."
    for file in "$@"; do [ -f "$file" ] || die "no such file: $file"; done
    : > "$TMP/chain"
    for file in "$@"; do
        [ $# -eq 1 ] || echo "File: $file"
        LINES_=()
        while IFS= read -r line || [ -n "$line" ]; do LINES_+=("${line%$'\r'}"); done < "$file"
        count=${#LINES_[@]}; nf=0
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
            n=$((n + 1)); nf=$((nf + 1)); RESULT=""; INFO=""; FPR=""
            check_receipt "$i"
            [ "$RESULT" = VALID ] || all_valid=0
            echo "Receipt $nf (counted from the end): $RESULT"
            [ -z "$FPR" ] || echo "  key fingerprint : $FPR"
            printf '%s' "$INFO" | grep -E '^  (time|signer|host|model|purpose|seq|keystore|certificate) ' || true
            case "$RESULT" in VALID|ALTERED)
                [[ $SEQ =~ ^[1-9][0-9]*$ ]] && echo "$FPR $SEQ ${PREV:--} $SIH" >> "$TMP/chain" ;;
            esac
            count=$i
        done
        if [ "$nf" -eq 0 ]; then
            echo "No AISIG receipt found at the end of the text."
            all_valid=0
        fi
    done
    [ "$n" -gt 0 ] || { echo "Bro forgot the receipt."; exit 2; }
    chains=$(check_chains "$TMP/chain")
    if [ -n "$chains" ]; then
        echo; echo "$chains"
        echo "$chains" | grep -qv ': COMPLETE' && all_valid=0
    fi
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
    verify) shift; cmd_verify "$@" ;;
    info)   cmd_info ;;
    *)      die "usage: trustmebro.sh sign [--chain] [--out <file>] <answer-file> <model> [purpose] [prompt-file] | verify <file>... | info" ;;
esac
