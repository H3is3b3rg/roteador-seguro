# Roteador Seguro

Verifica a segurança do roteador e do modem da sua casa e explica, em português simples, o que fazer.
Funciona com aparelho comprado em loja ou entregue pela operadora (Claro, Vivo, TIM, Nio e outras).

![Tela do Roteador Seguro com dados fictícios: o roteador mostra o resultado de cada teste em uma luz](docs/tela.png)

> **Versão 0.4, em teste.** Foi experimentada em uma única casa. Avise se algo parecer errado.

## Como usar

1. Baixe o `RoteadorSeguro.exe` na [página de versões](https://github.com/H3is3b3rg/roteador-seguro/releases) e dê dois cliques.
2. Clique em **Testar minha rede**. Leva menos de um minuto.
3. Siga o passo a passo. Se o modelo não for reconhecido, digite o que está na etiqueta do aparelho.

Precisa de Windows 10 ou 11. Não instala nada e não pede administrador.

**O Windows pode mostrar "O Windows protegeu o computador".** Isso acontece com programas novos e sem
assinatura digital. Só continue, em *Mais informações* e *Executar assim mesmo*, se você baixou o arquivo
da [página de versões](https://github.com/H3is3b3rg/roteador-seguro/releases) deste projeto.

Quer conferir o arquivo? O `.exe` é compilado pelo próprio GitHub a partir deste código, com comprovante
público de origem: `gh attestation verify RoteadorSeguro.exe --repo H3is3b3rg/roteador-seguro`.

Prefere não usar o `.exe`? Baixe o projeto, extraia o ZIP e abra `Iniciar.cmd`: são os mesmos testes, em
uma tela de texto.

## O que ele verifica

| Teste | O que procura |
|---|---|
| Portas | Telnet, FTP, SSH e compartilhamento de arquivos ligados no aparelho |
| DNS | Se os sites de banco abertos na sua rede são os verdadeiros |
| UPnP | Portas da sua casa abertas para a internet |
| Wi-Fi | Rede sem senha ou com proteção antiga |
| Modelo | Idade, fim de suporte e falhas conhecidas |

Os quatro primeiros **não dependem de marca**. O modelo é procurado em uma base com 3.888 registros
de aparelhos de rede homologados pela Anatel. Se ele não for encontrado, os outros testes valem do mesmo jeito.

## Privacidade e limites

- Só lê. Não pede senha, não tenta entrar no painel, não explora falhas e não altera nada.
- Não envia dados da sua rede. Ele abre conexões com sites de bancos e do governo para conferir o
  certificado e, só se algo parecer errado, pergunta à Cloudflare o endereço verdadeiro desses sites.
  Também manda um ping na direção de 1.1.1.1 (Cloudflare) e, se preciso, 8.8.8.8 (Google), que é
  descartado no segundo aparelho do caminho: serve para achar o modem.
- Recusa redes de empresa com domínio e computadores com VPN ligada, e não testa endereços fora da sua casa.
- Olha de dentro da rede: **não vê** o que está exposto do lado da internet nem testa senhas.
- O teste de DNS confere só endereços IPv4. Um desvio feito apenas em IPv6 passa sem ser notado.
- Um resultado verde quer dizer "nada encontrado no que foi testado", não "impossível de invadir".
- O relatório mostra endereços internos. Evite publicá-lo.

Use só na sua rede ou com permissão do dono.

## Como o programa funciona

O `.exe` roda o mesmo `RoteadorSeguro.ps1` deste projeto e mostra a tela em uma janela do Edge (ou do
navegador que houver). A janela conversa com o programa por um endereço que só existe dentro do seu
computador e exige uma chave nova a cada abertura. Ao fechar a janela, o programa encerra.

Para gerar o seu próprio `.exe`, sem instalar nada: `powershell -ExecutionPolicy Bypass -File programa\Compilar.ps1`.

Para apresentar com dados fictícios, sem tocar na rede: `RoteadorSeguro.exe --demo`.

## Para quem quer ajudar

- `programa/index.html`: a tela. `programa/Programa.cs`: a janela e o servidor local.
- `dados/alertas.csv`: modelos com falha pública. Inclua sempre a fonte.
- `dados/operadoras.csv`: modelos que as operadoras entregam. Inclua sempre a fonte.
- `ferramentas/AtualizarBase.ps1`: refaz a base a partir dos dados abertos.
- `testes/Testar.ps1`: rode antes de propor uma mudança. Inclui um roteador simulado.
  Com `-Parte dns` (ou `modelos`, `portas`, `upnp`, `defesa`, `janela`) roda só um pedaço.

O ano mostrado é o do **número de homologação**, não o de fabricação. Um mesmo modelo pode ter mais de
um número; sem a etiqueta, vale o mais recente, para não acusar à toa.

## Fontes

- [Anatel, produtos homologados](https://dados.gov.br/dados/conjuntos-dados/produtos-de-telecomunicacoes-homologados-pela-anatel), dados abertos, filtrados e resumidos. Este projeto não é da Anatel nem tem o aval dela.
- [Ato nº 2.436/2023 da Anatel](https://informacoes.anatel.gov.br/legislacao/atos-de-certificacao-de-produtos/2023/1850-ato-2436), regras de segurança para modems e roteadores.
- [Catálogo KEV da CISA](https://www.cisa.gov/known-exploited-vulnerabilities-catalog) e avisos dos fabricantes.
- [IEEE](https://standards-oui.ieee.org/), prefixos de endereço MAC.

Achou uma falha de segurança no programa? Avise por [relato privado](https://github.com/H3is3b3rg/roteador-seguro/security/advisories/new).

Código sob a licença MIT. Os dados seguem as condições de cada fonte.
