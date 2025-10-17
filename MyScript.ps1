param(
    [Parameter(Mandatory=$true)]
    [string]$Chemin
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Find-7Zip {
    $candidates = @(
        "$env:ProgramFiles\7-Zip\7z.exe",
        "$env:ProgramFiles(x86)\7-Zip\7z.exe",
        "7z.exe"  # fallback if in PATH
    )
    foreach ($p in $candidates) {
        if ($p -eq "7z.exe") {
            try {
                $which = (Get-Command 7z.exe -ErrorAction Stop).Source
                if ($which) { return $which }
            } catch { continue }
        } elseif (Test-Path $p) {
            return $p
        }
    }
    return $null
}

try {
    if (-not (Test-Path -LiteralPath $Chemin)) {
        throw "Le chemin spécifié n'existe pas : $Chemin"
    }

    $sevenZip = Find-7Zip
    if (-not $sevenZip) {
        throw "7z.exe introuvable. Installe 7-Zip ou ajoute 7z.exe au PATH."
    }

    # Détermination du nom d'archive et du dossier de destination
    $isDir = (Test-Path -LiteralPath $Chemin -PathType Container)
    $baseName = if ($isDir) { Split-Path -Path $Chemin -Leaf } else { [IO.Path]::GetFileNameWithoutExtension($Chemin) }
    $parentDir = Split-Path -Path $Chemin -Parent
    if ([string]::IsNullOrEmpty($parentDir)) { $parentDir = (Get-Location).Path }

    $archiveName = "$baseName.7z"
    $archivePath = Join-Path -Path $parentDir -ChildPath $archiveName

    # Demander le mot de passe de façon sécurisée
    Write-Host "Veuillez saisir le mot de passe pour l'archive (entrée masquée) :"
    $securePwd = Read-Host -AsSecureString

    # Convert SecureString -> plain (en mémoire) pour passer à 7z
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePwd)
    try {
        $plainPwd = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
    } finally {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }

    if ([string]::IsNullOrEmpty($plainPwd)) {
        throw "Mot de passe vide. Abandon."
    }

    # Construire les arguments 7z
    # - a : add
    # -t7z : format 7z
    # -mx=9 : ultra compression
    # -mhe=on : encrypt file names
    # -pPASSWORD : mot de passe
    # -r : recursive (utile si dossier)
    $quotedArchive = '"' + $archivePath + '"'
    $quotedTarget = '"' + $Chemin + '"'

    $args = @(
        'a'                    # add
        '-t7z'                 # 7z format
        '-mx=9'                # ultra compression
        '-mhe=on'              # chiffrer les noms
        ("-p{0}" -f $plainPwd) # mot de passe (attention exposition en process list possible)
        $quotedArchive
        $quotedTarget
    )

    if ($isDir) {
        # pour dossier, indiquer -r pour récursif
        $args += '-r'
    }

    # Lancer 7z et attendre
    $argString = $args -join ' '
    Write-Host "Exécution de : $sevenZip $argString"
    $proc = Start-Process -FilePath $sevenZip -ArgumentList $argString -NoNewWindow -Wait -PassThru

    if ($proc.ExitCode -eq 0) {
        Write-Host "Archive créée avec succès : $archivePath"
    } else {
        throw "7-Zip a retourné le code d'erreur $($proc.ExitCode)"
    }

} catch {
    Write-Error $_.Exception.Message
} finally {
    # Tenter d'effacer la variable contenant le mot de passe
    try {
        if ($null -ne $plainPwd) {
            $plainPwd = $null
            [GC]::Collect()
            [GC]::WaitForPendingFinalizers()
        }
    } catch { }
}
