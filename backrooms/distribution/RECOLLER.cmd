@echo off
rem Univers Backrooms : recolle les 70 morceaux, vérifie, décompresse et lance le jeu.
title Univers Backrooms - assemblage
powershell -NoProfile -ExecutionPolicy Bypass -Command "$env:UB_SELF='%~f0'; $t=[IO.File]::ReadAllText($env:UB_SELF); iex ($t.Substring($t.LastIndexOf('#'+'PS'+'#')+4))"
echo.
pause
exit /b
#PS#
$ErrorActionPreference = 'Stop'
$Name   = 'Univers-Backrooms-Windows.zip'
$Count  = 70
$Size   = 7000000
$Last   = 140737
$Sha    = 'BA9F80D11313D586526DE5D29416E59FA275227B14DDFDA75CD9E2540F113239'
$here   = Split-Path -Parent $env:UB_SELF
$dl     = Join-Path $env:USERPROFILE 'Downloads'
$zip    = Join-Path $here $Name
$exeRel = 'Univers-Backrooms\Univers Backrooms.exe'
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }
function Want($i) { if ($i -eq $Count) { $Last } else { $Size } }
function Lancer {
    $exe = Join-Path $here $exeRel
    Say "Lancement du jeu : $exe" Green
    Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe)
}

try {
    Say '=== Univers Backrooms : assemblage ===' Cyan
    if (Test-Path -LiteralPath (Join-Path $here $exeRel)) {
        Say 'Le jeu est déjà décompressé ici.' Green
        Lancer; return
    }

    $ok = $false
    if ((Test-Path -LiteralPath $zip) -and ((Get-Item -LiteralPath $zip).Length -eq (($Count - 1) * $Size + $Last))) {
        Say 'Archive déjà présente, vérification...'
        $ok = ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -eq $Sha)
    }

    if (-not $ok) {
        # 1) Morceaux posés en fichiers (dossier du script, puis Téléchargements).
        $parts = @{}
        $roots = @($here, $dl) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
        foreach ($r in $roots) {
            Say "Recherche des morceaux dans $r ..."
            Get-ChildItem -LiteralPath $r -Recurse -File -ErrorAction SilentlyContinue |
                ForEach-Object {
                    if ($_.Name -notmatch '^Univers-Backrooms-Windows\.zip\.(\d{3})$') { return }
                    $i = [int]$Matches[1]
                    if ($i -ge 1 -and $i -le $Count -and -not $parts.ContainsKey($i) -and $_.Length -eq (Want $i)) {
                        $parts[$i] = $_.FullName
                    }
                }
            if ($parts.Count -eq $Count) { break }
        }

        # 2) Morceaux encore dans les .zip créés par Google Drive (« Télécharger le dossier »).
        if ($parts.Count -lt $Count) {
            $tmp = Join-Path $here 'morceaux'
            foreach ($r in $roots) {
                Get-ChildItem -LiteralPath $r -Recurse -File -Filter '*.zip' -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -ne $Name } | ForEach-Object {
                        try { $za = [IO.Compression.ZipFile]::OpenRead($_.FullName) } catch { return }
                        try {
                            foreach ($e in $za.Entries) {
                                if ($e.Name -match '^Univers-Backrooms-Windows\.zip\.(\d{3})$') {
                                    $i = [int]$Matches[1]
                                    if ($i -ge 1 -and $i -le $Count -and -not $parts.ContainsKey($i) -and $e.Length -eq (Want $i)) {
                                        if (-not (Test-Path -LiteralPath $tmp)) { New-Item -ItemType Directory -Path $tmp | Out-Null }
                                        $dst = Join-Path $tmp $e.Name
                                        Say "Extraction de $($e.Name) depuis $($_.Name)"
                                        [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dst, $true)
                                        $parts[$i] = $dst
                                    }
                                }
                            }
                        } finally { $za.Dispose() }
                    }
            }
        }

        $missing = @(1..$Count | Where-Object { -not $parts.ContainsKey($_) })
        if ($missing.Count -gt 0) {
            Say ("Il manque {0} morceau(x) : {1}" -f $missing.Count, (($missing | ForEach-Object { '{0:D3}' -f $_ }) -join ', ')) Red
            Say 'Retélécharge-les depuis le dossier Drive, mets-les à côté de ce fichier, puis relance-le.' Yellow
            return
        }
        Say "Les $Count morceaux sont là. Assemblage..." Green

        $out = [IO.File]::Create($zip)
        try {
            for ($i = 1; $i -le $Count; $i++) {
                Write-Progress -Activity 'Assemblage' -Status ('Morceau {0:D3}/{1}' -f $i, $Count) -PercentComplete ($i * 100 / $Count)
                $in = [IO.File]::OpenRead($parts[$i])
                try { $in.CopyTo($out) } finally { $in.Dispose() }
            }
        } finally { $out.Dispose() }
        Write-Progress -Activity 'Assemblage' -Completed

        Say 'Vérification de l''empreinte SHA-256...'
        $h = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
        if ($h -ne $Sha) {
            Say "Empreinte incorrecte ($h) : un morceau est abîmé. Retélécharge le dossier." Red
            Remove-Item -LiteralPath $zip -Force
            return
        }
        Say 'Archive intacte.' Green
        $tmp = Join-Path $here 'morceaux'
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    }

    Say "Décompression dans $here ..."
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $here)
    Say 'Terminé. Le jeu est dans le dossier Univers-Backrooms.' Green
    Say "(Tu peux supprimer $Name et les morceaux .001 à .070.)"
    Lancer
} catch {
    Say ("Erreur : " + $_.Exception.Message) Red
}
