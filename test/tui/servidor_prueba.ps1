<#
  Prueba del modo servidor de Herrero (web + API) contra una URL: lo usan el CI de Windows
  (herrero-tui --servidor a mano y como servicio instalado en Windows Server) y se puede usar
  a mano tras instalar:  powershell -File servidor_prueba.ps1 -Url http://127.0.0.1:8080 -Clave CLAVE
  Funciona en Windows PowerShell 5.1 (el de Windows Server) y en PowerShell 7.
#>
param([string]$Url = 'http://127.0.0.1:8080', [string]$Clave = '')
$ErrorActionPreference = 'Stop'
$h = @{}
if ($Clave) { $h['Authorization'] = "Bearer $Clave" }
function Post([string]$path, $obj) {
  $bytes = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 5 -Compress))
  Invoke-RestMethod -Method Post -Uri "$Url/api/$path" -Headers $h -ContentType 'application/json; charset=utf-8' -Body $bytes
}
function Fail([string]$m) { Write-Host "FALLO: $m"; exit 1 }

$page = Invoke-WebRequest -UseBasicParsing -Uri "$Url/"
if ($page.Content -notmatch 'HERRERO') { Fail 'la página web no responde' }
if ($Clave) {
  try { Invoke-RestMethod -Uri "$Url/api/estado" | Out-Null; Fail 'la API responde sin clave' } catch {
    if ($_.Exception.Response.StatusCode.value__ -ne 401) { Fail "sin clave debería dar 401: $_" }
  }
}
$estado = Invoke-RestMethod -Uri "$Url/api/estado" -Headers $h
Write-Host "Servidor: Herrero $($estado.version) en $($estado.sistema)"
$f = Post 'entender' @{ texto = 'marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada'; ia = $false }
if ($f.tipologia -ne 'marquesina') { Fail "tipología $($f.tipologia)" }
$r = Post 'calcular' @{ id = $f.id; cambios = @{ height = '3,1'; finish = 'lacado' } }
$alto = $r.ficha | Where-Object { $_.campo -eq 'height' }
if ($alto.valor -ne '3,10 m' -or $alto.origen -ne 'cambiado por ti') { Fail "la corrección de la ficha no se aplicó: $($alto | ConvertTo-Json -Compress)" }
if ($r.resultado.despiece.Count -lt 3) { Fail 'despiece vacío' }
if ($r.resultado.presupuesto.lineas.Count -lt 3) { Fail 'presupuesto vacío' }
if ($r.resultado.corte.Count -lt 2) { Fail 'plan de corte vacío' }
Write-Host ("Calculado: {0} kg de acero, {1} piezas, {2} soldaduras, eta max {3:N2}" -f [math]::Round($r.resultado.resumen.acero_kg), $r.resultado.despiece.Count, $r.resultado.soldaduras.Count, $r.resultado.resumen.eta_max)
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('herrero-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
foreach ($x in $r.ficheros) {
  $out = Join-Path $tmp $x.nombre
  Invoke-WebRequest -UseBasicParsing -Uri ($Url + $x.url) -Headers $h -OutFile $out
  $len = (Get-Item $out).Length
  $head = [IO.File]::ReadAllBytes($out)[0..3]
  if ($len -lt 100) { Fail "$($x.nombre) vacío ($len bytes)" }
  if ($x.nombre -like '*.pdf' -and ([Text.Encoding]::ASCII.GetString($head) -ne '%PDF')) { Fail "$($x.nombre) no es un PDF" }
  if ($x.nombre -like '*.png' -and $head[1] -ne 0x50) { Fail "$($x.nombre) no es un PNG" }
  Write-Host ("  {0,-28} {1,9:N0} bytes" -f $x.nombre, $len)
}
$g = Post 'proyectos' @{ id = $r.id; nombre = 'Prueba del servidor'; cliente = 'CI' }
$lista = Invoke-RestMethod -Uri "$Url/api/proyectos" -Headers $h
if (-not ($lista.proyectos | Where-Object { $_.id -eq $g.proyecto })) { Fail 'el proyecto guardado no aparece' }
$abierto = Invoke-RestMethod -Uri "$Url/api/proyectos/$($g.proyecto)" -Headers $h
if ($abierto.proyecto.nombre -ne 'Prueba del servidor') { Fail 'no se pudo abrir el proyecto' }
Invoke-RestMethod -Method Delete -Uri "$Url/api/proyectos/$($g.proyecto)" -Headers $h | Out-Null
$cat = Invoke-RestMethod -Uri "$Url/api/catalogo?q=hea%20200" -Headers $h
if (-not ($cat.series.perfiles | Where-Object { $_.nombre -eq 'HEA 200' })) { Fail 'el catálogo no encuentra HEA 200' }
Remove-Item -Recurse -Force $tmp
Write-Host "Servidor OK: web, ficha corregida, cálculo, $($r.ficheros.Count) ficheros, proyectos y catálogo."
