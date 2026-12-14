#Requires -Version 5.1
<#
.SYNOPSIS
  TrustMeBro: AISIG reference tool for Windows. Signs AI output with a key that is bound to
  this Windows user on this PC (TPM if available), and verifies AISIG receipts.
  No network access. Specification: SPEC.md

.EXAMPLE
  .\trustmebro.ps1 sign   -File answer.md -Model claude-opus-5-5 [-Chain] [-Out signed.md]
  .\trustmebro.ps1 verify -File answer-with-receipt.md [more files ...]
  .\trustmebro.ps1 info

  -Chain  adds seq/prev so that receipts form a hash chain (SPEC section 11.2). The state file
          %LOCALAPPDATA%\AISIG\<key name>.chain stores the key fingerprint, the last seq and the
          hash of its signing input. Never any content.
  -Out    also writes the answer followed by its receipt to this file (must not exist yet).
#>
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('sign', 'verify', 'info')]
    [string]$Command,
    [string]$File,
    [string]$Model,
    [string]$Purpose,
    [string]$PromptFile,
    [switch]$Chain,
    [string]$Out,
    [string]$KeyName = "AISIG-$env:USERNAME",
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$MoreFiles
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$Utf8 = New-Object System.Text.UTF8Encoding($false)
# Receipts are signed as UTF-8, so they must also be written as UTF-8 (not in the console code page).
[Console]::OutputEncoding = $Utf8
$OutputEncoding = $Utf8
$Unsupported = 'MALFORMED (unsupported key type: this tool verifies P-256 keys; use trustmebro.sh or https://kimbo128.github.io/trustmebro/ for RSA keys and certificates)'
$Crypto = 'System.Security.Cryptography'
$TpmProvider = New-Object "$Crypto.CngProvider"('Microsoft Platform Crypto Provider')
$SwProvider = [System.Security.Cryptography.CngProvider]::MicrosoftSoftwareKeyStorageProvider
# DER prefix of a P-256 SubjectPublicKeyInfo, followed by 04 || X || Y
$SpkiPrefix = [byte[]](0x30,0x59,0x30,0x13,0x06,0x07,0x2a,0x86,0x48,0xce,0x3d,0x02,0x01,0x06,0x08,0x2a,0x86,0x48,0xce,0x3d,0x03,0x01,0x07,0x03,0x42,0x00,0x04)

# ---------- helpers ----------

function Get-Hex([byte[]]$Bytes) { -join ($Bytes | ForEach-Object { $_.ToString('x2') }) }

function Get-Sha256([byte[]]$Bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return , $sha.ComputeHash($Bytes) } finally { $sha.Dispose() }
}

# SPEC section 5: delete CR, trim trailing spaces/tabs, drop empty lines at start and end, join with LF
function Get-NormalizedText([string]$Text) {
    if ($Text.Length -gt 0 -and $Text[0] -eq [char]0xFEFF) { $Text = $Text.Substring(1) }
    $lines = @($Text.Replace("`r", '').Split("`n") | ForEach-Object { $_.TrimEnd([char[]]@(' ', "`t")) })
    $start = 0; while ($start -lt $lines.Count -and $lines[$start] -eq '') { $start++ }
    $end = $lines.Count - 1; while ($end -ge $start -and $lines[$end] -eq '') { $end-- }
    if ($end -lt $start) { return '' }
    return ($lines[$start..$end] -join "`n")
}

function Get-TextHash([string]$Text) { Get-Hex (Get-Sha256 $Utf8.GetBytes((Get-NormalizedText $Text))) }

function Read-Utf8File([string]$Path) { [System.IO.File]::ReadAllText((Resolve-Path $Path), $Utf8) }

# ---------- key handling ----------

function Get-SigningKey {
    foreach ($prov in @($TpmProvider, $SwProvider)) {
        if ([System.Security.Cryptography.CngKey]::Exists($KeyName, $prov)) {
            return @{ Key = [System.Security.Cryptography.CngKey]::Open($KeyName, $prov); Store = $(if ($prov -eq $TpmProvider) { 'tpm' } else { 'os' }) }
        }
    }
    foreach ($prov in @($TpmProvider, $SwProvider)) {
        try {
            $p = New-Object System.Security.Cryptography.CngKeyCreationParameters
            $p.Provider = $prov
            $p.ExportPolicy = [System.Security.Cryptography.CngExportPolicies]::None   # private key never leaves
            $p.KeyUsage = [System.Security.Cryptography.CngKeyUsages]::Signing
            $k = [System.Security.Cryptography.CngKey]::Create([System.Security.Cryptography.CngAlgorithm]::ECDsaP256, $KeyName, $p)
            $store = $(if ($prov -eq $TpmProvider) { 'tpm' } else { 'os' })
            [Console]::Error.WriteLine("trustmebro: created a new signing key '$KeyName' (key store: $store). Show its fingerprint with: trustmebro.ps1 info")
            return @{ Key = $k; Store = $store }
        } catch { if ($prov -eq $SwProvider) { throw } }
    }
}

function Get-Spki($CngKey) {
    $blob = $CngKey.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)   # 8-byte header, X, Y
    return , [byte[]]($SpkiPrefix + $blob[8..71])
}

function ConvertTo-DerInteger([byte[]]$Bytes) {
    $i = 0; while ($i -lt $Bytes.Count - 1 -and $Bytes[$i] -eq 0) { $i++ }
    $v = [byte[]]$Bytes[$i..($Bytes.Count - 1)]
    if ($v[0] -ge 0x80) { $v = [byte[]](@(0) + $v) }
    return , [byte[]](@(0x02, $v.Count) + $v)
}

# .NET returns r||s (64 bytes); SPEC section 7 requires DER Ecdsa-Sig-Value
function ConvertTo-DerSignature([byte[]]$Raw) {
    $body = [byte[]]((ConvertTo-DerInteger $Raw[0..31]) + (ConvertTo-DerInteger $Raw[32..63]))
    return , [byte[]](@(0x30, $body.Count) + $body)
}

function ConvertFrom-DerSignature([byte[]]$Der) {
    if ($Der[0] -ne 0x30 -or $Der[2] -ne 0x02) { throw 'bad signature encoding' }
    $out = New-Object byte[] 64
    $pos = 2
    foreach ($half in 0, 1) {
        if ($Der[$pos] -ne 0x02) { throw 'bad signature encoding' }
        $len = $Der[$pos + 1]
        $v = [byte[]]$Der[($pos + 2)..($pos + 1 + $len)]
        $j = 0; while ($j -lt $v.Count - 1 -and $v[$j] -eq 0) { $j++ }
        $v = [byte[]]$v[$j..($v.Count - 1)]
        if ($v.Count -gt 32) { throw 'bad signature encoding' }
        [Array]::Copy($v, 0, $out, $half * 32 + (32 - $v.Count), $v.Count)
        $pos += 2 + $len
    }
    return , $out
}

# ---------- commands ----------

function Invoke-Sign {
    if (-not $File) { throw 'sign needs -File <answer file>' }
    if (-not $Model) { throw 'sign needs -Model <model id>' }
    if ($MoreFiles) { throw "unexpected arguments: $MoreFiles" }
    $outPath = $null
    if ($Out) {
        $outPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
        if (Test-Path -LiteralPath $outPath) { throw "$Out already exists, not overwriting it" }
    }
    $text = Read-Utf8File $File
    $k = Get-SigningKey
    $spki = Get-Spki $k.Key
    $fpr = Get-Hex (Get-Sha256 $spki)
    $seq = 1; $prev = $null
    $state = Join-Path $env:LOCALAPPDATA "AISIG\$KeyName.chain"
    if ($Chain -and (Test-Path -LiteralPath $state)) {
        $parts = @(([System.IO.File]::ReadAllText($state)).Trim() -split ' ')
        if ($parts.Count -eq 3 -and $parts[0] -eq $fpr) { $seq = [int64]$parts[1] + 1; $prev = $parts[2] }
    }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('AISIG: 1')
    $lines.Add('time: ' + [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))
    $lines.Add("signer: $env:USERDOMAIN\$env:USERNAME")
    $lines.Add("host: $env:COMPUTERNAME")
    $lines.Add("model: $Model")
    if ($Purpose) { $lines.Add("purpose: $Purpose") }
    if ($PromptFile) { $lines.Add('prompt-sha256: ' + (Get-TextHash (Read-Utf8File $PromptFile))) }
    if ($Chain) { $lines.Add("seq: $seq") }
    if ($prev) { $lines.Add("prev: $prev") }
    $lines.Add('content-sha256: ' + (Get-TextHash $text))
    $lines.Add('keystore: ' + $k.Store)
    $lines.Add('pubkey: ' + [Convert]::ToBase64String($spki))
    $data = $Utf8.GetBytes((($lines | ForEach-Object { "$_`n" }) -join ''))
    $ecdsa = New-Object System.Security.Cryptography.ECDsaCng($k.Key)
    $raw = $ecdsa.SignData($data, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $lines.Add('sig: ' + [Convert]::ToBase64String((ConvertTo-DerSignature $raw)))
    $block = @('```aisig') + $lines + @('```')
    if ($outPath) {
        [System.IO.File]::WriteAllText($outPath, $text.TrimEnd("`r", "`n") + "`n`n" + ($block -join "`n") + "`n", $Utf8)
        [Console]::Error.WriteLine("trustmebro: wrote $Out")
    }
    if ($Chain) {
        [void](New-Item -ItemType Directory -Force -Path (Split-Path $state))
        [System.IO.File]::WriteAllText($state, "$fpr $seq $(Get-Hex (Get-Sha256 $data))`n")
    }
    $block
}

function Find-Receipt([string[]]$Lines) {
    $end = $Lines.Count - 1
    while ($end -ge 0 -and $Lines[$end].TrimEnd() -eq '') { $end-- }
    if ($end -lt 1 -or $Lines[$end].TrimEnd() -ne '```') { return $null }
    $i = $end - 1
    $fields = New-Object System.Collections.Generic.List[string]
    while ($i -ge 0) {
        $l = $Lines[$i].TrimEnd()
        if ($l -eq '```aisig') { break }
        if ($l -notmatch '^(AISIG|[a-z0-9-]+): \S') { return $null }
        $fields.Insert(0, $l); $i--
    }
    if ($i -lt 0 -or $fields.Count -eq 0) { return $null }
    [string[]]$before = @()
    if ($i -gt 0) { $before = $Lines[0..($i - 1)] }
    return @{ Fields = $fields; Before = $before }
}

function Test-Receipt($Receipt) {
    $f = $Receipt.Fields
    $map = @{}
    foreach ($l in $f) { $n, $v = $l -split ': ', 2; if ($n -ne 'source') { $map[$n] = $v } }
    if ($f[0] -ne 'AISIG: 1' -or $f[$f.Count - 1] -notlike 'sig: *' -or -not $map['time'] -or -not $map['content-sha256'] -or -not ($map['pubkey'] -or $map['cert'])) {
        return @{ Result = 'MALFORMED'; Map = $map }
    }
    if (-not $map['pubkey']) { return @{ Result = $Unsupported; Map = $map } }
    try {
        $spki = [Convert]::FromBase64String($map['pubkey'])
        $fpr = Get-Hex (Get-Sha256 $spki)
        if ($spki.Count -ne 91 -or ((Get-Hex $spki[0..26]) -ne (Get-Hex $SpkiPrefix))) {
            return @{ Result = $Unsupported; Map = $map; Fingerprint = $fpr }
        }
        $blob = [byte[]](@(0x45, 0x43, 0x53, 0x31, 0x20, 0, 0, 0) + $spki[27..90])   # BCRYPT_ECDSA_PUBLIC_P256_MAGIC
        $pub = [System.Security.Cryptography.CngKey]::Import($blob, [System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)
        $ecdsa = New-Object System.Security.Cryptography.ECDsaCng($pub)
        $signed = $Utf8.GetBytes((($f[0..($f.Count - 2)] | ForEach-Object { "$_`n" }) -join ''))
        $raw = ConvertFrom-DerSignature ([Convert]::FromBase64String($map['sig']))
        $ok = $ecdsa.VerifyData($signed, $raw, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    } catch {
        return @{ Result = 'MALFORMED'; Map = $map }
    }
    if (-not $ok) {
        return @{ Result = 'INVALID'; Map = $map; Fingerprint = $fpr }
    }
    $hash = Get-TextHash ($Receipt.Before -join "`n")
    $result = $(if ($hash -eq $map['content-sha256']) { 'VALID' } else { 'ALTERED' })
    return @{ Result = $result; Map = $map; Fingerprint = $fpr; Sih = (Get-Hex (Get-Sha256 $signed)) }
}

# SPEC section 11.3
function Get-ChainStatus($Entries) {
    $seen = @{}
    $unique = @($Entries | Where-Object { $key = "$($_.Fpr) $($_.Seq) $($_.Prev) $($_.Sih)"; if ($seen[$key]) { $false } else { $seen[$key] = $true; $true } })
    foreach ($g in @($unique | Group-Object Fpr | Sort-Object Name)) {
        if ($g.Count -lt 2) { continue }
        $items = @($g.Group | Sort-Object { [int64]$_.Seq })
        $status = ''; $missing = New-Object System.Collections.Generic.List[string]
        for ($i = 1; $i -lt $items.Count; $i++) {
            $a = [int64]$items[$i - 1].Seq; $b = [int64]$items[$i].Seq
            if ($b -eq $a) { if (-not $status) { $status = "BROKEN (seq $b appears twice)" } }
            elseif ($b -eq $a + 1) { if ($items[$i].Prev -ne $items[$i - 1].Sih -and -not $status) { $status = "BROKEN (prev of seq $b does not match seq $a)" } }
            else { for ($m = $a + 1; $m -lt $b; $m++) { $missing.Add([string]$m) } }
        }
        if (-not $status) {
            $status = $(if ($missing.Count) { "INCOMPLETE (missing seq $($missing -join ', '))" } else { "COMPLETE (seq $($items[0].Seq)-$($items[-1].Seq))" })
        }
        "Chain $($g.Name.Substring(0, 16)): $status"
    }
}

function Invoke-Verify {
    if (-not $File) { throw 'verify needs -File <text with receipt> [more files]' }
    $files = @($File) + @($MoreFiles | Where-Object { $_ })
    $n = 0
    $allValid = $true
    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($path in $files) {
        if ($files.Count -gt 1) { "File: $path" }
        $lines = (Read-Utf8File $path).Replace("`r", '').Split("`n")
        $nf = 0
        while ($true) {
            $r = Find-Receipt $lines
            if (-not $r) { break }
            $n++; $nf++
            $t = Test-Receipt $r
            if ($t.Result -ne 'VALID') { $allValid = $false }
            "Receipt $nf (counted from the end): $($t.Result)"
            if ($t.Contains('Fingerprint')) { "  key fingerprint : $($t.Fingerprint)" }
            foreach ($k in 'time', 'signer', 'host', 'model', 'purpose', 'seq', 'keystore') {
                if ($t.Map.Contains($k)) { '  {0,-16}: {1}' -f $k, $t.Map[$k] }
            }
            if ($t.Contains('Sih') -and $t.Map.Contains('seq') -and $t.Map['seq'] -match '^[1-9][0-9]*$') {
                $entries.Add([pscustomobject]@{ Fpr = $t.Fingerprint; Seq = $t.Map['seq']; Prev = $(if ($t.Map.Contains('prev')) { $t.Map['prev'] } else { '-' }); Sih = $t.Sih })
            }
            $lines = $r.Before
        }
        if ($nf -eq 0) { 'No AISIG receipt found at the end of the text.'; $allValid = $false }
    }
    if ($n -eq 0) { 'Bro forgot the receipt.'; exit 2 }
    $chains = @(Get-ChainStatus $entries)
    if ($chains.Count) {
        ''
        $chains
        if (@($chains | Where-Object { $_ -notmatch ': COMPLETE' }).Count) { $allValid = $false }
    }
    ''
    if ($allValid) { 'Verdict: legit, bro.' } else { 'Verdict: something is off, bro. See above.' }
    ''
    'Notes: time, signer, host and model are declared by the signing PC. VALID means the text is'
    'unchanged and was signed with the key above. Whether you trust that key is your decision.'
    'Independent check without this tool: https://kimbo128.github.io/trustmebro/ or the OpenSSL commands in SPEC.md, Annex B.'
    if (-not $allValid) { exit 1 }
}

function Invoke-Info {
    $k = Get-SigningKey
    "key name        : $KeyName"
    "key store       : $($k.Store)"
    "key fingerprint : $(Get-Hex (Get-Sha256 (Get-Spki $k.Key)))"
    "pubkey          : $([Convert]::ToBase64String((Get-Spki $k.Key)))"
}

switch ($Command) {
    'sign'   { Invoke-Sign }
    'verify' { Invoke-Verify }
    'info'   { Invoke-Info }
}
