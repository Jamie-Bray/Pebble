param(
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Require-Env($Name) {
  $value = [Environment]::GetEnvironmentVariable($Name, "User")
  if ([string]::IsNullOrWhiteSpace($value)) {
    $value = [Environment]::GetEnvironmentVariable($Name, "Process")
  }
  if ([string]::IsNullOrWhiteSpace($value)) {
    throw "$Name is not set. Store it as a local environment variable; do not commit production values."
  }
  return $value
}

$supabaseUrl = Require-Env "PEBBLE_PROD_SUPABASE_URL"
$supabaseAnonKey = Require-Env "PEBBLE_PROD_SUPABASE_ANON_KEY"
$revenueCatAndroidApiKey = Require-Env "PEBBLE_PROD_REVENUECAT_ANDROID_API_KEY"
if (-not $revenueCatAndroidApiKey.StartsWith("goog_")) {
  throw "PEBBLE_PROD_REVENUECAT_ANDROID_API_KEY must be the RevenueCat Android SDK key starting with 'goog_', not a test or secret key."
}
$googleWebClientId = Require-Env "PEBBLE_PROD_GOOGLE_WEB_CLIENT_ID"
$accountDeletionUrl = [Environment]::GetEnvironmentVariable(
  "PEBBLE_ACCOUNT_DELETION_URL",
  "User"
)
if ([string]::IsNullOrWhiteSpace($accountDeletionUrl)) {
  $accountDeletionUrl = $env:PEBBLE_ACCOUNT_DELETION_URL
}
if ([string]::IsNullOrWhiteSpace($accountDeletionUrl)) {
  $accountDeletionUrl = "https://pebbleroutines.com/delete-account"
}
$sentryDsn = [Environment]::GetEnvironmentVariable("PEBBLE_PROD_SENTRY_DSN", "User")
if ([string]::IsNullOrWhiteSpace($sentryDsn)) {
  $sentryDsn = [Environment]::GetEnvironmentVariable("PEBBLE_PROD_SENTRY_DSN", "Process")
}

$arguments = @(
  "build",
  "appbundle",
  "--release",
  "--dart-define=APP_ENV=production",
  "--dart-define=SUPABASE_URL=$supabaseUrl",
  "--dart-define=SUPABASE_ANON_KEY=$supabaseAnonKey",
  "--dart-define=REVENUECAT_ANDROID_API_KEY=$revenueCatAndroidApiKey",
  "--dart-define=REVENUECAT_ENTITLEMENT_ID=personal_premium",
  "--dart-define=SUPABASE_GOOGLE_WEB_CLIENT_ID=$googleWebClientId"
  "--dart-define=PEBBLE_ACCOUNT_DELETION_URL=$accountDeletionUrl"
)

if (-not [string]::IsNullOrWhiteSpace($sentryDsn)) {
  $arguments += "--dart-define=SENTRY_DSN=$sentryDsn"
}

if ($DryRun) {
  Write-Output "Would build production Android App Bundle."
  Write-Output "Required production env vars are present, including Google sign-in."
  Write-Output "Web account deletion link included."
  if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'android/key.properties') -PathType Leaf)) {
    Write-Warning "Local signing configuration is missing. Use the signed Codemagic workflow or configure the existing upload key before building."
  }
  if ([string]::IsNullOrWhiteSpace($sentryDsn)) {
    Write-Output "PEBBLE_PROD_SENTRY_DSN is not set; crash reporting will be disabled in this build."
  } else {
    Write-Output "Crash reporting (Sentry) will be enabled."
  }
  exit 0
}

& flutter @arguments
exit $LASTEXITCODE
