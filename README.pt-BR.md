# Energy Slice

[English](README.md) | **Português (Brasil)**

[![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478CBF?logo=godotengine&logoColor=white)](https://godotengine.org)
[![Linguagem: GDScript](https://img.shields.io/badge/language-GDScript-355570)](https://docs.godotengine.org/pt-br/stable/tutorials/scripting/gdscript/index.html)
[![Renderizador: GL Compatibility](https://img.shields.io/badge/renderer-GL%20Compatibility-5A6B7B)](project.godot)
[![Plataforma: Windows](https://img.shields.io/badge/platform-Windows-0078D6)](export_presets.cfg)
[![Entrada: Kinect v1, Kinect v2, mouse](https://img.shields.io/badge/input-Kinect%20v1%20%7C%20Kinect%20v2%20%7C%20mouse-2E7D32)](#requisitos)
[![Licença: MIT](https://img.shields.io/badge/license-MIT-yellow)](LICENSE)
[![Documentação: en-US, pt-BR](https://img.shields.io/badge/docs-en--US%20%7C%20pt--BR-8A4FFF)](README.md)
[![Textos do jogo: en, de, pt-BR](https://img.shields.io/badge/game%20text-en%20%7C%20de%20%7C%20pt--BR-8A4FFF)](locales)
[![Último commit](https://img.shields.io/github/last-commit/lucthesloth/KinectGame)](https://github.com/lucthesloth/KinectGame/commits/main)

Seis minijogos para Kinect sobre uma cidade mais limpa, escolhidos numa
mesma tela inicial:

- **Energy Slice**, que em português aparece como "Corte a energia suja".
  Passe as mãos pelo petróleo, gás e carvão que voam e deixe passar água,
  vento e sol.
- **Separe o lixo.** Leve cada lixo da esteira para a lixeira da cor certa.
- **Cidade Verde.** Distribua um estoque limitado de árvores e painéis solares
  para que todos os bairros de uma cidade gerada cheguem às metas.
- **Guarda de Trânsito.** Troque os semáforos de uma cidade que cresce e
  mantenha o congestionamento pequeno pelo maior tempo que puder.
- **EcoBot.** Pegue cada item reciclável e leve para a lixeira certa em três setores
  da cidade, sem cronômetro e sem vidas.
- **Salvar e Descartar.** Leve a energia limpa até a estrutura dela e descarte
  a energia ruim, em três fases.

Todos os minijogos funcionam com o Kinect v1, o Kinect v2 e o mouse. O Kinect
v2 e o mouse também informam se a mão está aberta ou fechada. Separe o lixo,
Cidade Verde e Guarda de Trânsito usam a mão fechada como atalho, e cada um
tem um jeito completo de jogar sem ela.

O jogo foi feito para pessoas com deficiência intelectual, com amplitude de
movimento reduzida, que jogam sentadas ou que usam um braço só. Uma mão basta.
Se você usa as duas, cada mão tem o próprio cursor em todas as telas, e
qualquer uma delas aperta os botões. A calibração transforma o alcance que você
tem na tela inteira. Quem alcança dez centímetros joga na mesma área que quem
alcança oitenta.

O projeto Godot e o executável exportado ainda se chamam "City Power". A pasta
de salvamento em `user://` segue esse nome, então renomear o projeto apagaria
os ajustes salvos.

## Como jogar

A tela "Escolha um jogo" mostra um bloco grande para cada minijogo, mais
Jogar juntos, Ajustes e Créditos. Segure a mão parada sobre um bloco, ou clique nele,
para abrir. Energy Slice, Separe o lixo, Cidade Verde e Guarda de Trânsito
começam num painel com as instruções e o botão Começar. EcoBot e Salvar e
Descartar têm telas de início próprias, com o botão Jogar. Os painéis de
início, de pausa e de fim de todos os jogos têm o botão Jogos, que volta para
a tela de jogos.

O ajuste Dificuldade vale para todos os minijogos, menos EcoBot e Salvar e
Descartar. A [wiki do KinectGame](https://github.com/lucthesloth/KinectGame/wiki)
tem as regras e os níveis de dificuldade de cada jogo.

### Energy Slice

- Corte PETRÓLEO, GÁS e CARVÃO para fazer pontos. Cortes com menos de 1,4
  segundo de intervalo formam um combo, e cada corte passa a valer de 10 até
  50 pontos.
- Cortar ÁGUA, VENTO ou SOL tira uma vida. Deixar uma fonte fóssil cair por
  baixo da tela ou sair por uma das laterais também.
- Você começa com três vidas. Com menos de três, doze cortes fósseis sem
  cortar nenhuma renovável devolvem uma vida.
- Os alvos chegam cada vez mais rápido nos primeiros 95 segundos. Depois de 11
  segundos, as fontes fósseis podem vir em dupla, e depois de 38 segundos, em
  trio. Assim, um movimento longo corta várias de uma vez.
- O ajuste Dificuldade muda o jeito como os alvos voam. No Fácil, os alvos
  sobem a alturas diferentes e ficam lentos até quase parar, depois voltam a acelerar. O Normal
  lança os alvos para cima e deixa eles caírem de volta. O Difícil mistura
  lançamentos em diagonal, que atravessam a tela a partir de uma lateral, e
  lançamentos altos, que saem por cima e voltam caindo.
- Um arco na parte de baixo da tela mostra de onde vem o próximo alvo: âmbar
  para fóssil, verde-azulado para renovável. Todo alvo também tem um nome
  escrito, então você nunca precisa distinguir cores.
- Se o sensor perder você de vista, o jogo congela até te encontrar de novo.
  Perder o rastreamento nunca custa uma vida.
- Quando as vidas acabam, aparece "Fim da rodada" com a sua pontuação e o
  botão Jogar de novo.

## Requisitos

- Godot 4.7.2 ou mais recente. O projeto usa só GDScript, então a versão
  padrão do Godot serve.
- Opcional: um Kinect para Xbox 360 (v1) com o Kinect for Windows Runtime 1.8,
  ou um Kinect para Xbox One (v2) com o Runtime 2.0, no Windows com o .NET
  Framework 4.8. As pontes já vêm compiladas, então o SDK só é necessário para
  recompilar uma delas.
- Sem sensor, o adaptador de mouse controla tudo, em qualquer sistema onde o
  Godot roda.
- O Kinect v1 roda todos os minijogos. Ele não distingue mão aberta de mão
  fechada, então os atalhos de mão fechada precisam de um Kinect v2 ou do
  mouse.

## Primeiros passos

### Clone com o submódulo

O código do Kinect fica em `addons/utfpr_kinect/`, um submódulo git que vem de
[lucthesloth/utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect).
Clone junto com os submódulos:

```bash
git clone --recurse-submodules https://github.com/lucthesloth/KinectGame.git
```

Se você já clonou sem eles, baixe o submódulo:

```bash
git submodule update --init
```

Sem o submódulo a pasta fica vazia e o projeto não consegue carregar os
autoloads.

### Abra e rode

Abra a pasta no editor do Godot e aperte Play, ou rode pelo terminal:

```bash
godot --path .
```

Na primeira vez o jogo abre a calibração e depois a tela de jogos. Nas
próximas vezes, abre direto a tela de jogos.

### Jogue com o Kinect

Conecte o sensor e abra o jogo. O próprio jogo inicia a ponte, tentando
primeiro a do v2 e depois a do v1. Na calibração, se uma das mãos não
aparecer, a outra assume depois de alguns segundos.

### Jogue com o mouse

Sem Kinect conectado, o adaptador de mouse e teclado assume. Aperte Espaço ou
Enter para pular a calibração e usar os ajustes padrão. Pular salva um perfil
padrão, então você só vê a calibração uma vez. Para nem tentar iniciar a
ponte, acrescente `-- --no-bridge` ao comando.

### Teste sem sensor

O SimBridge envia um esqueleto simulado pelo protocolo real:

```bash
godot --path . -- --bridge-variant=sim
```

A página [Primeiros Passos](https://github.com/lucthesloth/KinectGame/wiki/Primeiros-Passos)
da wiki mostra como rodar ele à mão, escolhendo o alcance ou o movimento.

## Controles

| Entrada | O que faz |
| --- | --- |
| Passar a mão através de um alvo | Corta o alvo. Mão parada nunca corta. |
| Segurar o botão esquerdo do mouse e arrastar | Corta com o mouse. |
| Segurar a mão parada sobre um botão ou um bloco da tela de jogos | Aperta o botão depois do seu tempo para selecionar. Clicar também funciona. |
| Fechar a mão, ou segurar o botão esquerdo do mouse | Separe o lixo: pega um item, e abrir a mão sobre uma lixeira solta o item. Cidade Verde: coloca uma árvore ou um painel solar no quadrado embaixo da mão. Guarda de Trânsito: escolhe o semáforo embaixo da mão. Só no Kinect v2 e no mouse. |
| Segurar a mão sobre um semáforo | Guarda de Trânsito: abre o sinal da rua desse semáforo. |
| Setas, `Espaço` | Guarda de Trânsito, no cruzamento mais perto da mão ou do mouse: Esquerda ou Direita para a rua da esquerda para a direita, Cima ou Baixo para a rua de cima para baixo, Espaço para trocar. |
| `Esc`, ou a mão parada no canto Pausar | Pausa e continua. Mão passando a mais de 420 px/s não conta. |
| `Espaço` ou `Enter` na calibração | Pula a calibração e usa os ajustes padrão. |
| Tocar a cabeça com a mão direita por 0,3 s | Só no Kinect: você passa a ser o jogador que o jogo acompanha. No Jogar juntos isso só vale fora de uma rodada: quem tem lugar vira o líder, e quem não tem assume o lugar do líder. |
| `F1` | Abre o painel de depuração da entrada. |
| `F2` | Refaz a calibração. |

Cada rodada, e cada volta da pausa, espera ver a sua mão ou o mouse por um
segundo e depois conta a partir de 3.

## Ajustes de acessibilidade

A tela de jogos e os painéis de início e de pausa de cada minijogo têm o botão
Ajustes. Os painéis de fim do Energy Slice, do Separe o lixo, do Cidade Verde e
do Guarda de Trânsito também têm. Para escolher uma
opção, segure a mão parada sobre ela. Ajustes com mais de dois valores abrem
uma lista com todas as opções. Os de dois valores trocam com uma segurada.

| Página | Opções |
| --- | --- |
| Movimento e seleção | Tempo para selecionar, Distância do movimento, Posição (Sentado ou Em pé), Estabilizar a mão, Calibrar movimentos, e Ponteiros em grupo enquanto o Jogar juntos estiver ativo |
| Dificuldade, som e idioma | Idioma, Dificuldade (Fácil, Normal, Difícil), Som (volume, música e instruções por voz), Fonte para dislexia, Tela mais calma, Restaurar padrões, Opções por jogo |
| Opções por jogo | Rastro da mão, Estilo dos itens (Clássico (A), Estilizado (B)), Gráficos extras, Tamanho da mão, Fundo, Remover itens difíceis, Um semáforo grande |

A primeira página vem do módulo do Kinect. A segunda tem os ajustes do jogo
inteiro, mas a Dificuldade não muda o EcoBot nem o Salvar e Descartar. Rastro da
mão, Estilo dos itens, Gráficos extras e Tamanho da mão só mudam o Energy Slice.
O Fundo muda o Energy Slice, o Separe o lixo e a tela de início do Salvar e
Descartar. Remover itens difíceis muda o Separe o lixo, e Um semáforo grande muda
o Guarda de Trânsito. O Estilo dos itens escolhe os modelos 3D: o conjunto da Kenney ou um
conjunto estilizado feito para este jogo, e a lista mostra uma amostra 3D de cada um.
Gráficos extras vem desligado. Ligue para ter um brilho nas bordas, um
contorno mais forte e o fogo do combo, que começa no combo 2 e chega ao máximo
no 8. Com a Tela mais calma ligada, o fogo vira um brilho parado, sem chamas
nem brasas.

Sair dos Ajustes leva de volta à tela de jogos ou ao minijogo de onde você
abriu os Ajustes. Não existe ajuste para escolher a
mão que joga, porque as duas mãos sempre têm o próprio cursor. A voz de texto
para fala do sistema lê as instruções da calibração, a não ser que exista uma
gravação em `assets/audio/narration/`.

## Jogar juntos

A tela de jogos e os painéis de início do Energy Slice, do Separe o lixo, do
Cidade Verde e do Guarda de Trânsito têm o botão Jogar juntos. O EcoBot e o
Salvar e Descartar não têm. Ele abre uma sala que chama cada
jogador na sua vez para levantar a mão: primeiro o Jogador 1, depois o Jogador
2, até 6 jogadores com o Kinect v2, 2 com o Kinect v1 e 1 com o mouse.

- Cada jogador da sala tem um cursor colorido com uma etiqueta como "P1".
  Qualquer um deles pode segurar Começar.
- No Energy Slice, todo mundo joga na mesma tela, com pontos e vidas
  compartilhados. O Separe o lixo traz os itens mais rápido
  para cada jogador a mais, e o Guarda de Trânsito começa com um cruzamento por
  jogador, e qualquer um pode trocar qualquer semáforo.
- O modo de ponteiro Duas mãos deixa cada jogador usar as duas mãos.
- As sombras dos corpos no Kinect mostram quem está jogando. A rodada continua
  se um jogador sair do rastreamento enquanto outro ainda está sendo visto.
- Durante a partida, quem controla a pausa é o líder: o jogador com o menor número,
  até alguém tocar a cabeça com a mão direita entre as rodadas.

Os detalhes da sala, da lista de jogadores e das pontes estão na
[wiki do utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect/wiki).

## Rodando os testes

Cada suíte é um script `SceneTree` sem interface que sai com código 0 quando
passa. Os scripts de execução importam o projeto uma vez, rodam as 17 suítes do
jogo em `tests/` e as 12 do módulo em `addons/utfpr_kinect/tests/`, e apontam o
`user://` para uma pasta temporária. Assim o seu perfil salvo fica intacto.

```bash
GODOT=/caminho/para/godot tests/run_tests.sh
GODOT=/caminho/para/godot tests/run_tests.sh test_lobby.gd test_shadow_receiver.gd
```

```powershell
./tests/run_tests.ps1 -Godot C:\Godot\Godot_v4.7.2-stable_win64_console.exe
./tests/run_tests.ps1 -Suite test_lobby.gd, test_shadow_receiver.gd -Keep
```

`--keep` ou `-Keep` guarda os logs mesmo quando todas as suítes passam. Os
scripts pulam o `test_bridge_integration.gd`, que precisa do SimBridge rodando
antes.

## Exportando uma build

O `export_presets.cfg` tem um único preset, "Windows Desktop". Ele gera um
`City Power.exe` x86_64 na raiz do projeto, com os dados do jogo embutidos no
executável.

Para um único exe que já carrega as pontes, rode o script de release no Windows
ou no Linux. Ele recompila as pontes e grava `utility-scripts/dist/City Power.exe`.

```
utility-scripts\build_release.cmd -Godot C:\Godot\Godot_v4.7.2-stable_win64_console.exe
GODOT=/caminho/para/godot utility-scripts/build_release.sh
```

Ele precisa dos modelos de exportação do Godot da mesma versão do seu editor e do
.NET SDK 7.0 ou mais novo. Uma ponte de sensor sem o Kinect SDK mantém a build
de `prebuilt/`, e o script mostra um aviso. O runtime do Kinect continua sendo
uma instalação à parte na máquina do jogo.

O jogo extrai as pontes para `bridge/<Nome>/` ao lado do exe antes de iniciar uma
delas, ou para a pasta de dados do usuário se a pasta do exe for somente leitura.
Um arquivo que já está lá não é trocado, então apague uma pasta `bridge/` copiada
à mão antes de rodar uma build nova ao lado dela.

Para exportar sem o script:

1. Instale os modelos de exportação do Godot da mesma versão do seu editor.
2. No editor, abra **Projeto > Exportar**, escolha "Windows Desktop" e
   exporte.
3. Para cada ponte que você quiser distribuir, copie
   `addons/utfpr_kinect/bridge/prebuilt/<Nome>/` para `bridge/<Nome>/` ao lado
   do executável. O Godot não empacota a pasta das pontes.

O filtro de exclusão do preset está vazio, então os testes do módulo vão junto
com o jogo. Adicione `addons/utfpr_kinect/tests/*` ao filtro para deixá-los
de fora.

## Estrutura do projeto

```
addons/utfpr_kinect/   módulo do Kinect, um submódulo git
utility-scripts/       script de build de release, oculto para o Godot
autoload/              AudioManager, SaveManager, LocalizationManager, GameManager, SceneManager
minigames/common/      a base comum dos minijogos, o palco 3D e shaders compartilhados
minigames/<id>/        uma pasta por minijogo: jogo, regras, palco
ui/                    cena de boot, a tela de jogos e as páginas de ajustes
scenes/                main.tscn, hub.tscn, credits.tscn, settings.tscn, minigames/<id>.tscn
data/                  a lista de minijogos, a busca de ícones, textos da narração e ajustes do jogo
locales/               en.json, de.json, pt-br.json
assets/                modelos da Kenney e gerados, tema da interface, fundos, áudio, a arte dos jogos do grupo
tools/                 scripts que geram o tema, os vetores, os sons e os modelos
tests/                 suítes sem interface e os dois scripts de execução
docs/                  arquitetura, contratos e registro de assets
```

## Documentação

- A [wiki do KinectGame](https://github.com/lucthesloth/KinectGame/wiki) é um
  guia em português e inglês.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explica as camadas, as pastas e
  o fluxo entre as cenas.
- [docs/CONTRACTS.md](docs/CONTRACTS.md) lista toda classe, sinal e método
  público.
- [docs/ASSETS.md](docs/ASSETS.md) diz de onde veio cada asset e qual é a sua
  licença.
- A [wiki do utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect/wiki)
  cobre a API de entrada, as pontes, o protocolo e o multijogador.

A pasta `docs/` é a referência completa e está em inglês.

## Créditos

Lucas Ribeiro de Carvalho, estudante, e
[UTFPR](https://www.utfpr.edu.br). Os efeitos sonoros são arquivos CC0 do
[OpenGameArt.org](https://opengameart.org), de qubodup, artisticdude, Robin Lamb, rubberduck, themightyglider, looneybits, PWL e Kenney.
A música também vem de lá: Eye of the Storm, de Joth, e Summer Park, de Scribe (CC0),
e Drum Dirty Loop, de Gega, Mysterious Calm, de bart, e Happy Land, de Retimer, da
[WrathGames Studio](http://wrathgames.com/blog) (CC BY 3.0). A licença MIT não cobre a
música. O [docs/ASSETS.md](docs/ASSETS.md) diz qual faixa toca onde, com os links.

Os objetos 3D, o cursor, os painéis, as fontes e os ícones vêm da [Kenney](https://kenney.nl) e estão sob CC0 1.0 Universal:
[City Kit Industrial](https://kenney.nl/assets/city-kit-industrial) 2.0,
[Nature Kit](https://kenney.nl/assets/nature-kit) 2.1,
[Car Kit](https://kenney.nl/assets/car-kit) 3.1,
[Train Kit](https://kenney.nl/assets/train-kit) 1.1,
[Mini Characters](https://kenney.nl/assets/mini-characters) 1.0,
[City Kit Roads](https://kenney.nl/assets/city-kit-roads) 2.2,
[City Kit Commercial](https://kenney.nl/assets/city-kit-commercial) 2.1,
[City Kit Suburban](https://kenney.nl/assets/city-kit-suburban) 2.0,
[Survival Kit](https://kenney.nl/assets/survival-kit) 2.0,
[Mini Forest](https://kenney.nl/assets/mini-forest) 1.0,
[Food Kit](https://kenney.nl/assets/food-kit) 2.0,
[Cursor Pack](https://kenney.nl/assets/cursor-pack) 1.1,
[UI Pack](https://kenney.nl/assets/ui-pack) 2.0,
[Game Icons](https://kenney.nl/assets/game-icons) 1.0 e
[Board Game Icons](https://kenney.nl/assets/board-game-icons).

Os fundos de folhas foram cedidos para este projeto. Scripts em `tools/` geram
a mira, o anel de seleção, os arquivos de efeitos sonoros, os modelos estilizados do
Energy Slice, os itens do Separe o lixo que faltam no Food Kit e as lixeiras dele. A lista completa, com os
caminhos dos arquivos, está em [docs/ASSETS.md](docs/ASSETS.md).

EcoBot e Salvar e Descartar foram feitos pelos colegas de grupo João K. e Lucas Stadler. A arte deles, em
`assets/ecobot/` e `assets/salvar_e_descartar/`, veio com os jogos, sem
informação de origem nem de licença. Veja [docs/ASSETS.md](docs/ASSETS.md).

## Licença

O código deste repositório está sob a [Licença MIT](LICENSE). Os assets de
terceiros mantêm as próprias licenças, que ficam ao lado deles em `assets/`.
A origem e a licença da arte em `assets/ecobot/` e
`assets/salvar_e_descartar/` ainda não foram confirmadas. O módulo `addons/utfpr_kinect` é um repositório separado, também sob a
[Licença MIT](https://github.com/lucthesloth/utfpr_kinect/blob/main/LICENSE).
