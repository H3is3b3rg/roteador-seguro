# Rede de mentira para apresentações: RoteadorSeguro.exe --demo
# Troca só as funções que tocam a rede. As avaliações são as mesmas do programa.

function Get-RedeCasa { @{ Roteador='192.168.0.1'; IpLocal='192.168.0.23'; SemFio=$true } }
function Get-SegundoAparelho { Start-Sleep -Milliseconds 300; '192.168.1.1' }
function Test-Portas([string]$Ip, [int[]]$Portas) { Start-Sleep -Milliseconds 1300; if ($Ip -eq '192.168.0.1') { 23, 80 } else { 80, 443 } }
function Test-Servico { Start-Sleep -Milliseconds 300; 'respondeu' }
function Buscar-Upnp { Start-Sleep -Milliseconds 1800; @{ Falhou=$false } }
function Get-DadosUpnp([string]$Ip) {
  Start-Sleep -Milliseconds 300
  if ($Ip -ne '192.168.0.1') { return @{ Modelo=''; Ativo=$false; Portas=@() } }
  @{ Modelo=''; Ativo=$true; Portas=@([pscustomobject]@{ Externa='8554'; Interna=554; Aparelho='192.168.0.50'; Proto='TCP'; Nome='camera' }) }
}
function Identificar([string]$Ip) {
  Start-Sleep -Milliseconds 900
  if ($Ip -ne '192.168.0.1') { return @{ Aparelho=$null; Texto=''; Exibir=''; Marca='Arris'; Como=''; Servidores=@(); Operadora=@() } }
  $ap = Buscar-Etiqueta 'DIR-610'
  @{ Aparelho=$ap; Texto="$($ap.marca) $($ap.modelo)"; Exibir="$($ap.marca) $($ap.modelo)"; Marca='D-Link'; Como=''; Servidores=@(); Operadora=@() }
}
function Ler-Wifi { Start-Sleep -Milliseconds 500; "    Autenticação : WPA2-Personal`n    Codificação : CCMP" }
function Resolver-Pc { '203.0.113.10' }
function Resolver-Servidor { '203.0.113.10' }
function Test-Certificado { Start-Sleep -Milliseconds 420; 'ok' }
