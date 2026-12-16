# Installateur Leonida RP pour VI:MP (github VI-MP/VI-MP).
# Trouve le jeu (build 1.0.2.1), réutilise la couche déjà présente (VODKA, larp, LarpCity...) avec ses shaders,
# sinon installe la dernière VODKA ; installe la dernière VI:MP (SHA-256 vérifié), règle le pseudo,
# prépare les shaders une fois, et met un raccourci « Jouer à Leonida RP ». Aucun fichier du jeu n'est fourni ni modifié.
param(
    [string]$Jeu, [string]$Couche, [string]$Pseudo, [string]$Cible = "$env:LOCALAPPDATA\Programs\Leonida-RP",
    [switch]$Oui, [switch]$SansShaders, [switch]$SansRaccourci, [switch]$Test
)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Exe = 'game_scarlett_master.exe'; $Build = '1.0.2.1'

# --- Serveur : serveur.ini à côté du script (adresse=, mot_de_passe=), sinon le VPS. ---
function Read-Serveur {
    $s = @{ adresse = '137.74.168.0:7788'; mot_de_passe = '' }
    if (-not $PSScriptRoot) { return $s }   # lancé par « irm https://rpleonida.fr/installer.ps1 | iex » : pas de dossier
    $f = Join-Path $PSScriptRoot 'serveur.ini'
    if (Test-Path $f) { foreach ($l in Get-Content $f -Encoding UTF8) { if ($l -match '^\s*(adresse|mot_de_passe)\s*=\s*(.*?)\s*$') { $s[$Matches[1]] = $Matches[2] } } }
    $s
}

# --- Le jeu ---
function Get-VersionJeu([string]$Dossier) {
    $m = Join-Path $Dossier 'appxmanifest.xml'
    if ((Test-Path -LiteralPath $m) -and ((Get-Content -LiteralPath $m -Raw) -match '<Identity\b[^>]*\bVersion="([\d.]+)"')) { $Matches[1] } else { $null }
}

# Parcours en largeur, sans suivre les liens ni les dossiers système. $Noms : chemins relatifs à chercher dans chaque dossier.
function Find-Dossiers([string[]]$Noms, [string[]]$Racines, [int]$Prof = 6, [int]$MaxSec = 90, [switch]$Premier) {
    $exclus = '^(Windows|\$Recycle\.Bin|System Volume Information|Recovery|PerfLogs|ProgramData|node_modules|\.git|WinSxS|Windows\.old|Packages|Microsoft|Temp)$'
    $file = New-Object Collections.Generic.Queue[object]
    $vus = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in $Racines) { if ($r -and (Test-Path -LiteralPath $r) -and $vus.Add($r.TrimEnd('\'))) { $file.Enqueue(@($r.TrimEnd('\'), 0)) } }
    $fin = (Get-Date).AddSeconds($MaxSec); $trouve = @()
    while ($file.Count -and (Get-Date) -lt $fin) {
        $d, $p = $file.Dequeue()
        foreach ($n in $Noms) { if (Test-Path -LiteralPath (Join-Path $d $n)) { $trouve += [pscustomobject]@{ Dossier = $d; Programme = $n }; if ($Premier) { return $trouve } } }
        if ($p -ge $Prof) { continue }
        try { $sous = [IO.Directory]::GetDirectories($d) } catch { continue }
        foreach ($s in $sous) {
            $nom = [IO.Path]::GetFileName($s)
            if ($nom -match $exclus -or $nom.StartsWith('.')) { continue }
            try { if ([IO.File]::GetAttributes($s) -band [IO.FileAttributes]::ReparsePoint) { continue } } catch { continue }
            if ($vus.Add($s)) { $file.Enqueue(@($s, ($p + 1))) }
        }
    }
    $trouve
}

function Get-Racines {
    $d = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -in 'Fixed', 'Removable' } | ForEach-Object { $_.RootDirectory.FullName })
    @($d | ForEach-Object { "${_}Games" }) + @([Environment]::GetFolderPath('Desktop'), "$env:USERPROFILE\Downloads", [Environment]::GetFolderPath('MyDocuments'),
      "$env:LOCALAPPDATA\Programs", $env:ProgramFiles, $env:USERPROFILE) + $d
}

function Find-Jeu {
    $vimp = Get-ConfigVimp
    if ($vimp.game -and (Test-Path -LiteralPath $vimp.game)) { return (Split-Path $vimp.game -Parent) }
    $r = Find-Dossiers @($Exe) (Get-Racines) -Prof 8 -MaxSec 180 -Premier
    if ($r) { $r[0].Dossier }
}

# --- Les couches (« builds ») que VI:MP sait lancer, voir docs/RUNTIMES.md de VI-MP. ---
$Programmes = 'vodka.exe', 'bin\larp.exe', 'minixs.exe', 'victory.exe', 'bin\victory.exe', 'bin\darner.exe'
function Get-ConfigVimp {
    $c = @{}; $f = "$env:APPDATA\ViMP\config.ini"
    if (Test-Path $f) { foreach ($l in Get-Content $f -Encoding UTF8) { if ($l -match '^\s*(\w+)\s*=\s*(.*?)\s*$') { $c[$Matches[1]] = $Matches[2] } } }
    $c
}

function Get-TypeCouche([string]$Programme) {
    switch -Regex ($Programme) { 'vodka' { 'VODKA' } 'larp|minixs' { 'larp' } 'victory' { 'VIctory' } 'darner' { 'Darner' } }
}

# La meilleure couche déjà sur le PC : celle que VI:MP utilise déjà, puis VODKA, puis larp et ses forks, puis le reste.
function Select-Couche($Trouvees, [string]$DejaVimp) {
    $Trouvees | Sort-Object @{ e = { if ($DejaVimp -and $_.Dossier -eq $DejaVimp.TrimEnd('\')) { 0 } else { 1 } } },
        @{ e = { [array]::IndexOf(@('VODKA', 'larp', 'VIctory', 'Darner'), (Get-TypeCouche $_.Programme)) } } | Select-Object -First 1
}

# Le dossier de shaders : celui qui en contient déjà le plus (le joueur ne refait pas sa première connexion), sinon cache\ à côté de la couche.
function Get-Cache([string]$Couche) {
    $c = @("$Couche\cache", "$env:APPDATA\app.skuza.vodka\cache", "$env:LOCALAPPDATA\larp\cache")
    $j = "$env:APPDATA\app.skuza.vodka\launcher-config.json"
    if (Test-Path $j) { try { $p = (Get-Content $j -Raw | ConvertFrom-Json).paths.cache; if ($p) { $c = @($p) + $c } } catch { } }
    $best = $c | Where-Object { Test-Path -LiteralPath "$_\shaders" } | Sort-Object { -(@(Get-ChildItem -LiteralPath "$_\shaders" -Recurse -File -EA 0).Count) } | Select-Object -First 1
    if ($best) { $best } else { "$Couche\cache" }
}

# --- Téléchargements GitHub, vérifiés avec SHA256SUMS.txt ---
function Test-Sha([string]$Fichier, [string]$Sommes) {
    $nom = [IO.Path]::GetFileName($Fichier)
    $l = ($Sommes -split "`n") | Where-Object { $_ -match "^\s*([0-9a-fA-F]{64})\s+\*?$([regex]::Escape($nom))\s*$" } | Select-Object -First 1
    if (-not $l) { throw "SHA256SUMS.txt ne liste pas $nom." }
    $attendu = ([regex]::Match($l, '[0-9a-fA-F]{64}')).Value
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $Fichier).Hash -ne $attendu.ToUpper()) { throw "$nom est corrompu ou modifié (SHA-256 différent) : téléchargement refusé." }
}

function Get-Release([string]$Depot, [string]$MotifZip, [string]$Vers, [switch]$Beta) {
    $h = @{ 'User-Agent' = 'Leonida-RP-installateur' }
    # -Beta : la plus récente, bêtas comprises (le serveur Leonida RP suit le canal bêta de VI:MP).
    $r = if ($Beta) { @(Invoke-RestMethod "https://api.github.com/repos/$Depot/releases?per_page=10" -Headers $h) | ForEach-Object { $_ } | Where-Object { -not $_.draft } | Select-Object -First 1 }
         else { Invoke-RestMethod "https://api.github.com/repos/$Depot/releases/latest" -Headers $h }
    $zip = $r.assets | Where-Object { $_.name -match $MotifZip } | Select-Object -First 1
    $sum = $r.assets | Where-Object { $_.name -eq 'SHA256SUMS.txt' } | Select-Object -First 1
    if (-not $zip -or -not $sum) { throw "La version $($r.tag_name) de $Depot n'a pas le zip ou SHA256SUMS.txt." }
    $tmp = Join-Path $env:TEMP "leonida-$([guid]::NewGuid().ToString('n'))"; New-Item -ItemType Directory $tmp | Out-Null
    try {
        $z = Join-Path $tmp $zip.name
        Invoke-WebRequest $zip.browser_download_url -OutFile $z -UseBasicParsing
        $s = (Invoke-WebRequest $sum.browser_download_url -UseBasicParsing).Content
        if ($s -is [byte[]]) { $s = [Text.Encoding]::UTF8.GetString($s) }   # servi en octet-stream : PowerShell rend des octets
        Test-Sha $z $s
        Expand-Archive $z "$tmp\x"
        $racine = Get-ChildItem "$tmp\x" | Select-Object -First 2
        $src = if (@($racine).Count -eq 1 -and $racine[0].PSIsContainer) { $racine[0].FullName } else { "$tmp\x" }   # zip avec ou sans dossier racine
        New-Item -ItemType Directory -Force $Vers | Out-Null
        Copy-Item "$src\*" $Vers -Recurse -Force
        $r.tag_name
    } finally { Remove-Item $tmp -Recurse -Force -EA 0 }
}

function Demander([string]$Question) { if ($Oui) { return $true }; (Read-Host "$Question (O/n)") -notmatch '^\s*n' }

# --- Auto-test : la logique pure, sans réseau ni jeu. ---
if ($Test) {
    $ok = 0; function Verif($c, $m) { if (-not $c) { throw "ÉCHEC : $m" }; $script:ok++ }
    $t = Join-Path $env:TEMP "leonida-test-$([guid]::NewGuid().ToString('n'))"; New-Item -ItemType Directory "$t\jeu" | Out-Null
    try {
        '<Package><Identity Name="x" Publisher="y" Version="1.0.2.1" /></Package>' | Set-Content "$t\jeu\appxmanifest.xml"
        Verif ((Get-VersionJeu "$t\jeu") -eq '1.0.2.1') 'version lue dans appxmanifest'
        Verif ($null -eq (Get-VersionJeu $t)) 'pas de manifeste = pas de version'
        'abc' | Set-Content "$t\a.zip" -NoNewline
        $h = (Get-FileHash "$t\a.zip").Hash.ToLower()
        Test-Sha "$t\a.zip" "$h  a.zip`n0000  autre.zip"; $ok++
        $refus = $false; try { Test-Sha "$t\a.zip" ("0" * 64 + "  a.zip") } catch { $refus = $true }; Verif $refus 'SHA-256 faux refusé'
        $refus = $false; try { Test-Sha "$t\a.zip" "$h  b.zip" } catch { $refus = $true }; Verif $refus 'zip absent de SHA256SUMS refusé'
        $l = @([pscustomobject]@{ Dossier = 'C:\L'; Programme = 'bin\larp.exe' }, [pscustomobject]@{ Dossier = 'C:\V'; Programme = 'vodka.exe' }, [pscustomobject]@{ Dossier = 'C:\D'; Programme = 'bin\darner.exe' })
        Verif ((Select-Couche $l '').Dossier -eq 'C:\V') 'VODKA passe avant larp'
        Verif ((Select-Couche $l 'C:\D\').Dossier -eq 'C:\D') 'la couche déjà réglée dans VI:MP passe en premier'
        New-Item -ItemType Directory "$t\c\cache\shaders", "$t\c\sub\vodka" | Out-Null; 'x' | Set-Content "$t\c\cache\shaders\1"; 'x' | Set-Content "$t\c\sub\vodka\vodka.exe"
        Verif ((Get-Cache "$t\c") -eq "$t\c\cache") 'cache existant repris'
        Verif ((Find-Dossiers $Programmes @($t)).Dossier -eq "$t\c\sub\vodka") 'couche trouvée en profondeur'
    } finally { Remove-Item $t -Recurse -Force }
    "OK : $ok vérifications"; return
}

# ====================================================================================================
Write-Host "`n  Leonida RP - installation`n" -ForegroundColor Magenta
$ouverts = Get-Process 'vimp', 'vodka', 'vodka-launcher', 'larp', 'victory', 'darner', 'game_scarlett_master' -EA 0
if ($ouverts) { throw "Ferme d'abord le jeu et ces programmes : $(($ouverts.ProcessName | Sort-Object -Unique) -join ', ')." }

# 1. Le jeu
Write-Host '[1/6] Recherche du jeu...'
if (-not $Jeu) { $Jeu = Find-Jeu }
if (-not $Jeu) {
    Add-Type -AssemblyName System.Windows.Forms
    $f = New-Object Windows.Forms.FolderBrowserDialog; $f.Description = "Je n'ai pas trouvé GTA VI : choisis le dossier qui contient $Exe"
    if ($f.ShowDialog() -eq 'OK') { $Jeu = $f.SelectedPath }
}
if (-not $Jeu -or -not (Test-Path -LiteralPath (Join-Path $Jeu $Exe))) { throw "Jeu introuvable : il faut le dossier qui contient $Exe." }
$v = Get-VersionJeu $Jeu
if ($v -ne $Build) { throw "Ce jeu est en version $(if ($v) { $v } else { 'inconnue' }). VI:MP marche seulement avec la version $Build." }
Write-Host "      $Jeu (version $v)" -ForegroundColor DarkGray

# 2. La couche : celle du joueur si elle existe, sinon la dernière VODKA.
Write-Host '[2/6] Recherche d''une couche déjà installée (VODKA, larp, LarpCity...)...'
$vimpCfg = Get-ConfigVimp; $neuve = $false
if (-not $Couche) {
    $racines = @($vimpCfg.larp, "$Cible\VODKA") + (Get-Racines)
    $trouvees = Find-Dossiers $Programmes $racines -Prof 5 -MaxSec 60 | Where-Object { $_.Dossier -notlike "$Jeu*" }
    $c = Select-Couche $trouvees $vimpCfg.larp
    if ($c -and (Demander "      Trouvé : $(Get-TypeCouche $c.Programme) dans $($c.Dossier). Je l'utilise, avec tes shaders déjà prêts ?")) { $Couche = $c.Dossier }
}
if (-not $Couche) {
    Write-Host '      Téléchargement de la dernière VODKA...'
    $Couche = "$Cible\VODKA"
    $tag = Get-Release 'skuza-oss/vodka' '^vodka-win64\.zip$' $Couche
    New-Item -ItemType File -Force "$Couche\vodka-portable.txt" | Out-Null   # réglages du lanceur VODKA gardés à côté de lui
    New-Item -ItemType Directory -Force "$Couche\cache", "$Couche\data" | Out-Null
    $neuve = $true
    Write-Host "      VODKA $tag installée et vérifiée" -ForegroundColor DarkGray
}
$prog = ($Programmes | Where-Object { Test-Path -LiteralPath (Join-Path $Couche $_) } | Select-Object -First 1)
if (-not $prog) { throw "Aucun programme de couche connu dans $Couche." }
$type = Get-TypeCouche $prog
$cache = if ($type -in 'VODKA', 'larp') { Get-Cache $Couche } else { $null }
Write-Host "      $type : $Couche" -ForegroundColor DarkGray

# 3. VI:MP, toujours la dernière version publiée.
Write-Host '[3/6] Téléchargement de VI:MP...'
$vimpDir = "$Cible\VI-MP"
$tagVimp = Get-Release 'VI-MP/VI-MP' '^VI-MP-v[\w.-]+-windows-x64\.zip$' $vimpDir -Beta
$vimp = "$vimpDir\vimp.exe"
Write-Host "      VI:MP $tagVimp installé et vérifié" -ForegroundColor DarkGray

# 4. Réglages : couche, jeu, pseudo, puis copie du client dans la couche.
Write-Host '[4/6] Réglages...'
if (-not $Pseudo) {
    $defaut = if ($vimpCfg.name) { $vimpCfg.name } else { $env:USERNAME }
    $Pseudo = if ($Oui) { $defaut } else { Read-Host "      Ton pseudo en jeu [$defaut]" }
    if (-not $Pseudo.Trim()) { $Pseudo = $defaut }
}
$Pseudo = ($Pseudo -replace '["%^&|<>]', '').Trim(); if ($Pseudo.Length -gt 24) { $Pseudo = $Pseudo.Substring(0, 24) }
# Pour la fenêtre de VI:MP seulement : le raccourci ne dépend pas de config.ini (autre compte, admin ou %APPDATA% virtualisé = autre fichier).
& $vimp config larp $Couche 2>&1 | Out-Null
& $vimp config game (Join-Path $Jeu $Exe) 2>&1 | Out-Null
& $vimp config name $Pseudo 2>&1 | Out-Null
& $vimp config update_channel beta 2>&1 | Out-Null   # comme le serveur : le launcher se met à jour sur le canal bêta
$srv = Read-Serveur
& $vimp servers add 'Leonida RP' $srv.adresse 2>&1 | Out-Null   # dans la liste « Saved » de la fenêtre VI:MP

# 5. Les shaders, une fois pour toutes ici plutôt qu'à la première connexion (rien n'est fourni : tout vient du jeu du joueur).
$nbShaders = if ($cache -and (Test-Path "$cache\shaders")) { @(Get-ChildItem "$cache\shaders" -Recurse -File -EA 0).Count } else { 0 }
if ($SansShaders) { Write-Host '[5/6] Shaders : ignorés (-SansShaders)' }
elseif ($nbShaders -gt 1000) { Write-Host "[5/6] Shaders : déjà prêts ($nbShaders fichiers dans $cache)" }
elseif ($cache -and ((& (Join-Path $Couche $prog) help 2>&1) -match 'prepare-shaders')) {
    Write-Host '[5/6] Préparation des shaders (une seule fois, ça peut prendre du temps ; ensuite la connexion est rapide)...'
    $env:LARP_CACHE_DIR = $cache; $env:LARP_GAME_DIR = $Jeu
    & (Join-Path $Couche $prog) prepare-shaders $Jeu --prepare-mode balanced
    if ($LASTEXITCODE) { Write-Host "      La préparation s'est arrêtée (code $LASTEXITCODE) : le jeu finira les shaders au premier lancement." -ForegroundColor Yellow }
} else { Write-Host "[5/6] Shaders : $type les prépare lui-même au premier lancement" }

# 6. Le raccourci : tout en arguments de vimp play (aucune dépendance à config.ini) ; les réglages graphiques restent ceux de la couche.
Write-Host '[6/6] Raccourci...'
$args_ = @("play $($srv.adresse)", "--larp `"$Couche`"", "--game `"$(Join-Path $Jeu $Exe)`"", "--name `"$Pseudo`"")
if ($cache) { $args_ += "--cache `"$cache`"" }
# VODKA ignore la résolution de settings.ini : sans LARP_RESOLUTION, le jeu sort à la taille de l'écran (4K = moitié
# moins d'images). On garde celle déjà réglée dans la couche, sinon l'écran plafonné à 2560x1440.
$res = $null
$ini = Join-Path $Couche 'data\7952987A\settings.ini'
if (Test-Path -LiteralPath $ini) { $m = Select-String -LiteralPath $ini -Pattern '^\s*resolution\s*=\s*(\d+x\d+)\s*$' | Select-Object -First 1; if ($m) { $res = $m.Matches[0].Groups[1].Value } }
if (-not $res) {
    Add-Type -AssemblyName System.Windows.Forms
    $e = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $res = if ($e.Width -gt 2560) { '2560x1440' } else { "$($e.Width)x$($e.Height)" }
}
$args_ += "--set LARP_RESOLUTION=$res"
# Le chat sur T, comme sur FiveM : Entrée sert aux menus du serveur.
$args_ += "--vimp chat_key=T"
# La grande carte avec M, sans brouillard (0.3.3, essai : VI:MP l'éteint seul si le jeu diffère).
$args_ += "--vimp big_map_key=M --vimp map_reveal=1"
# Comme le lancement solo de la couche : frame generation (Streamline) et FSR pris à côté d'elle.
foreach ($p in @{ LARP_STREAMLINE_DIR = 'streamline'; LARP_FSR_PATH = 'fsr' }.GetEnumerator()) {
    if (Test-Path -LiteralPath "$Couche\$($p.Value)") { $args_ += "--set `"$($p.Key)=$Couche\$($p.Value)`"" }
}
if ($srv.mot_de_passe) { $args_ += "--password `"$($srv.mot_de_passe)`"" }
$cmd = "$Cible\Jouer a Leonida RP.cmd"
$texte = "@echo off`r`nrem Lance GTA VI ($type) + VI:MP, connecté au serveur Leonida RP.`r`n`"$vimp`" " + ($args_ -join ' ') + "`r`nif errorlevel 1 pause`r`n"
[IO.File]::WriteAllText($cmd, $texte, [Text.Encoding]::GetEncoding(850))
if (-not $SansRaccourci) {
    $sh = New-Object -ComObject WScript.Shell
    $l = $sh.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Jouer à Leonida RP.lnk'))
    $l.TargetPath = $cmd; $l.WorkingDirectory = $vimpDir; $l.IconLocation = "$vimp,0"; $l.Save()
    # Le launcher VI:MP lui-même (liste des serveurs, réglages), pour ceux qui le cherchent.
    $l = $sh.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'VI-MP.lnk'))
    $l.TargetPath = $vimp; $l.WorkingDirectory = $vimpDir; $l.IconLocation = "$vimp,0"; $l.Save()
}
Write-Host "`n  C'est prêt, $Pseudo. Lance « Jouer à Leonida RP » sur le Bureau." -ForegroundColor Green
Write-Host "  « VI-MP » sur le Bureau ouvre le launcher VI:MP (serveurs, réglages). Pour Leonida RP,"
Write-Host "  passe plutôt par « Jouer à Leonida RP » : il garde nos réglages (résolution, chat sur T)."
Write-Host "  La première fois, le jeu te propose de créer ton compte avec Discord."
Write-Host "  Rejoins discord.gg/anqV6gh5CY et accepte le règlement : l'accès se débloque tout seul.`n"
