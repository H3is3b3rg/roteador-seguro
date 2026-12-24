#requires -Version 5.1
# Gera o RoteadorSeguro.exe usando só o que já vem no Windows. Não baixa nada.
[CmdletBinding()] param([string]$Destino)

$ErrorActionPreference = 'Stop'
$aqui = $PSScriptRoot; $raiz = Split-Path $aqui
if (-not $Destino) { $Destino = Join-Path $raiz 'RoteadorSeguro.exe' }

function Novo-Icone([string]$Arquivo) {
  Add-Type -AssemblyName System.Drawing
  $pngs = foreach ($t in 16, 24, 32, 48, 64, 256) {
    $b = New-Object Drawing.Bitmap $t, $t; $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'; $g.ScaleTransform($t / 32, $t / 32)
    $caixa = { param($x, $y, $l, $a, $r, $cor) $p = New-Object Drawing.Drawing2D.GraphicsPath; $d = $r * 2
      $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $l - $d, $y, $d, $d, 270, 90); $p.AddArc($x + $l - $d, $y + $a - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $a - $d, $d, $d, 90, 90); $p.CloseFigure()
      $g.FillPath((New-Object Drawing.SolidBrush ([Drawing.ColorTranslator]::FromHtml($cor))), $p) }
    & $caixa 0 0 32 32 7 '#0e5362'
    & $caixa 7.5 5 3 14 1.5 '#b9d6d6'; & $caixa 21.5 5 3 14 1.5 '#b9d6d6'
    & $caixa 4 15 24 10.5 3.5 '#eef3f1'; & $caixa 8 18.7 7 3.4 1.7 '#21c06b'
    $m = New-Object IO.MemoryStream; $b.Save($m, [Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $b.Dispose(); [pscustomobject]@{ T=$t; B=$m.ToArray() }
  }
  $s = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $s
  $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$pngs.Count); $pos = 6 + 16 * $pngs.Count
  foreach ($p in $pngs) { $w.Write([byte]($p.T % 256)); $w.Write([byte]($p.T % 256)); $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$p.B.Length); $w.Write([uint32]$pos); $pos += $p.B.Length }
  foreach ($p in $pngs) { $w.Write($p.B) }
  [IO.File]::WriteAllBytes($Arquivo, $s.ToArray())
}

$ico = Join-Path $aqui 'icone.ico'; if (-not (Test-Path -LiteralPath $ico)) { Novo-Icone $ico }
$net = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'; if (-not (Test-Path $net)) { $net = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319' }
$arg = @('/nologo', '/target:winexe', '/platform:anycpu', '/optimize+', '/warnaserror+', '/codepage:65001', "/out:$Destino", "/win32icon:$ico", "/win32manifest:$aqui\programa.manifest"
  "/reference:$([psobject].Assembly.Location)", '/reference:System.Windows.Forms.dll'
  "/resource:$raiz\RoteadorSeguro.ps1,RoteadorSeguro.ps1", "/resource:$aqui\demonstracao.ps1,demonstracao.ps1", "/resource:$aqui\index.html,index.html")
foreach ($n in 'aparelhos', 'fabricantes', 'operadoras', 'alertas') { $arg += "/resource:$raiz\dados\$n.csv,$n.csv" }
& "$net\csc.exe" @arg "$aqui\Programa.cs"
if ($LASTEXITCODE) { throw "O compilador falhou (código $LASTEXITCODE)." }
$i = Get-Item -LiteralPath $Destino
"$($i.FullName)  $([int]($i.Length / 1KB)) KB"
"SHA-256 $((Get-FileHash -LiteralPath $Destino -Algorithm SHA256).Hash.ToLower())"
