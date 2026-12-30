#requires -Version 5.1
<#
.SYNOPSIS
  Roteador Seguro - verifica a segurança do roteador e do modem da sua casa.
.DESCRIPTION
  Somente leitura. Não pede senha, não tenta entrar no painel, não explora falhas,
  não altera nada e não envia dados da sua rede para ninguém.
  Contatos com a internet: abre conexões seguras com sites de bancos e do governo para
  conferir o certificado; só se algo parecer errado, pergunta à Cloudflare o
  endereço verdadeiro desses mesmos sites. Também manda um ping de alcance curto na
  direção de 1.1.1.1 e 8.8.8.8, que serve para descobrir se há um modem depois do roteador.
.PARAMETER Sim
  Não pergunta se a rede é sua (use só na sua própria casa).
.PARAMETER NaoAbrir
  Gera o relatório sem abrir o navegador.
.PARAMETER Etiqueta
  Modelo ou número da Anatel impresso na etiqueta do roteador.
.PARAMETER EtiquetaModem
  O mesmo, para o modem da operadora, quando houver dois aparelhos.
.PARAMETER Relatorio
  Caminho do relatório HTML.
#>
[CmdletBinding()]
param([switch]$Sim, [switch]$NaoAbrir, [string]$Etiqueta, [string]$EtiquetaModem, [string]$Relatorio)

$script:Versao = '0.4.0'
$script:Raiz = $PSScriptRoot

# Sites usados para descobrir se o DNS foi adulterado.
$script:Sites = 'www.bb.com.br','www.itau.com.br','banco.bradesco','www.caixa.gov.br','www.santander.com.br','nubank.com.br','www.gov.br'

# Portas do lado de dentro que um roteador doméstico normalmente não precisa ter abertas.
$script:Portas = @(
  @{ P=23;    N='critico'; T='Telnet';   E='É um acesso remoto antigo e sem proteção. Muitos vírus de roteador entram por ele usando a senha de fábrica.' }
  @{ P=2323;  N='critico'; T='Telnet (porta alternativa)'; E='É um acesso remoto antigo e sem proteção, muito procurado por vírus de roteador.' }
  @{ P=32764; N='atencao'; T='Porta 32764'; E='Alguns roteadores antigos têm nessa porta um acesso escondido que dispensa a senha.' }
  @{ P=21;    N='atencao'; T='FTP';      E='Serve para transferir arquivos e não protege a senha. Quase ninguém precisa dele no roteador.' }
  @{ P=22;    N='atencao'; T='SSH';      E='É um acesso remoto para técnicos. Se você não o ativou, é melhor desligar.' }
  @{ P=445;   N='atencao'; T='Compartilhamento de arquivos'; E='O roteador está compartilhando arquivos na rede, em geral de um pen drive ligado nele.' }
)

$script:PortasSensiveis = @{ 21='FTP'; 22='SSH'; 23='Telnet'; 135='serviços do Windows'; 139='arquivos do Windows'; 445='arquivos do Windows'; 554='câmera'; 1433='banco de dados'; 3306='banco de dados'; 3389='área de trabalho remota'; 5432='banco de dados'; 5900='controle remoto da tela'; 6379='banco de dados'; 37777='gravador de câmeras' }

# ---------------------------------------------------------------- utilidades

function Limpar([string]$Texto, [int]$Max = 80) {
  # Textos vindos do roteador não são confiáveis: tira controles e corta.
  $t = ($Texto -replace '[\p{C}]', ' ' -replace '\s+', ' ').Trim()
  if ($t.Length -gt $Max) { $t = $t.Substring(0, $Max) + '...' }
  $t
}

# Quem mostra o andamento (tela preta ou janela) define $script:AoAvisar.
function Avisar([hashtable]$Evento) { if ($script:AoAvisar) { & $script:AoAvisar $Evento } }

function Html([string]$Texto) { [Net.WebUtility]::HtmlEncode($Texto) }

function Novo-Achado([string]$Teste, [string]$Nivel, [string]$Titulo, [string]$Explica, [string[]]$Passos) {
  [pscustomobject]@{ Alvo=''; Teste=$Teste; Nivel=$Nivel; Titulo=$Titulo; Explica=$Explica; Passos=@($Passos | Where-Object { $_ }) }
}

function Test-IpPrivado([string]$Ip) {
  $Ip -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|127\.|0\.|169\.254\.)'
}

function Ler-Http([string]$Url, [string]$Soap, [string]$Acao, [int]$Max = 262144, [int]$Prazo = 15000) {
  # Sem proxy, sem redirecionamento e com limite de tamanho e de tempo total.
  $resp = $null; $q = $null; $n = 0; $relogio = [Diagnostics.Stopwatch]::StartNew()
  try {
    $q = [Net.HttpWebRequest]::Create($Url)
    $q.Proxy = $null; $q.AllowAutoRedirect = $false; $q.Timeout = 5000; $q.ReadWriteTimeout = 5000
    $q.UserAgent = "RoteadorSeguro/$script:Versao"
    if ($Soap) {
      $b = [Text.Encoding]::UTF8.GetBytes($Soap)
      $q.Method = 'POST'; $q.ContentType = 'text/xml; charset="utf-8"'; $q.Headers.Add('SOAPAction', "`"$Acao`""); $q.ContentLength = $b.Length
      $s = $q.GetRequestStream(); $s.Write($b, 0, $b.Length); $s.Close()
    }
    try { $resp = $q.GetResponse() } catch [Net.WebException] { $resp = $_.Exception.Response; if (-not $resp) { return $null } }
    $m = New-Object IO.MemoryStream; $buf = New-Object byte[] 8192; $st = $resp.GetResponseStream()
    while ($m.Length -lt $Max -and $relogio.ElapsedMilliseconds -lt $Prazo -and ($n = $st.Read($buf, 0, $buf.Length)) -gt 0) { $m.Write($buf, 0, $n) }
    [pscustomobject]@{ Status=[int]$resp.StatusCode; Servidor=[string]$resp.Headers['Server']; Realm=[string]$resp.Headers['WWW-Authenticate']; Destino=[string]$resp.Headers['Location']; Corpo=[Text.Encoding]::UTF8.GetString($m.ToArray()) }
  } catch { $null } finally {
    if ($n -gt 0) { $q.Abort() } # parou no limite: fechar normalmente ainda leria o resto
    if ($resp) { $resp.Close() }
  }
}

function Ler-Xml([string]$Texto) {
  # DTD proibida: evita que um aparelho malicioso abuse do leitor de XML.
  try {
    $cfg = New-Object Xml.XmlReaderSettings; $cfg.DtdProcessing = 'Prohibit'; $cfg.XmlResolver = $null
    $d = New-Object Xml.XmlDocument; $d.XmlResolver = $null
    $d.Load([Xml.XmlReader]::Create((New-Object IO.StringReader $Texto), $cfg)); $d
  } catch { $null }
}

function Texto-Xml($No, [string]$Nome) {
  if (-not $No) { return '' }
  $x = $No.SelectSingleNode(".//*[local-name()='$Nome']"); if ($x) { $x.InnerText } else { '' }
}

# ---------------------------------------------------------------- base de aparelhos

function Normalizar([string]$Texto) { ($Texto.ToUpperInvariant() -replace '[^A-Z0-9]', '') }

function Carregar-Base {
  $script:Numeros = @{}; $script:Indice = @{}; $script:Alertas = @(); $script:Prefixos = @{}; $script:Operadoras = @{}
  $comercial = '(?i)^(echolife|optixstar|huawei optixstar|zxhn|touchstone|zxa10)\s+'
  $ler = { param($n) if ($global:DadosEmbutidos) { return $global:DadosEmbutidos[$n] -split "\r?\n" | Where-Object { $_ } | ConvertFrom-Csv -Delimiter ';' }; $p = Join-Path $script:Raiz "dados\$n.csv"; if (Test-Path -LiteralPath $p) { Import-Csv -LiteralPath $p -Delimiter ';' -Encoding UTF8 } }
  foreach ($a in (& $ler 'aparelhos')) {
    if (-not $script:Numeros[$a.homologacao]) { $script:Numeros[$a.homologacao] = $a }
    # "AC1200" ou "AX3000" sozinho é a velocidade do Wi-Fi, não um modelo: aparece na página de qualquer marca.
    $nomes = @($a.modelo) + @($a.outros -split '\|' | Where-Object { $_ -and $_ -notmatch '^\s*(AC|AX|BE|N)\d{3,5}M?\s*$' })
    # Guarda o nome inteiro e também sem a palavra comercial da frente (EchoLife, ZXHN...).
    foreach ($n in $nomes + @($nomes -match $comercial -replace $comercial, '')) {
      $k = $n.ToUpperInvariant() -replace '[^A-Z0-9]', ''
      if ($k.Length -lt 4 -or $k -notmatch '\d' -or $k -notmatch '[A-Z]') { continue }
      # Mesmo modelo homologado mais de uma vez: vale o mais novo, para não acusar à toa.
      $ja = $script:Indice[$k]
      if (-not $ja -or (Get-AnoAprovacao $a) -gt (Get-AnoAprovacao $ja)) { $script:Indice[$k] = $a }
    }
  }
  $script:Alertas = @(& $ler 'alertas')
  foreach ($p in (& $ler 'fabricantes')) { $script:Prefixos[$p.prefixo] = $p.marca }
  foreach ($o in (& $ler 'operadoras')) { $k = Normalizar $o.modelo; $script:Operadoras[$k] = @(@($script:Operadoras[$k]) + $o.operadora | Where-Object { $_ } | Select-Object -Unique) }
}

function Get-AnoAprovacao($Aparelho) {
  # Número da Anatel: 5 dígitos + 2 do ano + 5 do solicitante.
  $a = [int]$Aparelho.homologacao.Substring(5, 2); if ($a -gt 90) { 1900 + $a } else { 2000 + $a }
}

function Buscar-Etiqueta([string]$Texto) {
  if (-not $Texto) { return $null }
  $m = [regex]::Match($Texto, '(?<!\d)(\d{4,5})\s*-\s*(\d{2})\s*-\s*(\d{4,5})(?!\d)')
  $n = if ($m.Success) { $m.Groups[1].Value.PadLeft(5, '0') + $m.Groups[2].Value + $m.Groups[3].Value.PadLeft(5, '0') } elseif ($Texto -match '^\s*(\d{12})\s*$') { $Matches[1] }
  if ($n) { return $script:Numeros[$n] }
  Buscar-Modelo $Texto 4
}

function Buscar-Modelo([string]$Texto, [int]$Minimo = 6) {
  # Procura no texto qualquer modelo da base, sem depender da marca.
  $p = @([regex]::Matches($Texto, '(?<![#\w])[A-Za-z0-9@][A-Za-z0-9@._+-]{0,30}') | ForEach-Object { $_.Value.ToUpperInvariant() -replace '[^A-Z0-9]', '' })
  $melhor = $null; $tam = 0
  for ($i = 0; $i -lt $p.Count; $i++) {
    $junto = ''
    for ($j = $i; $j -lt [Math]::Min($i + 3, $p.Count); $j++) {
      $junto += $p[$j]
      if ($junto.Length -ge $Minimo -and $junto.Length -gt $tam -and $script:Indice[$junto]) { $melhor = $script:Indice[$junto]; $tam = $junto.Length }
    }
  }
  $melhor
}

function Get-MarcaPorMac([string]$Ip) {
  $mac = (Get-NetNeighbor -IPAddress $Ip -ErrorAction SilentlyContinue | Where-Object { $_.LinkLayerAddress -match '^([0-9A-F]{2}-){5}[0-9A-F]{2}$' } | Select-Object -First 1).LinkLayerAddress
  if ($mac) { $script:Prefixos[($mac -replace '-', '').Substring(0, 6)] }
}

function Get-Operadora($Aparelho) {
  if (-not $Aparelho) { return @() }
  $n = Normalizar $Aparelho.modelo; $o = Normalizar $Aparelho.outros
  @($script:Operadoras.Keys | Where-Object { $n.Contains($_) -or ($o -and $o.Contains($_)) } | ForEach-Object { $script:Operadoras[$_] } | Select-Object -Unique | Sort-Object)
}

# ---------------------------------------------------------------- rede

function Get-RedeCasa {
  $rotas = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object { $_.RouteMetric + $_.InterfaceMetric }
  $r = $rotas | Select-Object -First 1
  if (-not $r) { return @{ Erro='Este computador não está conectado a nenhuma rede.' } }
  if ($r.NextHop -eq '0.0.0.0') { return @{ Erro='Parece que há uma VPN ligada. Desligue-a e rode de novo.' } }
  # OpenVPN e outras deixam a rota da casa no lugar e cobrem a internet com duas metades. O "segundo
  # aparelho" seria então um equipamento do outro lado da VPN, que não é seu para testar.
  if (Get-NetRoute -DestinationPrefix '0.0.0.0/1', '128.0.0.0/1' -ErrorAction SilentlyContinue) { return @{ Erro='Parece que há uma VPN ligada. Desligue-a e rode de novo.' } }
  $perfil = Get-NetConnectionProfile -InterfaceIndex $r.ifIndex -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($perfil -and [string]$perfil.NetworkCategory -eq 'DomainAuthenticated') { return @{ Erro='Esta é uma rede de empresa. O Roteador Seguro é só para a rede da sua casa.' } }
  if (-not (Test-IpPrivado $r.NextHop)) { return @{ Erro='Não encontrei um roteador doméstico nesta conexão.' } }
  $ip = (Get-NetIPAddress -InterfaceIndex $r.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1).IPAddress
  $ad = Get-NetAdapter -InterfaceIndex $r.ifIndex -ErrorAction SilentlyContinue
  @{ Roteador=$r.NextHop; IpLocal=$ip; SemFio=([string]$ad.PhysicalMediaType -match '802\.11') }
}

function Get-SegundoAparelho([string]$Roteador) {
  # O segundo salto costuma ser o modem da operadora. Só aceita 192.168.x.x:
  # endereços 10.x podem ser equipamento da própria operadora, fora da sua casa.
  $p = New-Object Net.NetworkInformation.Ping
  foreach ($alvo in '1.1.1.1', '8.8.8.8') {
    try {
      $x = $p.Send($alvo, 1500, [byte[]](1..32), (New-Object Net.NetworkInformation.PingOptions 2, $true))
      if ([string]$x.Status -eq 'TtlExpired') {
        $ip = [string]$x.Address
        if ($ip -match '^192\.168\.' -and $ip -ne $Roteador) { return $ip }
        return $null
      }
    } catch { }
  }
  $null
}

function Test-Portas([string]$Ip, [int[]]$Portas, [int]$Ms = 1500) {
  $t = foreach ($p in $Portas) { $c = New-Object Net.Sockets.TcpClient; [pscustomobject]@{ Porta=$p; C=$c; T=$c.ConnectAsync($Ip, $p) } }
  $fim = (Get-Date).AddMilliseconds($Ms)
  while ((Get-Date) -lt $fim -and @($t | Where-Object { -not $_.T.IsCompleted }).Count) { Start-Sleep -Milliseconds 40 }
  $t | Where-Object { [string]$_.T.Status -eq 'RanToCompletion' -and $_.C.Connected } | ForEach-Object { $_.Porta }
  $t | ForEach-Object { $_.C.Close() }
}

function Test-Servico([string]$Ip, [int]$Porta) {
  # FTP, SSH e Telnet falam primeiro. fechou = aceita a conexão e desliga; nada ligado de fato.
  $c = New-Object Net.Sockets.TcpClient
  try {
    if (-not $c.ConnectAsync($Ip, $Porta).Wait(2000)) { return 'fechou' }
    $c.ReceiveTimeout = 4000; $b = New-Object byte[] 128
    try { if ($c.GetStream().Read($b, 0, 128) -gt 0) { 'respondeu' } else { 'fechou' } }
    catch { $x = $_.Exception.GetBaseException(); if ($x -is [Net.Sockets.SocketException] -and $x.SocketErrorCode -eq 'TimedOut') { 'mudo' } else { 'fechou' } }
  } catch { 'fechou' } finally { $c.Close() }
}

function Conferir-Portas([string]$Ip, [string]$Nome) {
  # 64999 é o controle: se até ela "abrir", algo no caminho aceita tudo e o teste não vale.
  $abertas = @(Test-Portas $Ip (@($script:Portas | ForEach-Object { $_.P }) + 80, 443, 8080, 8443, 64999))
  if ($abertas -contains 64999) { return Novo-Achado 'Portas' 'sem' "Não deu para testar as portas do $Nome" 'Um antivírus ou firewall está respondendo no lugar do aparelho.' }
  if (-not $abertas.Count) { return Novo-Achado 'Portas' 'sem' "O $Nome não respondeu ao teste de portas" 'Pode ser uma proteção do próprio aparelho. Não é um problema por si só.' }
  $ruins = @()
  foreach ($r in @($script:Portas | Where-Object { $abertas -contains $_.P })) {
    $nivel = $r.N
    if ($r.P -in 21, 22, 23, 2323) { $v = Test-Servico $Ip $r.P; if ($v -eq 'fechou') { continue }; if ($v -eq 'mudo') { $nivel = 'atencao' } }
    $ruins += 1
    Novo-Achado 'Portas' $nivel "$($r.T) está ligado no $Nome" $r.E @(
      "Se o aparelho é da operadora, ligue para ela e peça: `"desativem o acesso $($r.T) do meu aparelho`"."
      "Se o aparelho é seu, abra http://$Ip no navegador, procure por `"$($r.T)`" em Administração ou Avançado e desligue."
      'Se não achar a opção, troque a senha do painel e atualize o aparelho.')
  }
  if (-not $ruins.Count) { Novo-Achado 'Portas' 'ok' "Nenhum acesso remoto perigoso no $Nome" 'Telnet, FTP, SSH e compartilhamento de arquivos não estão disponíveis para quem está na sua rede.' }
}

# ---------------------------------------------------------------- DNS

function Test-Certificado([string]$Ip, [string]$Nome) {
  # ok | invalido | relogio | falhou
  $c = New-Object Net.Sockets.TcpClient; $ssl = $null; $script:Tls = $null
  try {
    if (-not $c.ConnectAsync($Ip, 443).Wait(4000)) { return 'falhou' }
    $c.ReceiveTimeout = 5000; $c.SendTimeout = 5000
    $cb = [Net.Security.RemoteCertificateValidationCallback] { param($o, $cert, $cadeia, $erros)
      $script:Tls = @{ E=[string]$erros; S=@($cadeia.ChainStatus | ForEach-Object { [string]$_.Status }) }; $true }
    $ssl = New-Object Net.Security.SslStream($c.GetStream(), $false, $cb)
    $ssl.AuthenticateAsClient($Nome, $null, [Security.Authentication.SslProtocols]::Tls12, $false)
  } catch { if (-not $script:Tls) { return 'falhou' } } finally { if ($ssl) { $ssl.Dispose() }; $c.Close() }
  if (-not $script:Tls) { return 'falhou' }
  if ($script:Tls.E -eq 'None') { return 'ok' }
  if ($script:Tls.E -eq 'RemoteCertificateChainErrors' -and -not @($script:Tls.S | Where-Object { $_ -ne 'NotTimeValid' }).Count) { return 'relogio' }
  'invalido'
}

function Resolver-Pc([string]$Nome) {
  try { [Net.Dns]::GetHostAddresses($Nome) | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | ForEach-Object { [string]$_ } } catch { }
}

function Resolver-Servidor([string]$Nome, [string]$Servidor) {
  try { Resolve-DnsName $Nome -Type A -Server $Servidor -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop | Where-Object { $_.IPAddress } | ForEach-Object { [string]$_.IPAddress } } catch { }
}

function Resolver-Verdadeiro([string]$Nome) {
  # Vai direto ao número da Cloudflare: o nome dela passaria pelo mesmo DNS que está sob suspeita.
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  foreach ($servidor in '1.1.1.1', '1.0.0.1', 'cloudflare-dns.com') {
    try {
      $r = Invoke-RestMethod "https://$servidor/dns-query?name=$Nome&type=A" -Headers @{ accept='application/dns-json' } -TimeoutSec 4
      if ($r -is [byte[]]) { $r = [Text.Encoding]::UTF8.GetString($r) | ConvertFrom-Json }
      $ips = @($r.Answer | Where-Object { $_.type -eq 1 } | ForEach-Object { [string]$_.data })
      if ($ips.Count) { return $ips }
    } catch { }
  }
}

function Conferir-Dns([string]$Roteador, [scriptblock]$Pc = { param($n) Resolver-Pc $n }, [scriptblock]$Rot = { param($n, $s) Resolver-Servidor $n $s }) {
  $ok = 0; $falso = @(); $suspeito = @(); $semProva = @(); $duvida = @(); $relogio = 0; $feito = @{}; $falhasProva = 0
  foreach ($site in $script:Sites) {
    $piorSite = 'nada'; Avisar @{ t='site'; site=$site; estado='testando' }
    $ips = @(@(& $Pc $site | Select-Object -First 1) + @(& $Rot $site $Roteador | Select-Object -First 1) | Where-Object { $_ } | Select-Object -Unique)
    foreach ($ip in $ips) {
      $k = "$ip|$site"
      if (-not $feito[$k]) { $feito[$k] = if (Test-IpPrivado $ip) { 'invalido' } else { Test-Certificado $ip $site } }
      $v = $feito[$k]
      if ($v -eq 'ok') { if ($piorSite -eq 'nada') { $piorSite = 'ok' }; continue }
      if ($v -eq 'relogio') { $relogio++; continue }
      # Só acusa se o endereço verdadeiro do mesmo site funcionar agora.
      $verdadeiros = @(if ($falhasProva -lt 2) { Resolver-Verdadeiro $site }) # duas falhas seguidas: não insiste
      if (-not $verdadeiros.Count) { $falhasProva++; if ($v -eq 'invalido') { $semProva += $site } else { $duvida += $site }; continue }
      $falhasProva = 0; $real = @($verdadeiros | Where-Object { $_ -ne $ip } | Select-Object -First 1)
      if ($real.Count -and (Test-Certificado $real[0] $site) -eq 'ok') { $piorSite = if ($v -eq 'invalido') { 'falso' } elseif ($piorSite -ne 'falso') { 'suspeito' } else { $piorSite } }
      elseif ($v -eq 'invalido') { $semProva += $site } # nem o endereço verdadeiro mostra o certificado certo
    }
    Avisar @{ t='site'; site=$site; estado=$piorSite }
    switch ($piorSite) { 'ok' { $ok++ } 'falso' { $falso += $site } 'suspeito' { $suspeito += $site } }
  }
  $conserto = @(
    'Não entre no banco por esta rede até resolver. Use os dados móveis do celular.'
    "Abra http://$Roteador, procure por DNS (em Internet, WAN ou DHCP) e volte para automático, ou use 1.1.1.1 e 8.8.8.8."
    'Troque a senha do painel do roteador. Se não conseguir, restaure o aparelho para o padrão de fábrica e configure de novo.'
    'Se o aparelho é da operadora, ligue para ela e diga: "o DNS do meu roteador foi alterado".'
    'Se acessou o banco por esta rede nos últimos dias, avise o banco e troque a senha usando outra conexão.')
  if ($falso.Count) { return Novo-Achado 'DNS' 'critico' 'Sua internet está levando a sites falsos' "O endereço recebido para $($falso -join ', ') não apresentou o certificado verdadeiro. É um sinal forte de golpe: alguém pode ter alterado o roteador ou este computador." $conserto }
  if ($suspeito.Count -ge 2) { return Novo-Achado 'DNS' 'atencao' 'O caminho para alguns bancos parece errado' "Os endereços recebidos para $($suspeito -join ', ') não responderam de forma segura, mas os verdadeiros responderam." $conserto }
  # O certificado não é o do site e não houve como confirmar: não dá para acusar, nem para dar como certo.
  if ($semProva.Count) { return Novo-Achado 'DNS' 'atencao' 'Não consegui confirmar alguns sites de banco' "O endereço recebido para $(@($semProva | Select-Object -Unique) -join ', ') não apresentou o certificado verdadeiro, e não consegui descobrir o motivo. Pode ser um filtro da rede, uma falha do próprio site ou um golpe." $conserto }
  if ($relogio -and $ok -lt 3) { return Novo-Achado 'DNS' 'sem' 'Confira a data e a hora deste computador' 'Com o relógio errado, não dá para validar os certificados dos bancos. Acerte a hora e rode de novo.' }
  $duvida = @($duvida + $suspeito | Select-Object -Unique)
  if ($duvida.Count) { return Novo-Achado 'DNS' 'sem' 'Não deu para conferir todos os sites de banco' "Não consegui uma resposta segura de $($duvida -join ', '). Pode ser passageiro: rode de novo. Se repetir, não entre nesses sites por esta rede." }
  if ($ok -ge 3) { return Novo-Achado 'DNS' 'ok' "Os sites de banco testados são os verdadeiros" "$ok de $($script:Sites.Count) sites de bancos e do governo abriram com o certificado correto." }
  Novo-Achado 'DNS' 'sem' 'Não deu para conferir os sites de banco' 'Poucos sites responderam. Verifique a internet e rode de novo.'
}

# ---------------------------------------------------------------- UPnP e identificação

# Textos de tamanho limitado e sem repetição ambígua: um aparelho malicioso poderia travar a busca com espaços.
function Ler-Servidor([string]$Texto) { Limpar ([regex]::Match($Texto, '(?im)^SERVER:([^\r\n]{1,300})').Groups[1].Value) 100 }

function Buscar-Upnp([string]$IpLocal, [string[]]$Alvos, [int]$Ms = 3000, [string]$Todos = '239.255.255.250') {
  # Falhou: a busca nem saiu do computador, então o silêncio não prova nada.
  $achou = @{ Falhou=$false }; $script:ServidorUpnp = @{}; $u = $null; $enviados = 0
  try {
    $u = New-Object Net.Sockets.UdpClient (New-Object Net.IPEndPoint ([Net.IPAddress]::Parse($IpLocal)), 0)
    $u.Client.ReceiveTimeout = 400
    foreach ($st in 'urn:schemas-upnp-org:device:InternetGatewayDevice:1', 'urn:schemas-upnp-org:device:InternetGatewayDevice:2', 'upnp:rootdevice') {
      $m = [Text.Encoding]::ASCII.GetBytes("M-SEARCH * HTTP/1.1`r`nHOST: 239.255.255.250:1900`r`nMAN: `"ssdp:discover`"`r`nMX: 1`r`nST: $st`r`n`r`n")
      foreach ($d in @($Todos) + $Alvos) { try { [void]$u.Send($m, $m.Length, $d, 1900); $enviados++ } catch { } }
    }
    if (-not $enviados) { $achou.Falhou = $true; return $achou }
    $fim = (Get-Date).AddMilliseconds($Ms)
    while ((Get-Date) -lt $fim) {
      try {
        $de = New-Object Net.IPEndPoint ([Net.IPAddress]::Any), 0
        $txt = [Text.Encoding]::ASCII.GetString($u.Receive([ref]$de)); $ip = [string]$de.Address
        if ($Alvos -notcontains $ip) { continue }
        $srv = Ler-Servidor $txt; if ($srv) { $script:ServidorUpnp[$ip] = $srv }
        $loc = [regex]::Match($txt, '(?im)^LOCATION:\s*(\S+)').Groups[1].Value; $uri = $null
        if ([Uri]::TryCreate($loc, 'Absolute', [ref]$uri) -and $uri.Scheme -eq 'http' -and $uri.Host -eq $ip) {
          if (-not $achou[$ip]) { $achou[$ip] = @() }
          if ($achou[$ip] -notcontains $loc) { $achou[$ip] += $loc }
        }
      } catch { }
    }
  } catch { $achou.Falhou = $true } finally { if ($u) { $u.Close() } }
  $achou
}

function Ler-Redirecionamento([string]$Xml) {
  $d = Ler-Xml $Xml; if (-not $d) { return $null }
  $pi = Texto-Xml $d 'NewInternalPort'; if (-not ($pi -match '^\d{1,5}$')) { return $null }
  [pscustomobject]@{ Ativo=((Texto-Xml $d 'NewEnabled') -notmatch '^\s*(0|false)\s*$'); Externa=(Limpar (Texto-Xml $d 'NewExternalPort') 6); Interna=[int]$pi; Aparelho=(Limpar (Texto-Xml $d 'NewInternalClient') 40); Proto=(Limpar (Texto-Xml $d 'NewProtocol') 5); Nome=(Limpar (Texto-Xml $d 'NewPortMappingDescription') 40) }
}

function Get-DadosUpnp([string]$Ip, [string[]]$Urls, [bool]$Falhou) {
  # Incerto: a busca falhou ou alguma descrição não pôde ser lida. Lida: a lista de portas chegou até o fim ou trouxe algo.
  # Cortada: sobrou lista. O prazo total impede que um aparelho malicioso prenda o teste.
  $o = @{ Modelo=''; Ativo=$false; Portas=@(); Incerto=$Falhou; Lida=$false; Cortada=$false }; $relogio = [Diagnostics.Stopwatch]::StartNew(); $prazo = 30000
  foreach ($url in $Urls) {
    if ($relogio.ElapsedMilliseconds -gt $prazo) { $o.Incerto = $true; break }
    $h = Ler-Http $url; $d = if ($h) { Ler-Xml $h.Corpo }
    if (-not $d) { $o.Incerto = $true; continue }
    if ($d.OuterXml -notmatch 'InternetGatewayDevice') { continue }
    $o.Ativo = $true
    $o.Modelo = Limpar ((@('manufacturer', 'modelName', 'modelNumber') | ForEach-Object { Texto-Xml $d $_ } | Where-Object { $_ } | Select-Object -Unique) -join ' ')
    foreach ($s in $d.SelectNodes("//*[local-name()='service']")) {
      $tipo = Texto-Xml $s 'serviceType'; if ($tipo -notmatch '^urn:schemas-upnp-org:service:WAN(IP|PPP)Connection:\d$') { continue }
      $ctl = $null; if (-not [Uri]::TryCreate([Uri]$url, (Texto-Xml $s 'controlURL'), [ref]$ctl) -or $ctl.Host -ne $Ip) { continue }
      foreach ($i in 0..256) {
        if ($i -eq 256 -or $relogio.ElapsedMilliseconds -gt $prazo) { $o.Cortada = $true; break }
        $soap = "<?xml version=`"1.0`"?><s:Envelope xmlns:s=`"http://schemas.xmlsoap.org/soap/envelope/`" s:encodingStyle=`"http://schemas.xmlsoap.org/soap/encoding/`"><s:Body><u:GetGenericPortMappingEntry xmlns:u=`"$tipo`"><NewPortMappingIndex>$i</NewPortMappingIndex></u:GetGenericPortMappingEntry></s:Body></s:Envelope>"
        $r = Ler-Http $ctl.AbsoluteUri $soap "$tipo#GetGenericPortMappingEntry"
        # 713 e 714 são o "acabou a lista" do UPnP. Qualquer outro erro não prova que ela está vazia.
        if (-not $r -or $r.Status -ne 200) { if ($r -and $r.Corpo -match '\b71[34]\b') { $o.Lida = $true } elseif ($i) { $o.Cortada = $true }; break }
        $p = Ler-Redirecionamento $r.Corpo; if (-not $p) { break }
        $o.Lida = $true
        if ($p.Ativo) { $o.Portas += $p }
      }
    }
    break
  }
  $o.Portas = @($o.Portas | Sort-Object Externa, Proto -Unique)
  $o
}

function Avaliar-Upnp($Dados, [string]$Ip, [string]$Nome) {
  if (-not $Dados.Ativo -and $Dados.Incerto) { return Novo-Achado 'UPnP' 'sem' "Não deu para conferir o UPnP do $Nome" "A consulta falhou ou a resposta não pôde ser lida. Confira no painel, em http://$Ip, se o UPnP está desligado." }
  if (-not $Dados.Ativo) { return Novo-Achado 'UPnP' 'ok' "UPnP não respondeu no $Nome" 'Sem ele, programas e aparelhos não conseguem abrir portas para a internet sozinhos.' }
  $lista = { param($x) ($x | ForEach-Object { $n = $script:PortasSensiveis[[int]$_.Interna]; "porta $($_.Externa) para $($_.Aparelho)" + $(if ($n) { " ($n)" } elseif ($_.Nome) { " ($($_.Nome))" }) }) -join '; ' }
  $resto = if ($Dados.Cortada) { ' A lista não veio inteira: pode haver mais.' } else { '' }
  $ruins = @($Dados.Portas | Where-Object { $script:PortasSensiveis.ContainsKey([int]$_.Interna) }); $outras = @($Dados.Portas | Where-Object { -not $script:PortasSensiveis.ContainsKey([int]$_.Interna) })
  if ($ruins.Count) {
    Novo-Achado 'UPnP' 'critico' "Há um serviço da sua casa aberto para a internet" "O $Nome está encaminhando: $(& $lista $ruins). Esse tipo de serviço é um alvo comum de invasores.$resto" @(
      'Descubra qual aparelho usa esse endereço. Se for câmera ou gravador, use só o aplicativo oficial para acessar de fora.'
      "Abra http://$Ip, procure por UPnP em Avançado, desligue e reinicie o aparelho."
      'Rode este teste de novo para confirmar que a porta fechou.')
  }
  if ($outras.Count) {
    Novo-Achado 'UPnP' 'atencao' "Aparelhos abriram portas para a internet" "O $Nome está encaminhando: $(& $lista $outras). Videogames e chamadas fazem isso normalmente; confira se você reconhece.$resto" @(
      'Se reconhece o jogo ou aplicativo, pode deixar.'
      "Se não reconhece, abra http://$Ip, procure por UPnP em Avançado, desligue e reinicie o aparelho.")
  }
  if (-not $Dados.Portas.Count -and $Dados.Lida -eq $false) {
    return Novo-Achado 'UPnP' 'dica' "Não consegui ler as portas abertas pelo $Nome" 'O UPnP está ligado, mas o aparelho não mostrou a lista. Pode haver portas abertas para a internet.' @(
      "Abra http://$Ip e procure por UPnP em Avançado: a lista costuma aparecer ali."
      'Se ninguém joga online em casa, desligue o UPnP.')
  }
  if (-not $Dados.Portas.Count) {
    Novo-Achado 'UPnP' 'dica' "UPnP está ligado no $Nome" 'Ele deixa aparelhos abrirem portas sozinhos. Nenhuma está aberta agora.' @(
      'Se ninguém joga online em casa, desligue o UPnP no painel. Videogames podem precisar dele.')
  }
}

function Get-NomeCertificado([string]$Ip) {
  # O certificado do painel costuma trazer a marca ou o modelo.
  $c = New-Object Net.Sockets.TcpClient; $ssl = $null; $script:Assunto = ''
  try {
    if (-not $c.ConnectAsync($Ip, 443).Wait(1500)) { return '' }
    $c.ReceiveTimeout = 4000; $c.SendTimeout = 4000
    $ssl = New-Object Net.Security.SslStream($c.GetStream(), $false, [Net.Security.RemoteCertificateValidationCallback] { param($o, $cert, $cadeia, $erros) $script:Assunto = [string]$cert.Subject; $true })
    $ssl.AuthenticateAsClient($Ip, $null, [Security.Authentication.SslProtocols]::Tls12, $false)
  } catch { } finally { if ($ssl) { $ssl.Dispose() }; $c.Close() }
  Limpar $script:Assunto 200
}

function Ler-Titulo([string]$Html) { Limpar ([Net.WebUtility]::HtmlDecode([regex]::Match($Html, '(?i)<title[^<>]{0,200}>([^<]{1,500})').Groups[1].Value)) 60 }

function Get-DadosPagina([string]$Ip) {
  # Segue até três desvios (HTTP, meta ou JavaScript), sempre dentro do mesmo aparelho.
  $url = "http://$Ip/"; $corpo = ''; $extra = ''; $srv = ''
  foreach ($i in 1..4) {
    $h = Ler-Http $url; if (-not $h) { break }
    $corpo += $h.Corpo; $extra += " $($h.Realm)"; if ($h.Servidor) { $srv = Limpar $h.Servidor 80 }
    $d = $h.Destino
    if (-not $d) { $d = [regex]::Match($h.Corpo, '(?i)http-equiv=["'']?refresh["'']?[^>]{0,200}?url=["'']?([^"''>\s]+)').Groups[1].Value }
    if (-not $d -and $h.Corpo.Length -lt 4000) { $d = [regex]::Match($h.Corpo, '(?i)location(?:\.href)?\s*=\s*["'']([^"'']+)["'']').Groups[1].Value }
    $u = $null
    if (-not $d -or -not [Uri]::TryCreate([Uri]$url, $d, [ref]$u) -or $u.Host -ne $Ip -or $u.Scheme -ne 'http' -or $u.AbsoluteUri -eq $url) { break }
    $url = $u.AbsoluteUri
  }
  $t = Ler-Titulo $corpo
  @{ Titulo=$t; Forte="$t $extra"; Corpo=$corpo; Servidor=$srv }
}

function Identificar([string]$Ip, $Upnp, [string]$Etiqueta) {
  # Do sinal mais confiável para o menos: etiqueta, UPnP, título e certificado, corpo da página, MAC.
  $pg = Get-DadosPagina $Ip; $cert = Get-NomeCertificado $Ip; $marca = Get-MarcaPorMac $Ip
  $ap = Buscar-Etiqueta $Etiqueta; $como = 'pela etiqueta'
  if (-not $ap) { $ap = Buscar-Modelo "$($Upnp.Modelo)" 4; $como = 'pelo que o aparelho informou' }
  if (-not $ap) { $ap = Buscar-Modelo "$($pg.Forte) $cert" 5 }
  if (-not $ap) { $ap = Buscar-Modelo $pg.Corpo 6; if ($ap -and $marca -and $ap.marca -ne $marca) { $ap = $null } }
  $texto = "$Etiqueta $($Upnp.Modelo) $($pg.Forte) $cert"; if ($ap) { $texto += " $($ap.marca) $($ap.modelo)" }
  $exibir = if ($ap) { "$($ap.marca) $($ap.modelo)" } elseif ($Etiqueta) { Limpar $Etiqueta } elseif ($Upnp.Modelo) { $Upnp.Modelo } else { '' }
  @{ Aparelho=$ap; Texto=$texto; Exibir=$exibir; Marca=$marca; Como=$como; Servidores=@($pg.Servidor, $script:ServidorUpnp[$Ip] | Where-Object { $_ }); Operadora=@(Get-Operadora $ap) }
}

function Avaliar-Servidor([string[]]$Servidores, [string]$Nome) {
  # Vale para qualquer marca: programas embutidos muito antigos denunciam firmware parado no tempo.
  foreach ($s in $Servidores) {
    $velho = $null
    if ($s -match 'RomPager/(\d+)\.(\d+)' -and ([int]$Matches[1] * 100 + [int]$Matches[2]) -lt 434) { $velho = 'RomPager' }
    elseif ($s -match '\bBoa/0\.9') { $velho = 'Boa' }
    elseif ($s -match '(?i)miniupnpd/1\.0\b') { $velho = 'MiniUPnPd 1.0' }
    elseif ($s -match '(?i)Portable SDK for UPnP devices/1\.(\d+)\.(\d+)' -and ([int]$Matches[1] * 100 + [int]$Matches[2]) -lt 618) { $velho = 'Portable SDK for UPnP' }
    if ($velho) { return Novo-Achado 'Modelo' 'atencao' "O $Nome usa um programa interno muito antigo" "Ele se apresenta como `"$(Limpar $s 60)`". Versões antigas do $velho têm falhas públicas conhecidas. O fabricante pode ter corrigido sem mudar o nome, então trate como um alerta, não como certeza." @('Procure uma atualização no site do fabricante ou peça à operadora.', 'Se não houver atualização recente, planeje a troca do aparelho.') }
  }
}

function Avaliar-Modelo($Id, [string]$Nome, [int]$AnoAtual = (Get-Date).Year) {
  $troca = if ($Id.Operadora) { "Esse modelo costuma vir de: $($Id.Operadora -join ', '). Se for o seu caso, ligue e peça a troca por um aparelho atual." } else { 'Se o aparelho é da operadora, ligue e peça a troca por um atual. Se é seu, planeje a compra de um novo.' }
  foreach ($m in $script:Alertas) {
    $x = [regex]::Match($Id.Texto, "(?i)(?<![A-Z0-9])$($m.padrao)(?![A-Z0-9])"); if (-not $x.Success) { continue }
    $qual = "$($m.marca) $(($x.Value -replace '(?i)^tenda[ -]?', '').ToUpper())"
    if ($m.sem_suporte -eq 'sim') { Novo-Achado 'Modelo' 'critico' "O $qual não recebe mais correções" "O fabricante encerrou o suporte, e há falhas conhecidas nesse modelo. Fonte: $($m.fonte)." @($troca, 'Até lá, use uma senha forte no painel e deixe o acesso remoto desligado.'); return }
    Novo-Achado 'Modelo' 'atencao' "Já houve falhas graves no $qual" "Versões desse modelo aparecem em avisos públicos de segurança. O teste não consegue ver se o seu já foi corrigido. Fonte: $($m.fonte)." @('Confira o modelo e a revisão na etiqueta do aparelho.', 'No site oficial do fabricante, veja se há uma atualização mais nova que a sua e instale.', $troca)
    break
  }
  if ($Id.Aparelho) {
    $ano = Get-AnoAprovacao $Id.Aparelho; $idade = $AnoAtual - $ano
    if ($idade -ge 10) { return Novo-Achado 'Modelo' 'atencao' "O $Nome já é antigo: aprovação de $ano" "É o $($Id.Exibir), aprovado pela Anatel há cerca de $idade anos. Aparelhos dessa idade raramente ainda recebem correções de segurança." @($troca, 'Enquanto isso, confirme que a senha do painel não é a de fábrica.') }
    if ($ano -lt 2024) { return Novo-Achado 'Modelo' 'dica' "O $Nome é anterior às regras de segurança de 2024" "É o $($Id.Exibir), com aprovação de $ano. Desde março de 2024, a Anatel não aceita senha de fábrica fraca ou igual em todos os aparelhos. O seu pode ter uma." @('Troque a senha do painel, mesmo que ela pareça única.', 'Veja se há atualização no painel ou com a operadora.') }
    return Novo-Achado 'Modelo' 'ok' "O $Nome é um modelo recente" "É o $($Id.Exibir), com aprovação da Anatel de $ano. Mantenha-o atualizado."
  }
  $marca = if ($Id.Marca) { " A placa de rede é da marca $($Id.Marca)." } else { '' }
  if ($Id.Exibir) { return Novo-Achado 'Modelo' 'sem' "Não achei o $Nome na base da Anatel" "Ele foi identificado como $($Id.Exibir).$marca Confira na etiqueta se o modelo está certo." }
  Novo-Achado 'Modelo' 'sem' "Não consegui identificar o modelo do $Nome" "$("Os outros testes valem mesmo assim.$marca".Trim()) Para identificar, informe o modelo ou o número da Anatel que está na etiqueta."
}

# ---------------------------------------------------------------- Wi-Fi

function Avaliar-Wifi([string]$Texto) {
  $a = [regex]::Match($Texto, '(?im)^\s*(Autentica|Authentication)[^:\r\n]*:\s*(.+?)\s*$').Groups[2].Value
  $c = [regex]::Match($Texto, '(?im)^\s*(Codifica[^\s:]*|Criptografia|Cipher)\s*:\s*(.+?)\s*$').Groups[2].Value
  $trocar = @('No painel do roteador, abra Wi-Fi ou Sem fio e escolha WPA2-PSK (AES) ou WPA3.', 'Crie uma senha nova, com pelo menos 12 caracteres.', 'Conecte seus aparelhos de novo. Se o aparelho é da operadora, ela pode fazer isso por telefone.')
  if (-not $a) { return Novo-Achado 'Wi-Fi' 'sem' 'Não deu para ler a proteção do Wi-Fi' 'O Windows pode exigir que a localização esteja ligada para mostrar essa informação.' }
  if ("$a $c" -match 'WEP') { return Novo-Achado 'Wi-Fi' 'critico' 'Seu Wi-Fi usa uma proteção quebrada (WEP)' 'Essa proteção é antiga e pode ser quebrada em minutos.' $trocar }
  if ($a -match 'OWE') { return Novo-Achado 'Wi-Fi' 'atencao' 'Seu Wi-Fi está sem senha' 'A conexão é cifrada, mas qualquer pessoa por perto pode entrar na sua rede.' $trocar }
  if ($a -match 'WPA3') { return Novo-Achado 'Wi-Fi' 'ok' 'Seu Wi-Fi usa a proteção mais atual' 'A conexão deste computador está cifrada com o padrão mais novo.' }
  if ($a -match 'WPA2') {
    if ($c -match 'TKIP') { return Novo-Achado 'Wi-Fi' 'atencao' 'Seu Wi-Fi usa uma cifra antiga (TKIP)' 'Além de menos segura, ela deixa a rede mais lenta.' $trocar }
    return Novo-Achado 'Wi-Fi' 'ok' 'Seu Wi-Fi usa uma boa proteção (WPA2)' 'Com uma senha forte, está adequado para uma casa.'
  }
  if ($a -match 'WPA') { return Novo-Achado 'Wi-Fi' 'critico' 'Seu Wi-Fi usa uma proteção ultrapassada (WPA)' 'O primeiro WPA tem falhas conhecidas e foi substituído há muitos anos.' $trocar }
  if ($a -match '^(Open|Abert|Abrir)') { return Novo-Achado 'Wi-Fi' 'critico' 'Seu Wi-Fi está sem senha' 'Qualquer pessoa por perto pode entrar na sua rede e tentar ver o que você faz.' $trocar }
  Novo-Achado 'Wi-Fi' 'sem' 'Não reconheci a proteção do seu Wi-Fi' "O Windows informou: $(Limpar $a 40)."
}

# ---------------------------------------------------------------- relatório

function Get-Pior($Achados) {
  foreach ($n in 'critico', 'atencao', 'dica', 'ok') { if (@($Achados | Where-Object { $_.Nivel -eq $n }).Count) { return $n } }
  'sem'
}

function Get-Veredito($Achados) {
  $essenciais = @($Achados | Where-Object { $_.Teste -in 'Portas', 'DNS' -and $_.Nivel -ne 'sem' })
  # Roteador ou DNS sem resposta nunca vira verde: um aparelho invadido pode anular o teste de propósito.
  $faltou = @($Achados | Where-Object { $_.Teste -in 'Portas', 'DNS' -and $_.Nivel -eq 'sem' -and $_.Alvo -ne 'modem' })
  switch (Get-Pior $Achados) {
    'critico' { @{ Cor='critico'; Frase='Sua rede precisa de conserto hoje'; Sub='Comece pelo primeiro item da lista. Cada um traz o passo a passo.' } }
    'atencao' { @{ Cor='atencao'; Frase='Sua rede pede alguns ajustes'; Sub='Não encontrei nada urgente, mas vale resolver os itens abaixo.' } }
    default {
      if (-not $essenciais.Count) { @{ Cor='sem'; Frase='Não deu para testar o suficiente'; Sub='Os testes principais não tiveram resposta. Veja os motivos abaixo.' } }
      elseif ($faltou.Count) { @{ Cor='sem'; Frase='O teste ficou incompleto'; Sub='Não encontrei problema no resto, mas uma parte importante não pôde ser testada. Veja o motivo abaixo.' } }
      else { @{ Cor='ok'; Frase='Nenhum problema no que foi testado'; Sub='Complete com os itens que só você pode conferir, no fim da página.' } }
    }
  }
}

function Novo-Relatorio($Achados, $Aparelhos) {
  $v = Get-Veredito $Achados
  $rot = @{ critico='Corrigir'; atencao='Ajustar'; dica='Dica'; ok='Certo'; sem='Não testado' }
  $leds = foreach ($t in 'Portas', 'UPnP', 'Modelo', 'Wi-Fi', 'DNS') {
    $n = Get-Pior @($Achados | Where-Object { $_.Teste -eq $t })
    "<li class=`"led $n`"><i></i><b>$(if ($t -eq 'DNS') { 'Bancos' } else { $t })</b><span>$($rot[$n])</span></li>"
  }
  $ordem = @{ critico=0; atencao=1; dica=2 }
  $fazer = foreach ($a in ($Achados | Where-Object { $ordem.ContainsKey($_.Nivel) } | Sort-Object { $ordem[$_.Nivel] })) {
    $p = ($a.Passos | ForEach-Object { "<li>$(Html $_)</li>" }) -join ''
    "<article class=`"$($a.Nivel)`"><p class=`"selo`">$($rot[$a.Nivel])</p><h3>$(Html $a.Titulo)</h3><p>$(Html $a.Explica)</p>$(if ($p) { "<ol>$p</ol>" })</article>"
  }
  $linha = { param($n) ($Achados | Where-Object { $_.Nivel -eq $n } | ForEach-Object { "<dt>$(Html $_.Titulo)</dt><dd>$(Html $_.Explica)</dd>" }) -join '' }
  $certo = & $linha 'ok'; $sem = & $linha 'sem'
  $lista = ($Aparelhos | ForEach-Object { "<li>$(Html $_)</li>" }) -join ''
@"
<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
<title>Roteador Seguro</title><style>
:root{--parede:#0f5866;--parede2:#0b4551;--gabinete:#e9eeec;--sombra:#c3cecb;--papel:#fafcfb;--tinta:#14323a;--fraca:#4b666d;--critico:#c92a2a;--atencao:#a86100;--dica:#1c6fa8;--ok:#177a45;--sem:#66777c}
*{box-sizing:border-box}body{margin:0;background:var(--papel);color:var(--tinta);font:17px/1.55 "Segoe UI",system-ui,sans-serif}
h1,h2,h3,.led b{font-family:Bahnschrift,"DIN Alternate","Segoe UI",sans-serif;line-height:1.12;margin:0}
.miolo{max-width:760px;margin:0 auto;padding:0 24px}
header{background:var(--parede);color:#fff;padding:34px 0 0}
header p{margin:0}.marca{font-family:Bahnschrift,sans-serif;font-size:18px}
h1{font-size:clamp(34px,6.4vw,58px);font-weight:600;margin:22px 0 12px;max-width:14em;text-wrap:balance}
.sub{font-size:19px;color:#d9ebee;max-width:34em}
.antenas{display:flex;justify-content:space-between;padding:0 9%;margin-top:34px}
.antenas i{width:13px;height:78px;background:var(--parede2);border-radius:7px 7px 0 0}
.aparelho{list-style:none;margin:0;padding:24px 20px 20px;display:grid;grid-template-columns:repeat(5,1fr);gap:8px;background:var(--gabinete);color:var(--tinta);border-radius:20px 20px 0 0;border-bottom:9px solid var(--sombra)}
.led{text-align:center;display:flex;flex-direction:column;align-items:center}
.led i{width:42px;height:11px;border-radius:6px;background:var(--c);box-shadow:0 0 13px var(--c);margin-bottom:11px}
.led b{font-size:18px;font-weight:600}.led span{font-size:14px;color:var(--fraca)}
.led.critico{--c:#ef3b36}.led.atencao{--c:#f5a300}.led.dica{--c:#2e9be6}.led.ok{--c:#1fb866}.led.sem{--c:#9fadac}.led.sem i{box-shadow:none}
.led.critico i{animation:pisca 1.1s steps(2,jump-none) 4}@keyframes pisca{50%{opacity:.15}}
main.miolo{padding-top:46px;padding-bottom:60px}h2{font-size:29px;font-weight:600;margin:46px 0 16px}main h2:first-child{margin-top:0}
article{border-left:7px solid var(--c);padding:2px 0 4px 22px;margin:0 0 34px}
article.critico{--c:var(--critico)}article.atencao{--c:var(--atencao)}article.dica{--c:var(--dica)}
article p{margin:7px 0}.selo{color:var(--c);font-weight:600;font-size:15px}h3{font-size:23px;font-weight:600}
ol{margin:12px 0 0;padding-left:24px}ol li{margin:7px 0;overflow-wrap:anywhere}article p{overflow-wrap:anywhere}
dt{font-weight:600}dd{margin:0 0 14px;color:var(--fraca)}
label{display:flex;gap:13px;padding:9px 0;cursor:pointer}input{width:21px;height:21px;flex:none;margin:3px 0 0;accent-color:var(--ok)}input:focus-visible{outline:3px solid var(--dica);outline-offset:2px}
label:has(:checked) span{color:var(--fraca);text-decoration:line-through}
.notas{color:var(--fraca);font-size:16px}
@media(max-width:560px){.aparelho{padding:18px 6px 16px;gap:2px}.led b{font-size:15px}.led span{font-size:12px}.led i{width:30px}}
@media(prefers-reduced-motion:reduce){.led i{animation:none!important}}
@media print{header{background:#fff;color:#000}.sub{color:#000}.antenas{display:none}}
</style></head><body>
<header><div class="miolo"><p class="marca">Roteador Seguro</p><h1>$($v.Frase)</h1><p class="sub">$($v.Sub)</p>
<div class="antenas" aria-hidden="true"><i></i><i></i></div><ul class="aparelho">$($leds -join '')</ul></div></header>
<main class="miolo">
$(if ($fazer) { "<h2>O que fazer</h2>$($fazer -join '')" })
$(if ($certo) { "<h2>O que está certo</h2><dl>$certo</dl>" })
$(if ($sem) { "<h2>O que não deu para testar</h2><dl>$sem</dl>" })
<h2>Só você pode conferir</h2>
<label><input type="checkbox"><span>Troquei a senha do painel do roteador. A da etiqueta ou "admin" não vale.</span></label>
<label><input type="checkbox"><span>A senha do Wi-Fi tem 12 caracteres ou mais e não é a mesma de outros serviços.</span></label>
<label><input type="checkbox"><span>O WPS, conexão por botão ou PIN, está desligado.</span></label>
<label><input type="checkbox"><span>O gerenciamento remoto, pela internet, está desligado.</span></label>
<label><input type="checkbox"><span>O aparelho está com a última atualização do fabricante ou da operadora.</span></label>
<label><input type="checkbox"><span>Visitas usam uma rede separada, se o aparelho tiver essa opção.</span></label>
<h2>Aparelhos testados</h2><ul>$lista</ul>
<h2>Limites deste teste</h2>
<p class="notas">Ele olha de dentro da sua casa. Não vê o que está aberto do lado da internet, não testa senhas e não garante que o aparelho nunca foi invadido. Nada foi alterado e nenhum dado da sua rede foi enviado. Este arquivo mostra endereços internos; evite publicá-lo.</p>
<p class="notas">Gerado em $(Get-Date -Format 'dd/MM/yyyy HH:mm') pela versão $script:Versao.</p>
</main></body></html>
"@
}

# ---------------------------------------------------------------- sequência dos testes

function Ler-Wifi { (netsh wlan show interfaces) -join "`n" }

function Registrar([string]$Alvo, $Itens) {
  foreach ($x in @($Itens | Where-Object { $_ })) { $x.Alvo = $Alvo; [void]$script:Achados.Add($x); Avisar @{ t='achado'; achado=$x } }
}

function Novos-Alvos($Rede, [string]$Segundo) {
  @{ Id='roteador'; Ip=$Rede.Roteador; Nome='roteador'; Etiqueta='' }
  if ($Segundo) { @{ Id='modem'; Ip=$Segundo; Nome='modem da operadora'; Etiqueta='' } }
}

function Descrever-Alvos {
  foreach ($a in $script:Casa) {
    $d = if ($a.Dados.Exibir) { ": $($a.Dados.Exibir)" } elseif ($a.Dados.Marca) { ", marca $($a.Dados.Marca)" }
    "$($a.Nome.Substring(0,1).ToUpper() + $a.Nome.Substring(1)), em $($a.Ip)$d"
  }
}

function Testar-Rede($Rede, $Alvos) {
  $script:Achados = New-Object Collections.ArrayList; $script:Casa = @($Alvos)
  Avisar @{ t='rede'; semfio=[bool]$Rede.SemFio; alvos=@($script:Casa | ForEach-Object { @{ id=$_.Id; nome=$_.Nome; ip=$_.Ip } }) }
  foreach ($a in $script:Casa) { Avisar @{ t='passo'; teste='Portas'; alvo=$a.Id }; Registrar $a.Id (Conferir-Portas $a.Ip $a.Nome) }

  Avisar @{ t='passo'; teste='UPnP'; alvo='roteador' }
  $upnp = Buscar-Upnp $Rede.IpLocal @($script:Casa | ForEach-Object { $_.Ip })
  foreach ($a in $script:Casa) {
    Avisar @{ t='passo'; teste='UPnP'; alvo=$a.Id }
    $a.Upnp = Get-DadosUpnp $a.Ip @($upnp[$a.Ip] | Where-Object { $_ }) $upnp.Falhou; Registrar $a.Id (Avaliar-Upnp $a.Upnp $a.Ip $a.Nome)
  }
  foreach ($a in $script:Casa) {
    Avisar @{ t='passo'; teste='Modelo'; alvo=$a.Id }
    $a.Dados = Identificar $a.Ip $a.Upnp $a.Etiqueta
    Registrar $a.Id (@(Avaliar-Modelo $a.Dados $a.Nome) + @(Avaliar-Servidor $a.Dados.Servidores $a.Nome))
  }
  Avisar @{ t='passo'; teste='Wi-Fi'; alvo='' }
  Registrar '' $(if ($Rede.SemFio) { Avaliar-Wifi (Ler-Wifi) } else { Novo-Achado 'Wi-Fi' 'sem' 'Este computador está ligado por cabo' 'Para conferir a proteção do Wi-Fi, rode o teste em um computador conectado a ele.' })
  Avisar @{ t='passo'; teste='DNS'; alvo='' }
  Registrar '' (Conferir-Dns $Rede.Roteador)
}

# ---------------------------------------------------------------- janela (usado pelo RoteadorSeguro.exe)

function Avisar-Fim {
  $v = Get-Veredito $script:Achados
  Avisar @{ t='fim'; cor=$v.Cor; frase=$v.Frase; sub=$v.Sub; achados=@($script:Achados); versao=$script:Versao
    aparelhos=@($script:Casa | ForEach-Object { @{ id=$_.Id; nome=$_.Nome; ip=$_.Ip; exibir=[string]$_.Dados.Exibir; marca=[string]$_.Dados.Marca } })
    relatorio=[string](Novo-Relatorio $script:Achados @(Descrever-Alvos)) }
}

function Testar-Casa {
  $rede = Get-RedeCasa
  if ($rede.Erro) { Avisar @{ t='erro'; texto=$rede.Erro }; return }
  if (-not $script:Numeros) { Carregar-Base }
  Testar-Rede $rede @(Novos-Alvos $rede (Get-SegundoAparelho $rede.Roteador))
  Avisar-Fim
}

function Aplicar-Etiqueta([string]$Alvo, [string]$Texto) {
  # Refaz só a avaliação do modelo, sem repetir os testes de rede.
  $a = $script:Casa | Where-Object { $_.Id -eq $Alvo } | Select-Object -First 1; $Texto = Limpar $Texto 60
  if (-not $a -or -not $a.Dados -or -not $Texto) { return }
  $ap = Buscar-Etiqueta $Texto; $exibir = if ($ap) { "$($ap.marca) $($ap.modelo)" } else { $Texto }
  $novo = @{ Aparelho=$ap; Texto="$Texto $exibir"; Exibir=$exibir; Marca=$a.Dados.Marca; Como='pela etiqueta'; Servidores=$a.Dados.Servidores; Operadora=@(Get-Operadora $ap) }
  $itens = @(Avaliar-Modelo $novo $a.Nome)
  if (-not $ap -and -not @($itens | Where-Object { $_.Nivel -ne 'sem' }).Count) { Avisar @{ t='etiqueta'; alvo=$Alvo; achou=$false; texto=$Texto }; return }
  $a.Dados = $novo
  foreach ($x in @($script:Achados | Where-Object { $_.Teste -eq 'Modelo' -and $_.Alvo -eq $Alvo })) { $script:Achados.Remove($x) }
  foreach ($x in $itens + @(Avaliar-Servidor $novo.Servidores $a.Nome | Where-Object { $_ })) { $x.Alvo = $Alvo; [void]$script:Achados.Add($x) }
  Avisar @{ t='etiqueta'; alvo=$Alvo; achou=$true; texto=$exibir }
  Avisar-Fim
}

# ---------------------------------------------------------------- tela preta

function Iniciar {
  Write-Host "`n  Roteador Seguro $script:Versao" -ForegroundColor Cyan
  Write-Host "  Só leitura: não pede senha, não altera nada e não envia dados da sua rede.`n"
  $rede = Get-RedeCasa
  if ($rede.Erro) { Write-Host "  $($rede.Erro)`n" -ForegroundColor Yellow; return }
  if (-not $Sim) {
    # O [string] é essencial: sem resposta, Read-Host devolve vazio e a comparação passaria direto.
    $r = [string](Read-Host '  Esta é a rede da sua casa, ou você tem permissão do dono para testá-la? (S/N)')
    if ($r -notmatch '^\s*s') { Write-Host "`n  Tudo bem, nada foi testado.`n"; return }
  }
  $alvos = @(Novos-Alvos $rede (Get-SegundoAparelho $rede.Roteador))
  Carregar-Base
  if (-not $Sim) {
    Write-Host "`n  Se puder, olhe a etiqueta embaixo do aparelho e digite o modelo ou o número da Anatel"
    Write-Host '  (parecido com 01234-20-05678). Se não quiser, aperte Enter.'
    if (-not $Etiqueta) { $Etiqueta = Read-Host '  Roteador' }
    if ($alvos.Count -gt 1 -and -not $EtiquetaModem) { $EtiquetaModem = Read-Host '  Modem da operadora' }
    Write-Host ''
  }
  $alvos[0].Etiqueta = $Etiqueta; if ($alvos.Count -gt 1) { $alvos[1].Etiqueta = $EtiquetaModem }
  $script:UltimoPasso = ''
  $script:AoAvisar = { param($e)
    if ($e.t -ne 'passo' -or $e.teste -eq $script:UltimoPasso) { return }
    $script:UltimoPasso = $e.teste
    Write-Host "  $(@{ 'Portas'='Procurando acessos remotos abertos'; 'UPnP'='Vendo se algo está aberto para a internet'; 'Modelo'='Identificando os aparelhos'; 'Wi-Fi'='Conferindo a proteção do Wi-Fi'; 'DNS'='Conferindo se os sites de banco são os verdadeiros' }[$e.teste])..."
  }
  Testar-Rede $rede $alvos
  $achados = @($script:Achados)

  $cor = @{ critico='Red'; atencao='Yellow'; dica='Cyan'; ok='Green'; sem='DarkGray' }; $sinal = @{ critico='CORRIGIR'; atencao='AJUSTAR'; dica='DICA'; ok='CERTO'; sem='NÃO TESTADO' }
  Write-Host ''
  foreach ($n in 'critico', 'atencao', 'dica', 'ok', 'sem') { $achados | Where-Object { $_.Nivel -eq $n } | ForEach-Object { Write-Host ('  {0,-12}' -f $sinal[$n]) -ForegroundColor $cor[$n] -NoNewline; Write-Host $_.Titulo } }
  $v = Get-Veredito $achados; Write-Host "`n  $($v.Frase)." -ForegroundColor $cor[$v.Cor]

  $arq = if ($Relatorio) { $Relatorio } else { Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'RoteadorSeguro.html' }
  $arq = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($arq)
  [IO.File]::WriteAllText($arq, (Novo-Relatorio $achados @(Descrever-Alvos)), (New-Object Text.UTF8Encoding $false))
  Write-Host "  Passo a passo: $arq`n"
  if (-not $NaoAbrir) { Start-Process $arq }
}

if ($MyInvocation.InvocationName -ne '.' -and -not $global:DadosEmbutidos) { Iniciar }
