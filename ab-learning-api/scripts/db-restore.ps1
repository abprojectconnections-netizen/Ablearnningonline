# Restore a .sql backup made by db-backup.ps1 (Windows).
#
#   .\scripts\db-restore.ps1 -Dump backups\ab_learning-....sql [-Into name] [-Overwrite] [-VerifyAgainst ab_learning]
#
# SAFE BY DEFAULT: restores into a NEW database <db>_restore_<time> and
# leaves the live one untouched. An existing database is replaced only
# with -Overwrite and typing its name to confirm.
param(
  [Parameter(Mandatory = $true)][string]$Dump,
  [string]$Into = "",
  [switch]$Overwrite,
  [string]$VerifyAgainst = ""
)
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
if (-not (Test-Path $Dump)) { throw "file not found: $Dump" }

$live = if ($env:MYSQL_DATABASE) { $env:MYSQL_DATABASE } else { "ab_learning" }
$pw = if ($env:MYSQL_ROOT_PASSWORD) { $env:MYSQL_ROOT_PASSWORD } else { "root_dev_pw" }
$target = if ($Into) { $Into } else { "{0}_restore_{1}" -f $live, (Get-Date).ToUniversalTime().ToString("yyyyMMddHHmmss") }
if ($target -notmatch '^[A-Za-z0-9_]+$') { throw "invalid database name: $target" }

function Sql([string]$query, [string]$database = "") {
  docker compose exec -T -e MYSQL_PWD=$pw mysql mysql -uroot -N -B $database -e $query
}

$exists = Sql "SELECT COUNT(*) FROM information_schema.schemata WHERE schema_name = '$target'"
if ($exists -ne "0") {
  if (-not $Overwrite) { throw "Database $target already exists. Refusing to overwrite it (use -Overwrite)." }
  $answer = Read-Host "This REPLACES all data in '$target'. Type the database name to continue"
  if ($answer -ne $target) { Write-Host "Cancelled."; exit 1 }
  Sql "DROP DATABASE ``$target``"
}

Write-Host "Restoring $Dump -> $target"
Sql "CREATE DATABASE ``$target`` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
docker compose cp $Dump mysql:/tmp/restore.sql
docker compose exec -T -e MYSQL_PWD=$pw mysql sh -c "mysql -uroot $target < /tmp/restore.sql"
if ($LASTEXITCODE -ne 0) { throw "restore failed" }
docker compose exec -T mysql rm -f /tmp/restore.sql
Write-Host "Restored into $target."

if ($VerifyAgainst) {
  $tables = Sql "SELECT table_name FROM information_schema.tables WHERE table_schema = '$VerifyAgainst' AND table_type = 'BASE TABLE'"
  $bad = 0
  foreach ($t in $tables) {
    $a = Sql "SELECT COUNT(*) FROM ``$VerifyAgainst``.``$t``"
    $b = Sql "SELECT COUNT(*) FROM ``$target``.``$t``"
    if ($a -ne $b) { Write-Host "  MISMATCH ${t}: $a vs $b"; $bad = 1 }
  }
  if ($bad) { throw "Verification FAILED" }
  Write-Host "All $(@($tables).Count) tables match."
}
