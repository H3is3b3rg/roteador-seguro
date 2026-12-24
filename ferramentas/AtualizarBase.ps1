#requires -Version 5.1
<#
  Gera dados\aparelhos.csv e dados\fabricantes.csv a partir de fontes públicas:
  - Anatel, dados abertos, produtos homologados (Creative Commons Atribuição)
  - IEEE, registro público de prefixos MAC (OUI)
  Só para quem mantém o projeto. Quem usa o verificador não precisa rodar isto.
#>
param([string]$Temp = (Join-Path $env:TEMP 'roteador-seguro-base'), [switch]$UsarBaixados)
$ErrorActionPreference = 'Stop'
$destino = Join-Path $PSScriptRoot '..\dados'
New-Item -ItemType Directory -Force $Temp, $destino | Out-Null
$zip = Join-Path $Temp 'p.zip'; $csv = Join-Path $Temp 'p.csv'; $oui = Join-Path $Temp 'oui.csv'
if (-not $UsarBaixados) {
  curl.exe -s -S -L -f --retry 3 -o $zip 'https://www.anatel.gov.br/dadosabertos/paineis_de_dados/certificacao_de_produtos/produtos_certificados.zip'; if ($LASTEXITCODE) { throw 'Falha ao baixar a base da Anatel.' }
  curl.exe -s -S -L -f --retry 3 -o $oui 'https://standards-oui.ieee.org/oui/oui.csv'; if ($LASTEXITCODE) { throw 'Falha ao baixar a base do IEEE.' }
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [IO.Compression.ZipFile]::OpenRead($zip)
try { [IO.Compression.ZipFileExtensions]::ExtractToFile(($z.Entries | Where-Object { $_.FullName -match '\.csv$' } | Select-Object -First 1), $csv, $true) } finally { $z.Dispose() }

# Marca curta <- nome do fabricante ou do solicitante. M = marca mista: exige padrão de roteador no modelo.
$marcas = @(
  @{ R='mercusys'; N='Mercusys' }, @{ R='tp-?link'; N='TP-Link' }, @{ R='d-link'; N='D-Link' }, @{ R='tenda tech'; N='Tenda' }
  @{ R='cisco.*linksys|linksys'; N='Linksys' }, @{ R='belkin'; N='Belkin' }, @{ R='netgear'; N='Netgear' }, @{ R='zyxel'; N='Zyxel' }, @{ R='mitrastar'; N='MitraStar' }
  @{ R='askey'; N='Askey' }, @{ R='sagemcom'; N='Sagemcom' }, @{ R='technicolor|vantiva|thomson'; N='Technicolor' }, @{ R='arris|gic international|general instrument'; N='Arris' }
  @{ R='kaon'; N='Kaon' }, @{ R='humax'; N='Humax' }, @{ R='sercomm'; N='Sercomm' }, @{ R='fiberhome'; N='FiberHome' }, @{ R='sdmc'; N='SDMC' }, @{ R='sei robotics'; N='SEI' }
  @{ R='compal'; N='CBN' }, @{ R='hitron'; N='Hitron' }, @{ R='mikrotik'; N='MikroTik' }, @{ R='totolink|zioncom'; N='Totolink' }, @{ R='edimax'; N='Edimax' }, @{ R='trendnet'; N='Trendnet' }
  @{ R='comtrend'; N='Comtrend' }, @{ R='arcadyan'; N='Arcadyan' }, @{ R='cudy'; N='Cudy' }, @{ R='wavlink|winstars'; N='Wavlink' }, @{ R='ruijie'; N='Ruijie' }, @{ R='greatek'; N='Greatek' }
  @{ R='c-data'; N='C-Data' }, @{ R='v-?solution|vsol'; N='V-SOL' }, @{ R='parks'; N='Parks' }, @{ R='blu-castle'; N='Blu-Castle' }, @{ R='tianyi comheart|t&w'; N='T&W' }, @{ R='draytek'; N='DrayTek' }
  @{ R='gongjin'; N='Gongjin' }, @{ R='calix'; N='Calix' }, @{ R='dasan|zhone'; N='DZS' }, @{ R='cameo'; N='Cameo' }, @{ R='xgtec'; N='XGTEC' }, @{ R='chima'; N='Chima' }
  @{ R='intelbras'; N='Intelbras'; M='^(TWIBI|RX ?\d|RF ?1200|RG ?1200|RE ?1200|ACTION|IWR|IWE|WRN|WRG|WIN|HOTSPOT|GKM|GWM|W[4-7]-|WI-?FORCE|ONT|ONU|\d{3,4} ?[GWR]|NCLOUD|LINK ?ONE|NPLUG)' }
  @{ R='multilaser'; N='Multilaser'; M='^(RE\d{3}|AC1200|ZTE|F6|H1\d\d|ONU|ONT)' }
  @{ R='huawei'; N='Huawei'; M='(HG\d|EG8|WS\d{3,4}|WIFI (AX|BE|MESH)|\bAX\d|\bB\d{3}|K56|OPTIXSTAR|ECHOLIFE)' }
  @{ R='zte'; N='ZTE'; M='(ZXHN|ZXA|^H\d{3,4}|^F\d{3,4}|^MF2|^Z1320|^MC8|^ZXV10 [WH])' }
  @{ R='nokia|alcatel'; N='Nokia'; M='(^G-?\d|^HA-|BEACON|^I-\d|^7368|FASTMILE)' }
  @{ R='motorola'; N='Motorola'; M='^(SVG|SBG|SBV|SB\d|MR\d|MG\d|MB\d{4}$|SURF)' }
  @{ R='asustek|asus '; N='ASUS'; M='^(RT-|GT-|TUF-(AX|BE)|DSL-|ZENWIFI|XT|XD|BLUE CAVE|4G-|EBG|ROG RAPTURE)' }
  @{ R='xiaomi'; N='Xiaomi'; M='(ROUTER|MESH|^R[ABCDMNP]\d|^R\d|^DVB\d)' }
  @{ R='ubiquiti'; N='Ubiquiti'; M='(AFI|AMPLIFI|UDM|UDR|UX|UAP|U6|U7|UNIFI|AIRCUBE|ACB|AIRROUTER|LTU|LOCO|NANO|LITEBEAM|EDGEROUTER)' }
  @{ R='elsys'; N='Elsys'; M='(EPR|AMPLI|LINK|ROUT|ONU|ONT)' }, @{ R='oiw'; N='OIW' }, @{ R='tellescom'; N='Tellescom'; M='(NE\d|TG|ON[UT]|RO)' }
)
$fora = '(?i)^(TL-W[ND]\d|TL-(PA|WPA|SM|SL|SG)|TC\d\d|TX\d+U|T\d+U|T[23]U|UB\d|DWA-|DCS-|DSP-|DCH-|DGE-|GW-\d|EW-7\d|TEW-6\d\dUB|U\d{1,2}$|W311|E\d{4}$)|ARCHER T|TAPO|KASA|USB|CAMERA|C[ÂA]MERA|BLUETOOTH|M[ÓO]DULO|HEADSET'
$fixo = '^(ONT|ONU) |Cable Modem|^Modem Digital XDSL'

$cab = 'dt','num','sol','cnpj','cct','dcct','val','cs','sit','cr','sreq','fab','mod','com','cat','tipo','ant','atv','pais','uit','iso'
$saida = @{}
Import-Csv $csv -Delimiter ';' -Encoding UTF8 -Header $cab | Select-Object -Skip 1 | ForEach-Object {
  if ($_.num -notmatch '^\d{12}$' -or -not $_.mod) { return }
  $eFixo = $_.tipo -match $fixo
  if (-not $eFixo -and $_.tipo -notmatch 'Radia..o Restrita|Redes Locais') { return }
  $m = $null; foreach ($x in $marcas) { if ("$($_.fab)" -match "(?i)$($x.R)") { $m = $x; break } }
  if (-not $m) { foreach ($x in $marcas) { if ("$($_.sol)" -match "(?i)$($x.R)") { $m = $x; break } } }
  $mod = ($_.mod -replace '[\p{C};"]', ' ' -replace '\s+', ' ').Trim(' ', ',')
  if (-not $eFixo -and (-not $m -or $mod -match $fora -or ($m.M -and "$mod" -notmatch "(?i)$($m.M)"))) { return }
  $marca = if ($m) { $m.N } else { ($_.fab -replace '[\p{C};"]', ' ' -replace '\s+', ' ').Trim() }
  if ($marca.Length -gt 40) { $marca = $marca.Substring(0, 40).Trim() }
  $outros = (($_.com -replace '[\p{C};"]', ' ') -split ',' | ForEach-Object { ($_ -replace '\s+', ' ').Trim() } | Where-Object { $_ -and $_ -ne $mod -and $_ -match '\d' -and $_.Length -le 40 } | Select-Object -Unique -First 8) -join '|'
  $tipo = if ($_.tipo -match 'Cable') { 'cabo' } elseif ($_.tipo -match 'XDSL') { 'adsl' } elseif ($eFixo) { 'fibra' } else { 'wifi' }
  $k = "$($_.num)|$($mod.ToUpper())"
  if ($saida[$k]) { if ($saida[$k].tipo -eq 'wifi') { $saida[$k].tipo = $tipo }; return }
  $saida[$k] = [pscustomobject]@{ homologacao=$_.num; marca=$marca; modelo=$mod; outros=$outros; tipo=$tipo }
}
$linhas = @('homologacao;marca;modelo;outros;tipo') + @($saida.Values | Sort-Object marca, modelo, homologacao | ForEach-Object { "$($_.homologacao);$($_.marca);$($_.modelo);$($_.outros);$($_.tipo)" })
[IO.File]::WriteAllText((Join-Path $destino 'aparelhos.csv'), ($linhas -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding $true))

$fab = @('prefixo;marca')
$fab += Import-Csv $oui | ForEach-Object {
  $o = $_.'Organization Name'; foreach ($x in $marcas) { if ($o -match "(?i)$($x.R)") { "$($_.Assignment);$($x.N)"; break } }
} | Sort-Object -Unique
[IO.File]::WriteAllText((Join-Path $destino 'fabricantes.csv'), ($fab -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding $true))
"aparelhos: $($linhas.Count - 1) | fabricantes: $($fab.Count - 1) prefixos"
