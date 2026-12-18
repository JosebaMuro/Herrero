<#
.SYNOPSIS
  Instala Efesto para la terminal y el modo servidor en Windows 10/11 y Windows Server
  2019, 2022 y 2025 (también Server Core, sin escritorio).

.DESCRIPTION
  Copia herrero-tui.exe y lo que necesita (ONNX Runtime, FreeLLMAPI, fuentes de los PDF) a
  -Destino, lo añade al PATH y, con -Servicio, lo deja como servicio de Windows («Efesto»)
  que sirve la web y la API en -Puerto para usarlo desde otros equipos de la red.

.EXAMPLE
  # Solo la terminal (herrero-tui en el PATH)
  powershell -ExecutionPolicy Bypass -File .\instalar-herrero-windows.ps1

.EXAMPLE
  # Servidor para toda la red, con clave, abriendo el cortafuegos y bajando los modelos de IA
  powershell -ExecutionPolicy Bypass -File .\instalar-herrero-windows.ps1 -Servicio -Escuchar 0.0.0.0 -Puerto 8080 -Clave "cambia-esto" -Cortafuegos -Modelos

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\instalar-herrero-windows.ps1 -Desinstalar
#>
[CmdletBinding()]
param(
  [string]$Destino = "$env:ProgramFiles\Herrero",
  [string]$Datos = "$env:ProgramData\Herrero",
  [switch]$Servicio,
  [int]$Puerto = 8080,
  [string]$Escuchar = '127.0.0.1',
  [string]$Clave = '',
  [switch]$Cortafuegos,
  [switch]$Modelos,
  [switch]$SinIA,
  [switch]$Desinstalar
)
$ErrorActionPreference = 'Stop'
$origen = $PSScriptRoot
$svcExe = Join-Path $Destino 'herrero-servicio.exe'

function Test-Admin {
  $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
  return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Add-MachinePath([string]$dir) {
  $path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
  if (($path -split ';') -notcontains $dir) {
    [Environment]::SetEnvironmentVariable('Path', ($path.TrimEnd(';') + ';' + $dir), 'Machine')
  }
}
function Remove-MachinePath([string]$dir) {
  $path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
  $rest = ($path -split ';') | Where-Object { $_ -and $_ -ne $dir }
  [Environment]::SetEnvironmentVariable('Path', ($rest -join ';'), 'Machine')
}
function Stop-HerreroService {
  # «Herrero» es el nombre del servicio antes del cambio de nombre a Efesto: se quita también.
  if (Get-Service -Name 'Herrero' -ErrorAction SilentlyContinue) {
    Stop-Service -Name 'Herrero' -Force -ErrorAction SilentlyContinue
    sc.exe delete Herrero | Out-Null
    Start-Sleep -Seconds 2
  }
  if (Get-Service -Name 'Efesto' -ErrorAction SilentlyContinue) {
    if (Test-Path $svcExe) {
      & $svcExe stop 2>$null | Out-Null
      & $svcExe uninstall 2>$null | Out-Null
    } else {
      Stop-Service -Name 'Efesto' -Force -ErrorAction SilentlyContinue
      sc.exe delete Efesto | Out-Null
    }
    Start-Sleep -Seconds 2
  }
}

if (-not (Test-Admin)) {
  Write-Error 'Abre PowerShell como administrador (hace falta para instalar en Archivos de programa y crear el servicio).'
  exit 1
}

if ($Desinstalar) {
  Stop-HerreroService
  Get-NetFirewallRule -DisplayName 'Efesto (servidor)', 'Herrero (servidor)' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
  Remove-MachinePath $Destino
  if (Test-Path $Destino) { Remove-Item -Recurse -Force $Destino }
  Write-Host "Efesto desinstalado. Los datos (proyectos, precios y modelos) siguen en $Datos."
  exit 0
}

if (-not (Test-Path (Join-Path $origen 'herrero-tui.exe'))) {
  Write-Error "No encuentro herrero-tui.exe junto a este script ($origen). Descomprime el ZIP entero y ejecuta el script desde esa carpeta."
  exit 1
}

Write-Host "Instalando Efesto en $Destino"
Stop-HerreroService
New-Item -ItemType Directory -Force -Path $Destino | Out-Null
if ((Resolve-Path $origen).Path -ne (Resolve-Path $Destino).Path) {
  Copy-Item -Path (Join-Path $origen '*') -Destination $Destino -Recurse -Force
}
Add-MachinePath $Destino
$env:Path = $env:Path + ';' + $Destino

$dirModelos = Join-Path $Datos 'modelos'
$datosDir = Join-Path $Datos 'datos'
$config = Join-Path $Datos 'config'
foreach ($d in @($Datos, $dirModelos, $datosDir, $config)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
[Environment]::SetEnvironmentVariable('HERRERO_MODELOS', $dirModelos, 'Machine')
$env:HERRERO_MODELOS = $dirModelos

$tui = Join-Path $Destino 'herrero-tui.exe'
& $tui --ayuda | Select-Object -First 1
if ($LASTEXITCODE -ne 0) { Write-Error 'herrero-tui.exe no arranca (¿falta el Visual C++ Redistributable?)'; exit 1 }

if ($Modelos) {
  Write-Host 'Descargando los modelos de IA local (comprensión y razonamiento, unos 600 MB)...'
  & $tui --descargar-modelos --modelos $dirModelos
}

if ($Servicio) {
  if (-not (Test-Path $svcExe)) { Write-Error 'Falta herrero-servicio.exe (WinSW) en el paquete.'; exit 1 }
  $iaArg = ''
  if ($SinIA) { $iaArg = ' --sin-ia' }
  $claveXml = [Security.SecurityElement]::Escape($Clave)
  $xml = @"
<service>
  <id>Efesto</id>
  <name>Efesto (servidor)</name>
  <description>Efesto, oficina técnica de estructuras metálicas: web y API en el puerto $Puerto.</description>
  <executable>%BASE%\herrero-tui.exe</executable>
  <arguments>--servidor --puerto $Puerto --escuchar $Escuchar$iaArg</arguments>
  <env name="HERRERO_CLAVE" value="$claveXml"/>
  <env name="HERRERO_DATOS" value="$datosDir"/>
  <env name="HERRERO_MODELOS" value="$dirModelos"/>
  <env name="HERRERO_CONFIG" value="$config"/>
  <workingdirectory>%BASE%</workingdirectory>
  <startmode>Automatic</startmode>
  <onfailure action="restart" delay="10 sec"/>
  <onfailure action="restart" delay="30 sec"/>
  <resetfailure>1 hour</resetfailure>
  <logpath>$Datos\logs</logpath>
  <log mode="roll-by-size"><sizeThreshold>10240</sizeThreshold><keepFiles>5</keepFiles></log>
</service>
"@
  $xmlPath = Join-Path $Destino 'herrero-servicio.xml'
  [IO.File]::WriteAllText($xmlPath, $xml, (New-Object Text.UTF8Encoding($false)))
  # la clave va en el XML: que solo lo lean los administradores y el sistema
  icacls $xmlPath /inheritance:r /grant:r '*S-1-5-32-544:F' '*S-1-5-18:F' | Out-Null
  & $svcExe install
  if ($LASTEXITCODE -ne 0) { Write-Error 'No se pudo crear el servicio'; exit 1 }
  & $svcExe start
  if ($Cortafuegos) {
    Get-NetFirewallRule -DisplayName 'Efesto (servidor)', 'Herrero (servidor)' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    New-NetFirewallRule -DisplayName 'Efesto (servidor)' -Direction Inbound -Protocol TCP -LocalPort $Puerto -Action Allow -Profile Domain,Private | Out-Null
  }
  $url = "http://127.0.0.1:$Puerto/"
  $ok = $false
  for ($i = 0; $i -lt 30 -and -not $ok; $i++) {
    Start-Sleep -Seconds 1
    try { Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 3 | Out-Null; $ok = $true } catch {}
  }
  if (-not $ok) { Write-Error "El servicio no responde en $url (mira $Datos\logs)"; exit 1 }
  $donde = $url
  if ($Escuchar -eq '0.0.0.0') { $donde = "http://$($env:COMPUTERNAME):$Puerto/" }
  Write-Host "Servicio «Efesto» en marcha: $donde"
  if (-not $Clave -and $Escuchar -ne '127.0.0.1') { Write-Warning 'Sin -Clave: cualquiera en la red puede usarlo.' }
}

Write-Host ''
Write-Host 'Listo. Abre una terminal nueva y escribe:  herrero-tui'
Write-Host 'Ayuda de la línea de órdenes:              herrero-tui --ayuda'
