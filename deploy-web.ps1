# Compila la version web de Flutter y la despliega en Vercel (finanzas-web).
#
# Uso (desde la carpeta del proyecto):
#   .\deploy-web.ps1            -> compila y publica en produccion
#   .\deploy-web.ps1 -Preview   -> publica una URL de prueba (no toca produccion)
#   .\deploy-web.ps1 -SkipBuild -> publica lo que ya hay en build/web
#
# Si Windows bloquea el script:
#   powershell -ExecutionPolicy Bypass -File .\deploy-web.ps1

param(
    [switch]$Preview,
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'

$ApiBaseUrl  = 'https://finanzas-jj.vercel.app'
$ProjectName = 'finanzas-web'

$root      = $PSScriptRoot
$webOut    = Join-Path $root 'build\web'
$linkDir   = Join-Path $webOut '.vercel'
# Copia del enlace al proyecto de Vercel fuera de build/ (flutter clean la borra).
$linkBackup = Join-Path $root '.vercel-web'

function Assert-Command($name, $hint) {
    if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
        throw "No se encontro '$name'. $hint"
    }
}

function Invoke-Step($description, [scriptblock]$block) {
    Write-Host ""
    Write-Host "==> $description" -ForegroundColor Cyan
    & $block
    if ($LASTEXITCODE -ne 0) { throw "Fallo: $description (codigo $LASTEXITCODE)" }
}

Assert-Command 'flutter' 'Instala Flutter o agregalo al PATH.'
Assert-Command 'vercel'  'Instalalo con: npm i -g vercel  (y luego: vercel login)'

Push-Location $root
try {
    if (-not $SkipBuild) {
        Invoke-Step 'Compilando version web (release)' {
            flutter build web --release "--dart-define=API_BASE_URL=$ApiBaseUrl"
        }
    }

    if (-not (Test-Path (Join-Path $webOut 'index.html'))) {
        throw "No existe build\web\index.html. Ejecuta sin -SkipBuild."
    }

    # Mantener el enlace con el proyecto de Vercel entre compilaciones.
    if (Test-Path (Join-Path $linkDir 'project.json')) {
        Copy-Item $linkDir $linkBackup -Recurse -Force
    } elseif (Test-Path (Join-Path $linkBackup 'project.json')) {
        Copy-Item $linkBackup $linkDir -Recurse -Force
    } else {
        Invoke-Step "Enlazando con el proyecto de Vercel '$ProjectName'" {
            vercel link --cwd $webOut --project $ProjectName --yes
        }
        Copy-Item $linkDir $linkBackup -Recurse -Force
    }

    $deployArgs = @('deploy', '--cwd', $webOut, '--yes')
    if (-not $Preview) { $deployArgs += '--prod' }

    $target = 'produccion'
    if ($Preview) { $target = 'vista previa' }
    Invoke-Step "Desplegando en Vercel ($target)" {
        vercel @deployArgs
    }

    Write-Host ""
    Write-Host "Listo. Recarga la pagina (o cierra y abre la PWA) para ver los cambios." -ForegroundColor Green
}
finally {
    Pop-Location
}
