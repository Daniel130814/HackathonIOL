# Brújula: inicia el backend en Windows. Doble clic en iniciar.bat, o desde PowerShell:
#   powershell -ExecutionPolicy Bypass -File .\iniciar.ps1
# Las credenciales viven solo en este proceso: no se guardan en ningún archivo.
Set-Location -Path $PSScriptRoot

$py = $null
if (Get-Command py -ErrorAction SilentlyContinue) { $py = @("py", "-3") }
if (-not $py -and (Get-Command python -ErrorAction SilentlyContinue)) { $py = @("python") }
if (-not $py) { Write-Host "No encontré Python. Instalalo desde python.org (3.9 o más nuevo)."; exit 1 }
$exe = $py[0]
$extra = @($py | Select-Object -Skip 1)
& $exe @extra -c "import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)"
if ($LASTEXITCODE -ne 0) { Write-Host "Hace falta Python 3.9 o más nuevo."; exit 1 }

Write-Host ""
Write-Host "Brújula: backend del simulador"
Write-Host "  1) Demo: broker simulado, sin credenciales"
Write-Host "  2) Simulador, solo mirar: no manda órdenes"
Write-Host "  3) Simulador con órdenes: solo si la organización confirmó la cuenta"
$modo = Read-Host "Elegí 1, 2 o 3"

$env:IOL_ALLOW_ORDERS = "0"
if ($modo -eq "2" -or $modo -eq "3") {
    $env:IOL_MODE = "api"
    $env:IOL_USERNAME = Read-Host "Usuario de IOL"
    $secure = Read-Host "Clave de IOL (no se muestra)" -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { $env:IOL_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
    if ($modo -eq "3") {
        $ok = Read-Host "¿La organización confirmó que la cuenta está en el simulador? (si/no)"
        if (@("si", "sí", "s") -contains $ok.Trim().ToLower()) { $env:IOL_ALLOW_ORDERS = "1" } else { Write-Host "Arranco sin órdenes." }
    }
} else {
    $env:IOL_MODE = "mock"
}

& $exe @extra server.py --abrir
Remove-Item Env:IOL_PASSWORD -ErrorAction SilentlyContinue
