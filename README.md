# Installateur Leonida RP

L'installateur du serveur roleplay [Leonida RP](https://rpleonida.fr) (GTA VI, VI:MP), publié ici pour qu'on puisse le lire et le vérifier ailleurs que sur le site.

`installer.ps1` est **exactement** le fichier servi par `https://rpleonida.fr/installer.ps1`. L'historique de ce dépôt montre chaque changement.

## Ce qu'il fait

1. Trouve GTA VI (version 1.0.2.1) sur tes disques. Ton jeu n'est ni copié ni modifié.
2. Réutilise une couche déjà installée (VODKA, larp…) ou télécharge la dernière [VODKA](https://github.com/skuza-oss/vodka).
3. Télécharge la dernière [VI:MP](https://github.com/VI-MP/VI-MP) depuis ses releases GitHub et vérifie son SHA-256 avec le `SHA256SUMS.txt` officiel.
4. Règle ton pseudo, ajoute le serveur Leonida RP et crée le raccourci « Jouer à Leonida RP ».

Il n'envoie aucune donnée.

## Vérifier puis lancer

Dans PowerShell :

```powershell
irm https://rpleonida.fr/installer.ps1 -OutFile leonida.ps1
Get-FileHash leonida.ps1        # doit être égal à SHA256SUMS.txt de ce dépôt
notepad leonida.ps1
iex (Get-Content .\leonida.ps1 -Raw -Encoding UTF8)
```

Le fichier est en UTF-8 sans BOM, d'où `-Encoding UTF8` pour Windows PowerShell 5.1.
