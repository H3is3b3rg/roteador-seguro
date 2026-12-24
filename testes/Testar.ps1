#requires -Version 5.1
# Testes do Roteador Seguro. Precisa de internet para os testes de certificado.
. (Join-Path $PSScriptRoot '..\RoteadorSeguro.ps1')
$script:Falhas = 0
function Conferir([string]$Nome, $Obtido, $Esperado) {
  if ("$Obtido" -ceq "$Esperado") { Write-Host "ok    $Nome" } else { $script:Falhas++; Write-Host "FALHA $Nome | esperado [$Esperado] obtido [$Obtido]" -ForegroundColor Red }
}

# Wi-Fi, em português e inglês
$w = { param($a, $c) (Avaliar-Wifi "    SSID : x`n    Autenticação         : $a`n    Codificação          : $c`n").Nivel }
Conferir 'wifi WPA3' (& $w 'WPA3-Personal' 'CCMP') 'ok'
Conferir 'wifi WPA2' (& $w 'WPA2-Personal' 'CCMP') 'ok'
Conferir 'wifi WPA2 TKIP' (& $w 'WPA2-Personal' 'TKIP') 'atencao'
Conferir 'wifi WPA' (& $w 'WPA-Personal' 'TKIP') 'critico'
Conferir 'wifi WEP' (& $w 'Aberta' 'WEP') 'critico'
Conferir 'wifi aberto pt' (& $w 'Aberta' 'Nenhuma') 'critico'
Conferir 'wifi aberto en' (Avaliar-Wifi "    Authentication         : Open`n    Cipher                 : None").Nivel 'critico'
Conferir 'wifi ilegivel' (Avaliar-Wifi 'acesso negado').Nivel 'sem'

# Modelos: acerta o que deve e não confunde nomes parecidos
$script:Raiz = Join-Path $PSScriptRoot '..'; Carregar-Base
Conferir 'base carregada' ($script:Numeros.Count -gt 2000 -and $script:Prefixos.Count -gt 3000 -and $script:Alertas.Count -gt 10) 'True'
$m = { param($t) (Get-Pior @(Avaliar-Modelo @{ Texto=$t; Exibir=$t; Aparelho=$null; Operadora=@() } 'roteador')) }
Conferir 'modelo sem suporte' (& $m 'D-Link DIR-850L') 'critico'
Conferir 'modelo com aviso' (& $m 'TP-Link Archer AX21') 'atencao'
Conferir 'modelo WR841N' (& $m 'TL-WR841N') 'atencao'
Conferir 'modelo Tenda' (& $m 'Tenda AC10') 'atencao'
Conferir 'parecido DIR-6000' (& $m 'DIR-6000') 'sem'
Conferir 'parecido Archer C70' (& $m 'Archer C70') 'sem'
Conferir 'parecido Tenda AC1000' (& $m 'Tenda AC1000') 'sem'
$e = { param($t) $a = Buscar-Etiqueta $t; if ($a) { "$($a.marca) $($a.modelo) $(Get-AnoAprovacao $a)" } }
Conferir 'etiqueta numero antigo' (& $e 'Anatel 2562-11-1699') 'Motorola SVG1202 2011'
Conferir 'etiqueta numero novo' (& $e '02562-11-01699') 'Motorola SVG1202 2011'
Conferir 'etiqueta 12 digitos' (& $e '043841601931') 'D-Link DIR-819 2016'
Conferir 'etiqueta modelo solto' (& $e 'dir 819') 'D-Link DIR-819 2016'
Conferir 'etiqueta inexistente' (& $e '99999-99-99999') ''
Conferir 'modelo com nome comercial' ((Buscar-Etiqueta 'HG8145V5').marca) 'Huawei'
Conferir 'modelo Sagemcom com arroba' ((Buscar-Etiqueta 'F@st 5670v2').marca) 'Sagemcom'
Conferir 'pagina comum nao vira modelo' ($null -eq (Buscar-Modelo '<html><body style="color:#E3372A">jquery-1.8.3 utf-8 Login 2024 width100 v1.0.6</body></html>')) 'True'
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

# DNS: certificado verdadeiro, falso, e ausência de falso alarme
$real = @(Resolver-Verdadeiro 'www.bb.com.br')[0]
Conferir 'certificado verdadeiro' (Test-Certificado $real 'www.bb.com.br') 'ok'
Conferir 'certificado de outro site' (Test-Certificado '1.1.1.1' 'www.itau.com.br') 'invalido'
$certo = { param($n) Resolver-Verdadeiro $n }; $nada = { }
Conferir 'dns correto' (Conferir-Dns '192.168.0.1' $certo $nada).Nivel 'ok'
Conferir 'dns sequestrado no roteador' (Conferir-Dns '192.168.0.1' $certo { param($n) if ($n -match 'itau') { '1.1.1.1' } else { Resolver-Verdadeiro $n } }).Nivel 'critico'
Conferir 'dns para dentro da rede' (Conferir-Dns '192.168.0.1' { param($n) if ($n -match 'bb') { '192.168.0.66' } else { Resolver-Verdadeiro $n } } $nada).Nivel 'critico'
Conferir 'sem internet nao acusa' (Conferir-Dns '192.168.0.1' $nada $nada).Nivel 'sem'

# UPnP
$x = '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:R xmlns:u="urn:x"><NewExternalPort>33890</NewExternalPort><NewProtocol>TCP</NewProtocol><NewInternalPort>3389</NewInternalPort><NewInternalClient>192.168.0.9</NewInternalClient><NewPortMappingDescription>pc</NewPortMappingDescription></u:R></s:Body></s:Envelope>'
$r = Ler-Redirecionamento $x
Conferir 'upnp le entrada' "$($r.Externa)>$($r.Aparelho):$($r.Interna)" '33890>192.168.0.9:3389'
Conferir 'upnp servico sensivel' (Get-Pior @(Avaliar-Upnp @{ Ativo=$true; Portas=@($r) } '192.168.0.1' 'roteador')) 'critico'
$r.Interna = 3074; Conferir 'upnp videogame' (Get-Pior @(Avaliar-Upnp @{ Ativo=$true; Portas=@($r) } '192.168.0.1' 'roteador')) 'atencao'
Conferir 'upnp sem portas' (Get-Pior @(Avaliar-Upnp @{ Ativo=$true; Portas=@() } '192.168.0.1' 'roteador')) 'dica'
Conferir 'xml com DTD recusado' ($null -eq (Ler-Xml '<!DOCTYPE a [<!ENTITY b SYSTEM "file:///c:/windows/win.ini">]><a>&b;</a>')) 'True'

# Roteador simulado neste computador: descrição UPnP e uma porta de câmera aberta
# Pede uma porta livre ao Windows: as fixas podem estar reservadas.
$l = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $l.Start(); $porta = $l.LocalEndpoint.Port; $l.Stop()
$falso = Start-Job -ArgumentList $porta {
  param($porta)
  $l = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), $porta; $l.Start()
  while ($true) {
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
  Conferir 'etiqueta troca só o modelo do modem' "$($m.Count) $($m[0].Nivel) $(@($script:Achados | Where-Object { $_.Teste -eq 'Modelo' -and $_.Alvo -eq 'roteador' }).Count)" '1 atencao 2'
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
Conferir 'veredito sem dados' (Get-Veredito @(Novo-Achado 'Portas' 'sem' 'a' 'b')).Cor 'sem'

Write-Host "`nFalhas: $script:Falhas"; exit $script:Falhas
