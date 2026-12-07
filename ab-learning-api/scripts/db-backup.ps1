# Back up the MySQL database and uploaded files of the docker compose stack
# (Windows). Run from ab-learning-api:   .\scripts\db-backup.ps1 [-Dir backups]
#
# The dump is written inside the container and copied out with
# `docker compose cp`, because Windows PowerShell re-encodes piped output
# (UTF-16) and would corrupt it. Backups contain personal data: keep them
# out of Git (backups/ is ignored) and store them encrypted.
param([string]$Dir = "backups")
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

$db = if ($env:MYSQL_DATABASE) { $env:MYSQL_DATABASE } else { "ab_learning" }
$pw = if ($env:MYSQL_ROOT_PASSWORD) { $env:MYSQL_ROOT_PASSWORD } else { "root_dev_pw" }
$stamp = (Get-Date).ToUniversalTime().ToString("yyyyMMdd-HHmmss")
New-Item -ItemType Directory -Force -Path $Dir | Out-Null

$dump = Join-Path $Dir "$db-$stamp.sql"
Write-Host "Dumping database $db -> $dump"
docker compose exec -T -e MYSQL_PWD=$pw mysql sh -c "mysqldump -uroot --single-transaction --quick --routines --triggers --no-tablespaces --set-gtid-purged=OFF --default-character-set=utf8mb4 $db > /tmp/backup.sql"
if ($LASTEXITCODE -ne 0) { throw "mysqldump failed" }
docker compose cp mysql:/tmp/backup.sql $dump
docker compose exec -T mysql rm -f /tmp/backup.sql
if (-not ((Get-Content $dump -Tail 1) -match "Dump completed")) {
  Remove-Item $dump
  throw "dump incomplete"
}

$uploads = Join-Path $Dir "uploads-$stamp.tar.gz"
Write-Host "Archiving uploads -> $uploads"
docker compose exec -T api tar -czf /tmp/uploads.tar.gz -C /app uploads
docker compose cp api:/tmp/uploads.tar.gz $uploads
docker compose exec -T api rm -f /tmp/uploads.tar.gz

Get-FileHash $dump, $uploads -Algorithm SHA256 |
  ForEach-Object { "{0}  {1}" -f $_.Hash.ToLower(), (Split-Path $_.Path -Leaf) } |
  Set-Content -Encoding ascii (Join-Path $Dir "SHA256SUMS-$stamp")
Write-Host "Done: $dump, $uploads"
