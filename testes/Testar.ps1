#requires -Version 5.1
# Testes do Roteador Seguro. Precisa de internet para os testes de certificado.
# Sem -Parte roda tudo. As partes são independentes e podem rodar ao mesmo tempo, cada uma em um processo.
param([ValidateSet('modelos', 'portas', 'dns', 'upnp', 'defesa', 'janela')][string[]]$Parte = @('modelos', 'portas', 'dns', 'upnp', 'defesa', 'janela'))
. (Join-Path $PSScriptRoot '..\RoteadorSeguro.ps1')
$script:Falhas = 0; $script:Raiz = Join-Path $PSScriptRoot '..'
function Conferir([string]$Nome, $Obtido, $Esperado) {
  if ("$Obtido" -ceq "$Esperado") { Write-Host "ok    $Nome" } else { $script:Falhas++; Write-Host "FALHA $Nome | esperado [$Esperado] obtido [$Obtido]" -ForegroundColor Red }
}

if ($Parte -contains 'modelos') {
# Wi-Fi, em português e inglês
$w = { param($a, $c) (Avaliar-Wifi "    SSID : x`n    Autenticação         : $a`n    Codificação          : $c`n").Nivel }
Conferir 'wifi WPA3' (& $w 'WPA3-Personal' 'CCMP') 'ok'
Conferir 'wifi WPA2' (& $w 'WPA2-Personal' 'CCMP') 'ok'
Conferir 'wifi WPA2 TKIP' (& $w 'WPA2-Personal' 'TKIP') 'atencao'
Conferir 'wifi WPA' (& $w 'WPA-Personal' 'TKIP') 'critico'
Conferir 'wifi WEP' (& $w 'Aberta' 'WEP') 'critico'
Conferir 'wifi aberto pt' (& $w 'Aberta' 'Nenhuma') 'critico'
Conferir 'wifi aberto en' (Avaliar-Wifi "    Authentication         : Open`n    Cipher                 : None").Nivel 'critico'
Conferir 'wifi aberto com cifra (OWE) continua sem senha' (& $w 'OWE' 'CCMP') 'atencao'
Conferir 'wifi ilegivel' (Avaliar-Wifi 'acesso negado').Nivel 'sem'

# Modelos: acerta o que deve e não confunde nomes parecidos
Carregar-Base
Conferir 'base carregada' ($script:Numeros.Count -gt 2000 -and $script:Prefixos.Count -gt 3000 -and $script:Alertas.Count -gt 10) 'True'
$m = { param($t) (Get-Pior @(Avaliar-Modelo @{ Texto=$t; Exibir=$t; Aparelho=$null; Operadora=@() } 'roteador')) }
Conferir 'modelo sem suporte' (& $m 'D-Link DIR-850L') 'critico'
Conferir 'modelo com aviso' (& $m 'TP-Link Archer AX21') 'atencao'
Conferir 'modelo WR841N' (& $m 'TL-WR841N') 'atencao'
Conferir 'modelo Tenda' (& $m 'Tenda AC10') 'atencao'
Conferir 'parecido DIR-6000' (& $m 'DIR-6000') 'sem'
Conferir 'parecido Archer C70' (& $m 'Archer C70') 'sem'
Conferir 'parecido Tenda AC1000' (& $m 'Tenda AC1000') 'sem'
Conferir 'fim de vida DIR-819' (& $m 'D-Link DIR-819') 'critico'
Conferir 'fim de vida DIR-859' (& $m 'D-Link DIR-859') 'critico'
Conferir 'fim de vida DIR-610N' (& $m 'D-Link DIR-610N') 'critico'
Conferir 'fim de vida DIR-810L' (& $m 'D-Link DIR-810L') 'critico'
Conferir 'aviso DIR-868L' (& $m 'D-Link DIR-868L') 'atencao'
Conferir 'aviso DIR-615' (& $m 'D-Link DIR-615') 'atencao'
Conferir 'parecido DIR-6150' (& $m 'DIR-6150') 'sem'
Conferir 'todo alerta tem fonte e padrao valido' (@($script:Alertas | Where-Object { $valido = try { [bool](New-Object regex $_.padrao) } catch { $false }; -not $valido -or -not $_.fonte -or $_.sem_suporte -notin 'sim', 'nao' }).Count) 0
$e = { param($t) $a = Buscar-Etiqueta $t; if ($a) { "$($a.marca) $($a.modelo) $(Get-AnoAprovacao $a)" } }
Conferir 'etiqueta numero antigo' (& $e 'Anatel 2562-11-1699') 'Motorola SVG1202 2011'
Conferir 'etiqueta numero novo' (& $e '02562-11-01699') 'Motorola SVG1202 2011'
Conferir 'etiqueta 12 digitos' (& $e '043841601931') 'D-Link DIR-819 2016'
Conferir 'etiqueta modelo solto' (& $e 'dir 819') 'D-Link DIR-819 2016'
Conferir 'etiqueta inexistente' (& $e '99999-99-99999') ''
Conferir 'modelo com nome comercial' ((Buscar-Etiqueta 'HG8145V5').marca) 'Huawei'
Conferir 'modelo Sagemcom com arroba' ((Buscar-Etiqueta 'F@st 5670v2').marca) 'Sagemcom'
Conferir 'pagina comum nao vira modelo' ($null -eq (Buscar-Modelo '<html><body style="color:#E3372A">jquery-1.8.3 utf-8 Login 2024 width100 v1.0.6</body></html>')) 'True'
Conferir 'classe de velocidade nao vira modelo' ($null -eq (Buscar-Modelo '<html>Dual band AC1200 router</html>')) 'True'
Conferir 'operadora da Claro' ((Get-Operadora (Buscar-Etiqueta 'SVG1202')) -join ',') 'Claro'
$i = { param($t, $ano) $a = Buscar-Etiqueta $t; Get-Pior @(Avaliar-Modelo @{ Texto=''; Exibir=$t; Aparelho=$a; Operadora=@() } 'roteador' $ano) }
Conferir 'idade 15 anos' (& $i 'SVG1202' 2026) 'atencao'
Conferir 'anterior a 2024' (& $i '14358-22-02501' 2026) $(if (Buscar-Etiqueta '14358-22-02501') { 'dica' } else { 'sem' })
Conferir 'aprovacao recente' (Get-Pior @(Avaliar-Modelo @{ Texto=''; Exibir='x'; Aparelho=[pscustomobject]@{ homologacao='045112501914' }; Operadora=@() } 'roteador' 2026)) 'ok'

# Programas internos antigos, em qualquer marca
$v = { param($t) $a = Avaliar-Servidor @($t) 'roteador'; if ($a) { $a.Nivel } }
Conferir 'RomPager antigo' (& $v 'RomPager/4.07 UPnP/1.0') 'atencao'
Conferir 'RomPager corrigido' (& $v 'RomPager/4.34') ''
Conferir 'libupnp antiga' (& $v 'Linux/2.6, UPnP/1.0, Portable SDK for UPnP devices/1.6.6') 'atencao'
Conferir 'libupnp nova' (& $v 'Linux/4.4, UPnP/1.0, Portable SDK for UPnP devices/1.14.12') ''
Conferir 'servidor comum' (& $v 'WebServer') ''

}

if ($Parte -contains 'portas') {
# Portas: abre uma de verdade neste computador
$l = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $l.Start(); $pt = $l.LocalEndpoint.Port
Conferir 'porta aberta detectada' (@(Test-Portas '127.0.0.1' @($pt)) -join ',') "$pt"
Conferir 'servico mudo' (Test-Servico '127.0.0.1' $pt) 'mudo'
$l.Stop(); Conferir 'porta fechada' (@(Test-Portas '127.0.0.1' @($pt)) -join ',') ''
function Simular([int[]]$Abertas) { Set-Item function:script:Test-Portas ([scriptblock]::Create("@($($Abertas -join ','))")) }
$orig = ${function:Test-Portas}; $origS = ${function:Test-Servico}
Set-Item function:script:Test-Servico { 'respondeu' }
Simular 80, 23; Conferir 'telnet vira critico' (Get-Pior @(Conferir-Portas '192.168.0.1' 'roteador')) 'critico'
Simular 80, 443; Conferir 'so painel fica ok' (Get-Pior @(Conferir-Portas '192.168.0.1' 'roteador')) 'ok'
Simular 80, 23, 64999; Conferir 'controle anula o teste' (Get-Pior @(Conferir-Portas '192.168.0.1' 'roteador')) 'sem'
Simular 80, 21; Set-Item function:script:Test-Servico { 'fechou' }; Conferir 'porta que fecha na cara nao acusa' (Get-Pior @(Conferir-Portas '192.168.0.1' 'roteador')) 'ok'
Set-Item function:script:Test-Portas $orig; Set-Item function:script:Test-Servico $origS

}

if ($Parte -contains 'dns') {
# DNS: certificado verdadeiro, falso, e ausência de falso alarme
$real = @(Resolver-Verdadeiro 'www.bb.com.br')[0]
Conferir 'certificado verdadeiro' (Test-Certificado $real 'www.bb.com.br') 'ok'
Conferir 'certificado de outro site' (Test-Certificado '1.1.1.1' 'www.itau.com.br') 'invalido'
$certo = { param($n) Resolver-Verdadeiro $n }; $nada = { }
Conferir 'dns correto' (Conferir-Dns '192.168.0.1' $certo $nada).Nivel 'ok'
Conferir 'dns sequestrado no roteador' (Conferir-Dns '192.168.0.1' $certo { param($n) if ($n -match 'itau') { '1.1.1.1' } else { Resolver-Verdadeiro $n } }).Nivel 'critico'
Conferir 'dns para dentro da rede' (Conferir-Dns '192.168.0.1' { param($n) if ($n -match 'bb') { '192.168.0.66' } else { Resolver-Verdadeiro $n } } $nada).Nivel 'critico'
Conferir 'sem internet nao acusa' (Conferir-Dns '192.168.0.1' $nada $nada).Nivel 'sem'

# Quem sequestra o DNS também consegue bloquear a Cloudflare: isso nunca pode virar "tudo certo".
$bons = @{}; foreach ($n in $script:Sites) { $bons[$n] = @(Resolver-Verdadeiro $n)[0] }
$origV = ${function:Resolver-Verdadeiro}; Set-Item function:script:Resolver-Verdadeiro { }
Conferir 'dns sequestrado sem poder confirmar' (Conferir-Dns '192.168.0.1' { param($n) if ($n -match 'itau') { '1.1.1.1' } else { $bons[$n] } } $nada).Nivel 'atencao'
Conferir 'dns todo sequestrado sem poder confirmar' (Conferir-Dns '192.168.0.1' { '192.168.0.66' } $nada).Nivel 'atencao'
$script:Vez = 0; Set-Item function:script:Resolver-Verdadeiro { param($n) if (($script:Vez++)) { $bons[$n] } }
Conferir 'uma falha na confirmacao nao desliga as outras' (Conferir-Dns '192.168.0.1' { param($n) if ($n -match 'itau|caixa') { '1.1.1.1' } else { $bons[$n] } } $nada).Nivel 'critico'
$origC = ${function:Test-Certificado}
Set-Item function:script:Resolver-Verdadeiro { param($n) $bons[$n] }; Set-Item function:script:Test-Certificado { param($ip, $n) if ($n -match 'bb|itau|caixa') { 'invalido' } else { 'ok' } }
Conferir 'banco interceptado no endereco verdadeiro' (Conferir-Dns '192.168.0.1' { param($n) $bons[$n] } $nada).Nivel 'atencao'
Set-Item function:script:Test-Certificado { param($ip, $n) if ($ip -eq '203.0.113.9') { 'falhou' } else { 'ok' } }
$umErrado = { param($n) if ($n -match 'itau') { '203.0.113.9' } else { $bons[$n] } }
Conferir 'um banco no endereco errado nao fica verde' (Conferir-Dns '192.168.0.1' $umErrado $nada).Nivel 'sem'
Set-Item function:script:Resolver-Verdadeiro { }
Conferir 'banco sem resposta e sem confirmacao nao fica verde' (Conferir-Dns '192.168.0.1' $umErrado $nada).Nivel 'sem'
Set-Item function:script:Test-Certificado $origC
Set-Item function:script:Resolver-Verdadeiro $origV
$pedidos = New-Object Collections.ArrayList
function Invoke-RestMethod($Uri) { [void]$pedidos.Add([string]$Uri); throw 'bloqueado' }
$null = Resolver-Verdadeiro 'www.bb.com.br'; Remove-Item function:Invoke-RestMethod
Conferir 'confirmacao nao depende do DNS suspeito' ($pedidos.Count -gt 1 -and $pedidos[0] -match '^https://1\.1\.1\.1/') 'True'

}

if ($Parte -contains 'upnp') {
# UPnP
$x = '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:R xmlns:u="urn:x"><NewExternalPort>33890</NewExternalPort><NewProtocol>TCP</NewProtocol><NewInternalPort>3389</NewInternalPort><NewInternalClient>192.168.0.9</NewInternalClient><NewPortMappingDescription>pc</NewPortMappingDescription></u:R></s:Body></s:Envelope>'
$r = Ler-Redirecionamento $x
Conferir 'upnp le entrada' "$($r.Externa)>$($r.Aparelho):$($r.Interna)" '33890>192.168.0.9:3389'
Conferir 'upnp servico sensivel' (Get-Pior @(Avaliar-Upnp @{ Ativo=$true; Portas=@($r) } '192.168.0.1' 'roteador')) 'critico'
$r.Interna = 3074; Conferir 'upnp videogame' (Get-Pior @(Avaliar-Upnp @{ Ativo=$true; Portas=@($r) } '192.168.0.1' 'roteador')) 'atencao'
Conferir 'upnp sem portas' (Get-Pior @(Avaliar-Upnp @{ Ativo=$true; Portas=@() } '192.168.0.1' 'roteador')) 'dica'
Conferir 'upnp redirecionamento desligado nao conta' (Ler-Redirecionamento ($x -replace '<NewInternalClient>', '<NewEnabled>0</NewEnabled><NewInternalClient>')).Ativo 'False'
Conferir 'upnp achado mas ilegivel nao fica verde' (Avaliar-Upnp (Get-DadosUpnp '127.0.0.1' @('http://127.0.0.1:9/x')) '127.0.0.1' 'roteador').Nivel 'sem'
Conferir 'upnp envio barrado conta como falha' (Buscar-Upnp '127.0.0.1' @('256.0.0.1') 100 '256.0.0.1').Falhou 'True'
Conferir 'upnp busca que nem saiu nao fica verde' (Avaliar-Upnp (Get-DadosUpnp '127.0.0.1' @() (Buscar-Upnp 'invalido' @('127.0.0.1') 100).Falhou) '127.0.0.1' 'roteador').Nivel 'sem'
$origH = ${function:Ler-Http}
$igd = '<root><device><deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:1</deviceType><service><serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType><controlURL>/ctl</controlURL></service></device></root>'
Set-Item function:script:Ler-Http { param($Url, $Soap) if (-not $Soap) { [pscustomobject]@{ Status=200; Corpo=$igd } } else { [pscustomobject]@{ Status=401; Corpo='' } } }
Conferir 'upnp lista negada nao diz que nada esta aberto' (Avaliar-Upnp (Get-DadosUpnp '192.168.0.1' @('http://192.168.0.1/d')) '192.168.0.1' 'roteador').Titulo 'Não consegui ler as portas abertas pelo roteador'
Set-Item function:script:Ler-Http { param($Url, $Soap) if (-not $Soap) { return [pscustomobject]@{ Status=200; Corpo=$igd } }; $n = [int][regex]::Match($Soap, 'Index>(\d+)<').Groups[1].Value
  [pscustomobject]@{ Status=200; Corpo="<R><NewExternalPort>$(1000 + $n)</NewExternalPort><NewInternalPort>$(if ($n -eq 70) { 554 } else { 3074 })</NewInternalPort><NewInternalClient>192.168.0.5</NewInternalClient></R>" } }
$d = Get-DadosUpnp '192.168.0.1' @('http://192.168.0.1/d')
Conferir 'upnp ve alem da 64a porta e avisa que a lista foi cortada' "$(Get-Pior @(Avaliar-Upnp $d '192.168.0.1' 'roteador')) $($d.Cortada)" 'critico True'
Set-Item function:script:Ler-Http { param($Url) if ($Url -match 'midia') { [pscustomobject]@{ Status=200; Corpo='<root/>' } } }
Conferir 'upnp uma descricao ilegivel entre duas nao fica verde' (Avaliar-Upnp (Get-DadosUpnp '192.168.0.1' @('http://192.168.0.1/midia', 'http://192.168.0.1/igd')) '192.168.0.1' 'roteador').Nivel 'sem'
Set-Item function:script:Ler-Http $origH
Conferir 'xml com DTD recusado' ($null -eq (Ler-Xml '<!DOCTYPE a [<!ENTITY b SYSTEM "file:///c:/windows/win.ini">]><a>&b;</a>')) 'True'

# Roteador simulado neste computador: descrição UPnP e uma porta de câmera aberta
# Pede uma porta livre ao Windows: as fixas podem estar reservadas.
$l = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $l.Start(); $porta = $l.LocalEndpoint.Port; $l.Stop()
$falso = Start-Job -ArgumentList $porta {
  param($porta)
  $l = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), $porta; $l.Start()
  while ($true) {
    while (-not $l.Pending()) { Start-Sleep -Milliseconds 20 } # Stop-Job não interrompe um Accept parado
    $c = $l.AcceptTcpClient(); $st = $c.GetStream(); $st.ReadTimeout = 1500; $b = New-Object byte[] 8192; $t = ''
    try { do { $n = $st.Read($b, 0, 8192); $t += [Text.Encoding]::ASCII.GetString($b, 0, $n) } while ($n -gt 0 -and ($t -notmatch "`r`n`r`n" -or ($t -match '^POST' -and $t -notmatch '</s:Envelope>'))) } catch { }
    $cod = '200 OK'
    if ($t -match '^GET /desc.xml') { $r = '<?xml version="1.0"?><root xmlns="urn:schemas-upnp-org:device-1-0"><device><deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:1</deviceType><manufacturer>Teste</manufacturer><modelName>DIR-819</modelName><serviceList><service><serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType><controlURL>/ctl</controlURL></service></serviceList></device></root>' }
    elseif ($t -match '<NewPortMappingIndex>0<') { $r = '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:R xmlns:u="urn:x"><NewExternalPort>8554</NewExternalPort><NewProtocol>TCP</NewProtocol><NewInternalPort>554</NewInternalPort><NewInternalClient>192.168.0.50</NewInternalClient><NewPortMappingDescription>cam</NewPortMappingDescription></u:R></s:Body></s:Envelope>' }
    else { $cod = '500 Erro'; $r = '<erro>713</erro>' }
    $o = [Text.Encoding]::UTF8.GetBytes("HTTP/1.1 $cod`r`nContent-Type: text/xml`r`nContent-Length: $($r.Length)`r`nConnection: close`r`n`r`n$r")
    try { $st.Write($o, 0, $o.Length); $st.Flush() } catch { }; $c.Close()
  }
}
$tenta = 0; while (-not (Test-Portas '127.0.0.1' @($porta) 500) -and $tenta++ -lt 40) { Start-Sleep -Milliseconds 250 }
$d = Get-DadosUpnp '127.0.0.1' @("http://127.0.0.1:$porta/desc.xml"); Stop-Job $falso
if (-not $d.Ativo) { Write-Host "Porta $porta, $tenta tentativas. $($falso.ChildJobs[0].Error -join ' ')" }
Remove-Job $falso -Force
Conferir 'simulado: UPnP ativo' $d.Ativo 'True'
Conferir 'simulado: modelo' $d.Modelo 'Teste DIR-819'
Conferir 'simulado: porta da camera' (@($d.Portas | ForEach-Object { "$($_.Externa)>$($_.Aparelho):$($_.Interna)" }) -join ',') '8554>192.168.0.50:554'
Conferir 'simulado: acusa a camera' (Get-Pior @(Avaliar-Upnp $d '127.0.0.1' 'roteador')) 'critico'

}

if ($Parte -contains 'defesa') {
# VPN que divide a rota padrão em duas (OpenVPN): o "modem" seria um aparelho do outro lado do túnel.
$rotaCasa = [pscustomobject]@{ DestinationPrefix='0.0.0.0/0'; NextHop='192.168.0.1'; RouteMetric=0; InterfaceMetric=25; ifIndex=3 }
$rotaVpn = [pscustomobject]@{ DestinationPrefix='0.0.0.0/1'; NextHop='10.8.0.1'; RouteMetric=0; InterfaceMetric=5; ifIndex=9 }
& {
  function Get-NetConnectionProfile { }; function Get-NetAdapter { [pscustomobject]@{ PhysicalMediaType='802.3' } }; function Get-NetIPAddress { [pscustomobject]@{ IPAddress='192.168.0.2' } }
  $rotasTeste = @($rotaCasa); function Get-NetRoute($DestinationPrefix) { $rotasTeste | Where-Object { $_.DestinationPrefix -in $DestinationPrefix } }
  Conferir 'rede de casa sem VPN' (Get-RedeCasa).Roteador '192.168.0.1'
  $rotasTeste = @($rotaCasa, $rotaVpn)
  Conferir 'VPN com rota dividida e recusada' ((Get-RedeCasa).Erro -match 'VPN') 'True'
}

# Aparelho malicioso não trava o programa
$tempo = [Diagnostics.Stopwatch]::StartNew()
$prova = Start-Job -ArgumentList (Resolve-Path "$PSScriptRoot\..\RoteadorSeguro.ps1").Path { param($ps1) . $ps1; Ler-Titulo ('<title>' + ' ' * 200000); Ler-Servidor ("SERVER:" + ' ' * 60000); 'fim' }
$null = Wait-Job $prova -Timeout 20; Conferir 'pagina cheia de espacos nao trava' (@(Receive-Job $prova -ErrorAction SilentlyContinue)[-1]) 'fim'; Stop-Job $prova; Remove-Job $prova -Force
Conferir 'titulo comum' (Ler-Titulo "<title lang='pt'>`n Archer C7 &amp; cia </title>") 'Archer C7 & cia'
Conferir 'servidor comum do UPnP' (Ler-Servidor "HTTP/1.1 200 OK`r`nServer:  Linux/2.6 miniupnpd/1.0 `r`nST: x") 'Linux/2.6 miniupnpd/1.0'
$l = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $l.Start(); $porta = $l.LocalEndpoint.Port; $l.Stop()
$gotas = Start-Job -ArgumentList $porta { param($porta) $l = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), $porta; $l.Start()
  while ($true) { while (-not $l.Pending()) { Start-Sleep -Milliseconds 20 }; $c = $l.AcceptTcpClient(); $st = $c.GetStream(); try { $o = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nConnection: close`r`n`r`n"); $st.Write($o, 0, $o.Length); foreach ($i in 1..40) { $st.WriteByte(65); $st.Flush(); Start-Sleep -Milliseconds 500 } } catch { }; $c.Close() } }
$tenta = 0; while (-not (Test-Portas '127.0.0.1' @($porta) 500) -and $tenta++ -lt 40) { Start-Sleep -Milliseconds 250 }
$tempo.Restart(); $null = Ler-Http "http://127.0.0.1:$porta/" -Prazo 2000; Conferir 'resposta a conta-gotas tem prazo' ($tempo.ElapsedMilliseconds -lt 6000) 'True'
Stop-Job $gotas; Remove-Job $gotas -Force

}

if ($Parte -contains 'janela') {
# Janela: eventos e etiqueta, com a rede de demonstração
& {
  . "$PSScriptRoot\..\programa\demonstracao.ps1"
  function Start-Sleep { }
  $script:Numeros = $null; $eventos = New-Object Collections.ArrayList
  $script:AoAvisar = { param($e) [void]$eventos.Add((ConvertTo-Json -InputObject $e -Depth 6 -Compress | ConvertFrom-Json)) }.GetNewClosure()
  Testar-Casa
  Conferir 'janela: ordem dos testes' ((@($eventos | Where-Object { $_.t -eq 'passo' } | ForEach-Object { $_.teste }) | Select-Object -Unique) -join ',') 'Portas,UPnP,Modelo,Wi-Fi,DNS'
  Conferir 'janela: todo site começa e termina' (@($eventos | Where-Object { $_.t -eq 'site' }).Count) ($script:Sites.Count * 2)
  $fim = $eventos[$eventos.Count - 1]
  Conferir 'janela: termina com o resultado' "$($fim.t) $($fim.cor)" 'fim critico'
  Conferir 'janela: mesmos achados na lista e no fim' (@($eventos | Where-Object { $_.t -eq 'achado' }).Count) (@($fim.achados).Count)
  Conferir 'janela: relatório vai junto' ($fim.relatorio -match '^<!doctype html>') 'True'
  $antes = @($script:Achados).Count; Aplicar-Etiqueta 'modem' 'ZZZ-nada-9999'
  Conferir 'etiqueta desconhecida não muda nada' "$($eventos[$eventos.Count - 1].achou) $(@($script:Achados).Count - $antes)" 'False 0'
  Aplicar-Etiqueta 'modem' 'SVG1202'; $m = @($script:Achados | Where-Object { $_.Teste -eq 'Modelo' -and $_.Alvo -eq 'modem' })
  Conferir 'etiqueta troca só o modelo do modem' "$($m.Count) $($m[0].Nivel) $(@($script:Achados | Where-Object { $_.Teste -eq 'Modelo' -and $_.Alvo -eq 'roteador' }).Count)" '1 atencao 1'
  $n = $eventos.Count; Aplicar-Etiqueta 'outro' 'SVG1202'; Conferir 'etiqueta de aparelho inexistente é ignorada' ($eventos.Count - $n) 0
  $script:AoAvisar = $null
}

# Consentimento: só um "sim" libera o teste
$guarda = @{}; foreach ($n in 'Get-RedeCasa', 'Get-SegundoAparelho') { $guarda[$n] = (Get-Item "function:$n").ScriptBlock }
Set-Item function:script:Get-RedeCasa { @{ Roteador='192.168.0.1'; IpLocal='192.168.0.2'; SemFio=$true } }
Set-Item function:script:Get-SegundoAparelho { $script:Passou = $true; throw 'fim' }
$consente = { param($resposta) $script:Passou = $false; $script:Resp = $resposta; Set-Item function:script:Read-Host { $script:Resp }; try { Iniciar 6>$null } catch { }; $script:Passou }
Conferir 'resposta sim' (& $consente 'S') 'True'
Conferir 'resposta sim por extenso' (& $consente ' sim') 'True'
Conferir 'resposta nao' (& $consente 'n') 'False'
Conferir 'resposta vazia' (& $consente '') 'False'
Set-Item function:script:Read-Host { }; $script:Passou = $false; try { Iniciar 6>$null } catch { }
Conferir 'sem resposta nenhuma' $script:Passou 'False'
Remove-Item function:Read-Host
foreach ($n in $guarda.Keys) { Set-Item "function:script:$n" $guarda[$n] }

# Aparelho malicioso não injeta nada no relatório nem no terminal
$mau = "<script>alert(1)</script>$([char]27)[31m"
$h = Novo-Relatorio @(Novo-Achado 'Portas' 'critico' $mau $mau @($mau)) @($mau)
Conferir 'html escapado' ($h -match '<script') 'False'
Conferir 'controles removidos' ((Limpar $mau) -match "$([char]27)") 'False'
$ac = { param($t, $n, $alvo) $a = Novo-Achado $t $n 'a' 'b'; $a.Alvo = $alvo; $a }
Conferir 'veredito verde exige portas e DNS' (Get-Veredito @((& $ac 'Portas' 'ok' 'roteador'), (& $ac 'DNS' 'ok' ''))).Cor 'ok'
Conferir 'veredito com DNS sem teste nao fica verde' (Get-Veredito @((& $ac 'Portas' 'ok' 'roteador'), (& $ac 'DNS' 'sem' ''))).Cor 'sem'
Conferir 'veredito com portas do roteador sem teste nao fica verde' (Get-Veredito @((& $ac 'Portas' 'sem' 'roteador'), (& $ac 'DNS' 'ok' ''))).Cor 'sem'
Conferir 'modem calado nao impede o verde' (Get-Veredito @((& $ac 'Portas' 'ok' 'roteador'), (& $ac 'Portas' 'sem' 'modem'), (& $ac 'DNS' 'ok' ''))).Cor 'ok'
Conferir 'veredito sem dados' (Get-Veredito @(Novo-Achado 'Portas' 'sem' 'a' 'b')).Cor 'sem'

# Versão igual em todos os lugares, inclusive na etiqueta que gera a publicação
$cs = Get-Content -Raw -Encoding UTF8 "$PSScriptRoot\..\programa\Programa.cs"; $mf = Get-Content -Raw -Encoding UTF8 "$PSScriptRoot\..\programa\programa.manifest"
Conferir 'versao igual em todos os arquivos' (@([regex]::Matches($cs, 'Version\("([\d.]+)"\)') | ForEach-Object { $_.Groups[1].Value }) + [regex]::Match($mf, 'assemblyIdentity version="([\d.]+)"').Groups[1].Value | Select-Object -Unique) "$script:Versao.0"
if ($env:GITHUB_REF -like 'refs/tags/v*') { Conferir 'versao igual a da etiqueta' "v$script:Versao" ($env:GITHUB_REF -replace '^refs/tags/', '') }

}

Write-Host "`nFalhas: $script:Falhas"; exit $script:Falhas
