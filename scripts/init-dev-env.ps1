$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$envPath = Join-Path $root '.env'
if (Test-Path -LiteralPath $envPath) {
    Write-Output 'La configuracion local .env ya existe.'
    return
}

function New-PasswordHex {
    $bytes = New-Object byte[] 32
    $generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $generator.GetBytes($bytes)
        return [System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $generator.Dispose()
    }
}

$temporaryPath = Join-Path $root ('.env.' + [Guid]::NewGuid().ToString('N'))
try {
    $configuration = "POSTGRES_ADMIN_PASSWORD=$(New-PasswordHex)`nPOSTGRES_APP_PASSWORD=$(New-PasswordHex)`n"
    [System.IO.File]::WriteAllText($temporaryPath, $configuration, [System.Text.Encoding]::ASCII)
    [System.IO.File]::Move($temporaryPath, $envPath)
    Write-Output 'Credenciales locales guardadas en .env.'
}
finally {
    if (Test-Path -LiteralPath $temporaryPath) {
        Remove-Item -LiteralPath $temporaryPath
    }
}
