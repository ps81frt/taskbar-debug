# ============================================================
# SCRIPT : DIAGNOSTIC COMPLET DE LA BARRE DES TÂCHES (W11)
# ============================================================

<#
.SYNOPSIS
    Analyse la configuration de la barre des tâches Windows 11.
.DESCRIPTION
    Exporte les clés de registre, analyse la position, détecte les logiciels suspects.
.OUTPUTS
    Rapport texte sur le bureau + résumé dans la console.
#>

[CmdletBinding()]
param()

$output = "$env:USERPROFILE\Desktop\Taskbar_Registry_Report.txt"
if (Test-Path $output) { Remove-Item $output }

# ============================================================
# FONCTIONS
# ============================================================

function Write-Report {
    param($Text)
    $Text | Out-File -FilePath $output -Append
}

function Write-Section {
    param($Title)
    "=" * 60 | Out-File -FilePath $output -Append
    ">>> $Title" | Out-File -FilePath $output -Append
    "=" * 60 | Out-File -FilePath $output -Append
}

function Read-RegistryKey {
    param($Path)
    try {
        $items = Get-ItemProperty -Path $Path -ErrorAction Stop
        $items.PSObject.Properties | ForEach-Object {
            $name = $_.Name
            $value = $_.Value
            if ($value -is [byte[]]) {
                $hex = ($value | ForEach-Object { $_.ToString("X2") }) -join " "
                "$name = [Binaire] $hex" | Out-File -FilePath $output -Append
            } else {
                "$name = $value" | Out-File -FilePath $output -Append
            }
        }
    } catch {
        "ERREUR : $($_.Exception.Message)" | Out-File -FilePath $output -Append
    }
}

function Get-TaskbarPosition {
    param($Bytes)
    try {
        if ($Bytes -is [byte[]] -and $Bytes.Length -gt 12) {
            # Windows 11 : l'octet de position est à l'index 12 (13ème octet)
            $pos = $Bytes[12]
            switch ($pos) {
                0  { return @{Value=$pos; Label="GAUCHE"; Status="anormal"} }
                1  { return @{Value=$pos; Label="HAUT"; Status="anormal"} }
                2  { return @{Value=$pos; Label="DROITE"; Status="anormal"} }
                3  { return @{Value=$pos; Label="BAS"; Status="normal"} }
                default { return @{Value=$pos; Label="INCONNUE"; Status="anormal"} }
            }
        }
    } catch {
        Write-Warning "Erreur lecture position : $($_.Exception.Message)"
    }
    return $null
}

# ============================================================
# EXPORT DES DONNÉES BRUTES
# ============================================================

"RAPPORT D'ANALYSE DE LA BARRE DES TÂCHES" | Out-File -FilePath $output
"Date : $(Get-Date)" | Out-File -FilePath $output -Append
"Utilisateur : $env:USERNAME" | Out-File -FilePath $output -Append
"Machine : $env:COMPUTERNAME" | Out-File -FilePath $output -Append
"" | Out-File -FilePath $output -Append

Write-Section "1. POSITION DE LA BARRE (StuckRects3)"
$regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StuckRects3"
Read-RegistryKey -Path $regPath

Write-Section "2. PARAMÈTRES AVANCÉS (Advanced)"
$regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
Read-RegistryKey -Path $regPath

Write-Section "3. CONFIGURATION DU BUREAU (Desktop)"
$regPath = "HKCU:\Control Panel\Desktop"
Read-RegistryKey -Path $regPath

Write-Section "4. ICÔNES ÉPINGLÉES (Taskband)"
$regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband"
Read-RegistryKey -Path $regPath

Write-Section "5. POLITIQUES ET RESTRICTIONS"
$regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer"
Read-RegistryKey -Path $regPath

Write-Section "6. CONFIGURATION GLOBALE (HKLM)"
$regPath = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer"
Read-RegistryKey -Path $regPath

# ============================================================
# ANALYSE INTELLIGENTE
# ============================================================

# --- Lire les données pour l'analyse ---
try {
    $stuckRects = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StuckRects3" -ErrorAction Stop
    $settingsBytes = $stuckRects.Settings
} catch {
    $settingsBytes = $null
    Write-Warning "Impossible de lire StuckRects3"
}

try {
    $advanced = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -ErrorAction Stop
} catch {
    $advanced = $null
    Write-Warning "Impossible de lire Advanced"
}

# --- Analyse ---
$issues = [System.Collections.ArrayList]::new()
$warnings = [System.Collections.ArrayList]::new()
$foundApps = [System.Collections.ArrayList]::new()

# 1. ANALYSE POSITION
if ($settingsBytes) {
    $posInfo = Get-TaskbarPosition -Bytes $settingsBytes
    if ($posInfo) {
        $posStatus = $posInfo.Status
        $posLabel = $posInfo.Label
        $posValue = $posInfo.Value
    } else {
        $posStatus = "anormal"
        $posLabel = "NON DÉTECTÉE"
        $posValue = "?"
    }
} else {
    $posStatus = "anormal"
    $posLabel = "NON DÉTECTÉE"
    $posValue = "?"
}

# 2. ANALYSE LOGICIELS
$processes = Get-Process -ErrorAction SilentlyContinue
$conflicts = @("nvidia", "GameBar", "IntelGraphics", "ExplorerPatcher", "StartAllBack", "DisplayFusion", "PowerToys", "OBS", "ShareX")
foreach ($p in $conflicts) {
    if ($processes | Where-Object { $_.Name -like "*$p*" }) {
        [void]$foundApps.Add($p)
    }
}

# 3. ANALYSE SERVICES
$services = Get-Service -ErrorAction SilentlyContinue
$foundServices = [System.Collections.ArrayList]::new()
if ($services | Where-Object { $_.Name -like "*NvContainer*" -and $_.Status -eq "Running" }) { [void]$foundServices.Add("NVIDIA") }
if ($services | Where-Object { $_.Name -like "*XblAuth*" -and $_.Status -eq "Running" }) { [void]$foundServices.Add("Xbox") }

# 4. ANALYSE PARAMÈTRES AVANCÉS
if ($advanced) {
    if ($advanced.TaskbarAnimations -eq 0) { [void]$warnings.Add("Animations désactivées") }
    if ($advanced.TaskbarAutoHideInTabletMode -eq 1) { [void]$warnings.Add("Masquage auto activé en tablette") }
    if ($advanced.DisablePreviewDesktop -eq 1) { [void]$warnings.Add("Aperçu du bureau désactivé") }
}

# ============================================================
# RÉSUMÉ DANS LE FICHIER
# ============================================================

"`n" + "=" * 60 | Out-File -FilePath $output -Append
"ANALYSE ET RÉSUMÉ" | Out-File -FilePath $output -Append
"=" * 60 | Out-File -FilePath $output -Append
"" | Out-File -FilePath $output -Append

# Position
if ($posStatus -eq "normal") {
    "✅ POSITION : normale (en bas) [valeur: $posValue]" | Out-File -FilePath $output -Append
} else {
    "⚠ POSITION : $posLabel (anormale) [valeur: $posValue]" | Out-File -FilePath $output -Append
    [void]$issues.Add("Position anormale : $posLabel")
}

# Logiciels
if ($foundApps.Count -gt 0) {
    "⚠ LOGICIELS TIERS : $($foundApps -join ', ')" | Out-File -FilePath $output -Append
    [void]$warnings.Add("Logiciels tiers : $($foundApps -join ', ')")
} else {
    "✅ Aucun logiciel tiers suspect" | Out-File -FilePath $output -Append
}

# Services
if ($foundServices.Count -gt 0) {
    "⚠ SERVICES OVERLAY : $($foundServices -join ', ')" | Out-File -FilePath $output -Append
    [void]$warnings.Add("Services overlay : $($foundServices -join ', ')")
} else {
    "✅ Aucun service overlay actif" | Out-File -FilePath $output -Append
}

# Avertissements
if ($warnings.Count -gt 0) {
    "" | Out-File -FilePath $output -Append
    "⚠ AVERTISSEMENTS :" | Out-File -FilePath $output -Append
    foreach ($w in $warnings) {
        "   - $w" | Out-File -FilePath $output -Append
    }
}

# Problèmes
if ($issues.Count -gt 0) {
    "" | Out-File -FilePath $output -Append
    "❌ PROBLÈMES IDENTIFIÉS :" | Out-File -FilePath $output -Append
    foreach ($i in $issues) {
        "   - $i" | Out-File -FilePath $output -Append
    }
}

# Recommandations
"`n" + "-" * 60 | Out-File -FilePath $output -Append
"RECOMMANDATIONS" | Out-File -FilePath $output -Append
"-" * 60 | Out-File -FilePath $output -Append

if ($foundApps.Count -gt 0 -or $foundServices.Count -gt 0 -or $issues.Count -gt 0) {
    if ($foundApps.Count -gt 0 -or $foundServices.Count -gt 0) {
        "▶ Désactivez les overlays des logiciels suivants :" | Out-File -FilePath $output -Append
        foreach ($app in $foundApps) {
            "   - $app" | Out-File -FilePath $output -Append
        }
        foreach ($svc in $foundServices) {
            "   - $svc" | Out-File -FilePath $output -Append
        }
        "" | Out-File -FilePath $output -Append
    }
    "▶ Redémarrez l'Explorateur :" | Out-File -FilePath $output -Append
    "   taskkill /f /im explorer.exe && start explorer.exe" | Out-File -FilePath $output -Append
} else {
    "✅ Aucune action nécessaire - Configuration saine." | Out-File -FilePath $output -Append
}

"`n" + "=" * 60 | Out-File -FilePath $output -Append
"FIN DU RAPPORT" | Out-File -FilePath $output -Append
"=" * 60 | Out-File -FilePath $output -Append

# ============================================================
# AFFICHAGE DANS LE TERMINAL
# ============================================================

Write-Output ""
Write-Output "============================================================"
Write-Output "        DIAGNOSTIC DE LA BARRE DES TÂCHES"
Write-Output "============================================================"
Write-Output ""

Write-Output "[1] POSITION DE LA BARRE"
if ($settingsBytes) {
    $hexDisplay = ($settingsBytes[0..15] | ForEach-Object { $_.ToString("X2") }) -join " "
    Write-Output "   Données brutes : $hexDisplay"
    Write-Output "   Octet de position (index 12) : $posValue"
}
if ($posStatus -eq "normal") {
    Write-Output "   ✅ Position : $posLabel (normale)"
} else {
    Write-Output "   ⚠ Position : $posLabel (anormale) - La barre devrait être en BAS"
}
Write-Output ""

Write-Output "[2] PARAMÈTRES AVANCÉS"
if ($advanced) {
    Write-Output "   Animations : $($advanced.TaskbarAnimations) $(if($advanced.TaskbarAnimations -eq 1){"✅"}else{"⚠"})"
    Write-Output "   Masquage auto (tablette) : $($advanced.TaskbarAutoHideInTabletMode)"
    Write-Output "   Petites icônes : $($advanced.TaskbarSmallIcons)"
    Write-Output "   Aperçu bureau désactivé : $($advanced.DisablePreviewDesktop)"
}
Write-Output ""

Write-Output "[3] LOGICIELS SUSPECTS"
if ($foundApps.Count -gt 0) {
    Write-Output "   ⚠ Actifs : $($foundApps -join ', ')"
} else {
    Write-Output "   ✅ Aucun logiciel suspect"
}
Write-Output ""

Write-Output "[4] SERVICES D'OVERLAY"
if ($foundServices.Count -gt 0) {
    Write-Output "   ⚠ Actifs : $($foundServices -join ', ')"
} else {
    Write-Output "   ✅ Aucun service overlay"
}
Write-Output ""

Write-Output "============================================================"
Write-Output "RÉSUMÉ"
Write-Output "============================================================"
Write-Output ""

if ($posStatus -eq "normal" -and $foundApps.Count -eq 0 -and $foundServices.Count -eq 0) {
    Write-Output "✅ CONFIGURATION SAINE - Aucun problème détecté"
} else {
    if ($posStatus -ne "normal") {
        Write-Output "❌ PROBLÈME : Position anormale ($posLabel)"
        Write-Output "   → La barre devrait être en BAS (valeur 03)"
    }
    if ($foundApps.Count -gt 0) {
        Write-Output "⚠ LOGICIELS TIERS : $($foundApps -join ', ')"
    }
    if ($foundServices.Count -gt 0) {
        Write-Output "⚠ SERVICES OVERLAY : $($foundServices -join ', ')"
    }
    if ($warnings.Count -gt 0) {
        Write-Output "⚠ AVERTISSEMENTS :"
        foreach ($w in $warnings) {
            Write-Output "   • $w"
        }
    }

    Write-Output ""
    Write-Output "▶ ACTIONS :"
    if ($foundApps.Count -gt 0 -or $foundServices.Count -gt 0) {
        Write-Output "   1. Désactivez les overlays des logiciels suspects"
    }
    Write-Output "   2. Redémarrez l'Explorateur :"
    Write-Output "      taskkill /f /im explorer.exe && start explorer.exe"
    if ($posStatus -ne "normal") {
        Write-Output "   3. Si le problème persiste, la position est incorrecte"
    }
}

Write-Output ""
Write-Output "============================================================"
Write-Output "Rapport complet : $output"
Write-Output "============================================================"
Write-Output ""
