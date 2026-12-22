<#
.SYNOPSIS
  Build the release APKs, upload them to the server's admin "app versions"
  page as one version, and raise the version in pubspec.yaml.

.DESCRIPTION
  Steps: read the version from pubspec.yaml, bump it, run
  "flutter build apk --release --split-per-abi", check the three APKs, then
  sign in to the admin dashboard and upload them.

  If the build fails, pubspec.yaml is put back exactly as it was.
  See tool/README.md.

.EXAMPLE
  .\tool\release.ps1 -Server https://example.com -Notes "Bug fixes"
.EXAMPLE
  .\tool\release.ps1 -Bump patch -SkipUpload
.EXAMPLE
  .\tool\release.ps1 -Server https://example.com -DryRun
#>
[CmdletBinding()]
param(
    # What to raise before building. The build number (+N) goes up with any bump.
    [ValidateSet('patch', 'minor', 'build', 'none')]
    [string]$Bump = 'build',

    # Base URL of the server, e.g. https://example.com . Required for the upload; no default.
    [string]$Server = '',

    # Admin dashboard login. Default: environment variables.
    [string]$AdminEmail = $env:TELECINEMA_ADMIN_EMAIL,
    [string]$AdminPassword = $env:TELECINEMA_ADMIN_PASSWORD,

    # Release notes shown to users in the update window.
    [string]$Notes = '',

    [switch]$SkipUpload,
    [switch]$SkipBuild,
    # Print what would be done. Changes nothing, builds nothing, sends nothing.
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

$RepoRoot = Split-Path -Parent $PSScriptRoot
$PubspecPath = Join-Path $RepoRoot 'pubspec.yaml'
$ApkDir = Join-Path $RepoRoot 'build\app\outputs\flutter-apk'
$Abis = @('arm64-v8a', 'armeabi-v7a', 'x86_64')
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$VersionPattern = '(?m)^(version:[ \t]*)(\d+)\.(\d+)\.(\d+)\+(\d+)'

function Write-Step([string]$Text) { Write-Host ''; Write-Host "== $Text" }

function Get-ApkPath([string]$Abi) { return (Join-Path $ApkDir "app-$Abi-release.apk") }

function Get-NextVersion([int[]]$Now, [string]$Kind) {
    $major = $Now[0]; $minor = $Now[1]; $patch = $Now[2]; $build = $Now[3]
    if ($Kind -eq 'none') { return @($major, $minor, $patch, $build) }
    if ($Kind -eq 'minor') { $minor = $minor + 1; $patch = 0 }
    if ($Kind -eq 'patch') { $patch = $patch + 1 }
    return @($major, $minor, $patch, ($build + 1))
}

function Format-Version([int[]]$V) { return ('{0}.{1}.{2}+{3}' -f $V[0], $V[1], $V[2], $V[3]) }

function Get-CsrfToken([string]$Html) {
    $m = [regex]::Match($Html, '<input[^>]*name=["'']_csrf["''][^>]*value=["'']([^"'']+)["'']')
    if (-not $m.Success) {
        $m = [regex]::Match($Html, '<input[^>]*value=["'']([^"'']+)["''][^>]*name=["'']_csrf["'']')
    }
    if (-not $m.Success) { return $null }
    return [System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
}

function Get-Body($Response) { return $Response.Content.ReadAsStringAsync().GetAwaiter().GetResult() }

function Send-Upload([string]$BaseUrl, [string]$Email, [string]$Password, [string]$ReleaseNotes, [string[]]$Files) {
    Add-Type -AssemblyName System.Net.Http
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

    $handler = New-Object System.Net.Http.HttpClientHandler
    $handler.CookieContainer = New-Object System.Net.CookieContainer
    $handler.UseCookies = $true
    $handler.AllowAutoRedirect = $true
    $client = New-Object System.Net.Http.HttpClient($handler)
    $client.Timeout = [TimeSpan]::FromHours(2)
    $streams = @()
    try {
        # 1. Login page: session cookie + CSRF token.
        $resp = $client.GetAsync("$BaseUrl/admin/login").GetAwaiter().GetResult()
        if (-not $resp.IsSuccessStatusCode) { throw "GET /admin/login answered HTTP $([int]$resp.StatusCode)." }
        $token = Get-CsrfToken (Get-Body $resp)
        if (-not $token) { throw 'No CSRF token on the admin login page. Is -Server the right address?' }

        # 2. Sign in.
        $pairs = New-Object 'System.Collections.Generic.List[System.Collections.Generic.KeyValuePair[string,string]]'
        $pairs.Add((New-Object 'System.Collections.Generic.KeyValuePair[string,string]' '_csrf', $token))
        $pairs.Add((New-Object 'System.Collections.Generic.KeyValuePair[string,string]' 'email', $Email))
        $pairs.Add((New-Object 'System.Collections.Generic.KeyValuePair[string,string]' 'password', $Password))
        $form = New-Object System.Net.Http.FormUrlEncodedContent(, $pairs)
        $resp = $client.PostAsync("$BaseUrl/admin/login", $form).GetAwaiter().GetResult()
        $loginBody = Get-Body $resp

        # 3. Upload form: proves the login worked, and gives a fresh CSRF token.
        $resp = $client.GetAsync("$BaseUrl/admin/versions/create").GetAwaiter().GetResult()
        $page = Get-Body $resp
        if ((-not $resp.IsSuccessStatusCode) -or ($page -notmatch 'id="uploadForm"')) {
            $why = 'Admin login failed (wrong email or password?).'
            $m = [regex]::Match($loginBody, 'alert-error[^>]*>([^<]+)<')
            if ($m.Success) { $why = 'Admin login failed: ' + [System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value).Trim() }
            throw $why
        }
        $token = Get-CsrfToken $page
        if (-not $token) { throw 'No CSRF token on the upload page.' }
        Write-Host 'Signed in to the admin dashboard.'

        # 4. One multipart POST with all the APKs = one version.
        $boundary = '----release-ps1-' + [Guid]::NewGuid().ToString('N')
        $multi = New-Object System.Net.Http.MultipartFormDataContent($boundary)
        $fields = @{ '_csrf' = $token; 'release_notes' = $ReleaseNotes }
        foreach ($key in $fields.Keys) {
            $part = New-Object System.Net.Http.StringContent([string]$fields[$key], $Utf8NoBom)
            $part.Headers.ContentType = $null
            $cd = New-Object System.Net.Http.Headers.ContentDispositionHeaderValue('form-data')
            $cd.Name = '"' + $key + '"'
            $part.Headers.ContentDisposition = $cd
            $multi.Add($part)
        }
        foreach ($file in $Files) {
            $stream = [System.IO.File]::OpenRead($file)
            $streams += $stream
            $part = New-Object System.Net.Http.StreamContent($stream)
            $part.Headers.ContentType = New-Object System.Net.Http.Headers.MediaTypeHeaderValue('application/vnd.android.package-archive')
            $cd = New-Object System.Net.Http.Headers.ContentDispositionHeaderValue('form-data')
            $cd.Name = '"apk"'
            $cd.FileName = '"' + [System.IO.Path]::GetFileName($file) + '"'
            $part.Headers.ContentDisposition = $cd
            $multi.Add($part)
        }
        # .NET writes boundary="..." with quotes; send it without them.
        [void]$multi.Headers.Remove('Content-Type')
        [void]$multi.Headers.TryAddWithoutValidation('Content-Type', "multipart/form-data; boundary=$boundary")

        $request = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Post, "$BaseUrl/admin/versions")
        $request.Content = $multi
        [void]$request.Headers.TryAddWithoutValidation('X-Requested-With', 'XMLHttpRequest')
        [void]$request.Headers.TryAddWithoutValidation('Accept', 'application/json')
        Write-Host "Uploading $($Files.Count) APK file(s) to $BaseUrl/admin/versions ..."
        $resp = $client.SendAsync($request).GetAwaiter().GetResult()
        $text = Get-Body $resp
        $json = $null
        try { $json = $text | ConvertFrom-Json } catch { $json = $null }
        $status = [int]$resp.StatusCode
        if ($status -ge 200 -and $status -lt 300 -and $json -and ($json.PSObject.Properties.Name -contains 'redirect')) {
            Write-Host "Upload accepted (HTTP $status)."
            return
        }
        if ($json -and ($json.PSObject.Properties.Name -contains 'error')) {
            throw "The server refused the upload (HTTP $status): $($json.error)"
        }
        $snippet = $text
        if ($snippet.Length -gt 300) { $snippet = $snippet.Substring(0, 300) }
        throw "Upload failed (HTTP $status): $snippet"
    }
    finally {
        foreach ($s in $streams) { $s.Dispose() }
        $client.Dispose()
    }
}

$originalBytes = $null
$restoreOnFailure = $false
$exitCode = 0
try {
    # ---- Check the parameters before touching anything ----
    $doUpload = -not $SkipUpload
    if ($doUpload) {
        if ([string]::IsNullOrWhiteSpace($Server)) {
            throw '-Server <base url> is required for the upload (there is no default). Use -SkipUpload to only build.'
        }
        $Server = $Server.Trim().TrimEnd('/')
        $uri = $null
        if (-not [System.Uri]::TryCreate($Server, [System.UriKind]::Absolute, [ref]$uri) -or ($uri.Scheme -ne 'http' -and $uri.Scheme -ne 'https')) {
            throw "-Server must be a full http(s) address, got '$Server'."
        }
        if (-not $DryRun) {
            if ([string]::IsNullOrWhiteSpace($AdminEmail) -or [string]::IsNullOrEmpty($AdminPassword)) {
                throw 'Admin login missing: pass -AdminEmail and -AdminPassword, or set TELECINEMA_ADMIN_EMAIL and TELECINEMA_ADMIN_PASSWORD.'
            }
        }
    }
    if ($SkipBuild) {
        if ($PSBoundParameters.ContainsKey('Bump') -and $Bump -ne 'none') {
            throw '-SkipBuild cannot be used with a version bump: the APKs already built would not match pubspec.yaml.'
        }
        $Bump = 'none'
    }

    # ---- 1. Read the version ----
    Write-Step 'Version'
    if (-not (Test-Path -LiteralPath $PubspecPath)) { throw "pubspec.yaml not found at $PubspecPath" }
    $originalBytes = [System.IO.File]::ReadAllBytes($PubspecPath)
    $pubspecText = $Utf8NoBom.GetString($originalBytes)
    $match = [regex]::Match($pubspecText, $VersionPattern)
    if (-not $match.Success) { throw 'No "version: X.Y.Z+N" line in pubspec.yaml.' }
    $current = @([int]$match.Groups[2].Value, [int]$match.Groups[3].Value, [int]$match.Groups[4].Value, [int]$match.Groups[5].Value)
    $next = Get-NextVersion $current $Bump
    $currentText = Format-Version $current
    $nextText = Format-Version $next
    Write-Host "pubspec.yaml version: $currentText"
    if ($Bump -eq 'none') { Write-Host 'Bump: none (version stays).' }
    else { Write-Host "Bump: $Bump -> $nextText" }

    # ---- 2. Bump ----
    if ($Bump -ne 'none') {
        if ($DryRun) {
            Write-Host "[dry run] would write version: $nextText to pubspec.yaml"
        }
        else {
            $newText = $pubspecText.Substring(0, $match.Index) + $match.Groups[1].Value + $nextText + $pubspecText.Substring($match.Index + $match.Length)
            $restoreOnFailure = $true
            [System.IO.File]::WriteAllBytes($PubspecPath, $Utf8NoBom.GetBytes($newText))
            Write-Host "pubspec.yaml now says version: $nextText"
        }
    }

    # ---- 3. Build ----
    Write-Step 'Build'
    if ($SkipBuild) {
        Write-Host 'Skipped (-SkipBuild): using the APKs already in build\app\outputs\flutter-apk.'
    }
    elseif ($DryRun) {
        Write-Host "[dry run] would run: flutter build apk --release --split-per-abi   (in $RepoRoot)"
    }
    else {
        foreach ($abi in $Abis) {
            $old = Get-ApkPath $abi
            if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
        }
        Push-Location $RepoRoot
        try {
            & flutter build apk --release --split-per-abi
            $buildExit = $LASTEXITCODE
        }
        finally { Pop-Location }
        if ($buildExit -ne 0) { throw "flutter build failed (exit code $buildExit)." }
    }

    $apkFiles = @()
    if ($DryRun -and -not $SkipBuild) {
        foreach ($abi in $Abis) { Write-Host ("[dry run] would check {0}" -f (Get-ApkPath $abi)) }
    }
    else {
        foreach ($abi in $Abis) {
            $path = Get-ApkPath $abi
            if (-not (Test-Path -LiteralPath $path)) { throw "APK missing: $path" }
            $item = Get-Item -LiteralPath $path
            if ($item.Length -le 0) { throw "APK is empty: $path" }
            Write-Host ('{0,-12} {1,8:N1} MB  {2}' -f $abi, ($item.Length / 1MB), $item.FullName)
            $apkFiles += $item.FullName
        }
    }
    # From here the build is done: the new version stays in pubspec.yaml.
    $restoreOnFailure = $false

    # ---- 4. Upload ----
    Write-Step 'Upload'
    if (-not $doUpload) {
        Write-Host 'Skipped (-SkipUpload).'
    }
    elseif ($DryRun) {
        Write-Host "[dry run] would sign in at $Server/admin/login as '$AdminEmail'"
        Write-Host "[dry run] would POST the 3 APKs as one version to $Server/admin/versions"
        if ($Notes) { Write-Host "[dry run] release notes: $Notes" } else { Write-Host '[dry run] release notes: (none)' }
    }
    else {
        Send-Upload $Server $AdminEmail $AdminPassword $Notes $apkFiles
        Write-Host "Version $nextText is published on $Server (see $Server/admin)."
    }

    Write-Step 'Done'
    if ($DryRun) { Write-Host 'Dry run: nothing was changed, built or sent.' }
    elseif ($Bump -ne 'none') { Write-Host "pubspec.yaml is at $nextText. Commit it." }
}
catch {
    $exitCode = 1
    Write-Host ''
    Write-Host "FAILED: $($_.Exception.GetBaseException().Message)" -ForegroundColor Red
}
finally {
    if ($restoreOnFailure -and $null -ne $originalBytes) {
        [System.IO.File]::WriteAllBytes($PubspecPath, $originalBytes)
        Write-Host 'pubspec.yaml was put back to the version it had before.' -ForegroundColor Yellow
        if ($exitCode -eq 0) { $exitCode = 1 }
    }
}
exit $exitCode
