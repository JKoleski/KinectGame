[English](Assets-and-Credits)

Todo asset de fora tem uma linha no
[docs/ASSETS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ASSETS.md),
em inglês, com o pacote, o arquivo e a licença. Esta página é o resumo.

## Pacotes da Kenney

Todos estão sob CC0 1.0 Universal e vêm da [Kenney](https://kenney.nl). O
crédito é bem-vindo, mas não é obrigatório. O texto da licença de cada pacote
fica ao lado das cópias no repositório.

| Pacote | Versão | Usado em |
| --- | --- | --- |
| [City Kit Industrial](https://kenney.nl/assets/city-kit-industrial) | 2.0 | os alvos Clássico (A) de petróleo, gás, água, vento e sol |
| [Nature Kit](https://kenney.nl/assets/nature-kit) | 2.1 | o alvo Clássico (A) de carvão |
| [Cursor Pack](https://kenney.nl/assets/cursor-pack) | 1.1 | o cursor da mão |
| [UI Pack](https://kenney.nl/assets/ui-pack) | 2.0 | painéis, estrelas de vida |
| [Game Icons](https://kenney.nl/assets/game-icons) | 1.0 | ícones dos ajustes, o X do Salvar e Descartar |
| [Board Game Icons](https://kenney.nl/assets/board-game-icons) | | ícones dos ajustes |

## Alvos

O ajuste Estilo dos itens escolhe um de dois conjuntos de modelos. Os caminhos
ficam dentro de `assets/models/`.

| Alvo | Clássico (A) | Estilizado (B) |
| --- | --- | --- |
| Petróleo | `industrial/detail-tank-large.glb` | `stylized/oil.glb`, um tambor preto com nervuras |
| Gás | `industrial/detail-tank.glb` | `stylized/gas.glb`, um botijão vermelho-alaranjado |
| Carvão | `nature/rock_largeA.glb` | `stylized/coal.glb`, quatro pedras escuras facetadas |
| Água | `industrial/water-tower.glb` | `stylized/water.glb`, uma gota azul lisa com um brilho branco |
| Vento | `industrial/windmill-low.glb` | `stylized/wind.glb`, uma turbina branca de três pás com rotor que gira |
| Sol | `industrial/solar-panel-landscape.glb` | `stylized/solar.glb`, um painel azul inclinado sobre um poste curto |

O Energy Slice carrega só esses seis modelos da Kenney. Para usar outro,
baixe o pacote na página dele e copie o modelo junto com a pasta `Textures/`
do pacote.

## Feito para este projeto

- Os três fundos de folhas em `assets/ui/backgrounds/` foram cedidos para este
  projeto.
- Entre os ícones de `assets/ui/theme/icons/` feitos para o jogo estão
  `globe.svg`, `comet.svg`, `tiles.svg`, `leaf.svg`, `robot.svg` e
  `wind_turbine.svg`. O `data/ui_icons.gd` encontra um ícone pelo nome do arquivo,
  e um ícone que o módulo já traz, como `seat.svg` ou `wave.svg`, fica só em
  `addons/utfpr_kinect/ui/theme/icons/`.
- `tools/build_ui_vectors.py` gera a mira e os 21 quadros do anel de seleção.
- `tools/build_sfx.py` monta os efeitos sonoros a partir dos originais do
  OpenGameArt.org.
- `tools/build_ui_theme.gd` gera o tema do jogo,
  `assets/ui/theme/game_theme.tres`.
- `tools/build_models.py` gera os seis modelos do Estilizado (B) em
  `assets/models/stylized/` usando só a biblioteca padrão do Python. Eles
  seguem a licença MIT do projeto. Cada um fica abaixo de 2.500 triângulos,
  usa cores simples sem textura e sai idêntico, byte a byte, a cada geração.

Para gerar de novo:

```bash
python tools/build_ui_vectors.py
python tools/build_sfx.py
python tools/build_models.py
godot --headless --path . -s tools/build_ui_theme.gd
```

`python tools/build_models.py --check` confere os arquivos dos modelos sem
gravar nada.

## Arte do EcoBot e do Salvar e Descartar

Os dois colegas de grupo do dono do projeto forneceram a arte de `assets/ecobot/` e
`assets/salvar_e_descartar/`. Os zips não trazem informação de origem nem de
licença. O dono precisa confirmar a origem e a licença antes de distribuir o jogo.

## Som

O jogo toca uma faixa em loop em cada tela: Eye of the Storm, de Joth, e Summer Park, de Scribe (CC0), e Drum Dirty Loop, de Gega, Mysterious Calm, de bart, e Happy Land, de Retimer, da WrathGames Studio (CC BY 3.0). O EcoBot usa a faixa do Cidade Verde, e o Salvar e Descartar usa a do Separe o lixo. Ele também toca 21 efeitos sonoros, todos arquivos CC0 do
[OpenGameArt.org](https://opengameart.org), de qubodup, artisticdude, Robin Lamb, rubberduck, themightyglider, looneybits, PWL e Kenney. O docs/ASSETS.md
diz qual arquivo toca quando e de onde cada um veio.

O `tools/build_sfx.py` dá a cada arquivo um início e um fim suaves e mantém os
picos em -6 dB ou menos, porque um estalo é pior do que nenhum som para quem se
assusta fácil.

Ainda não existem gravações de narração. As instruções da calibração e as falas
do EcoBot e do Salvar e Descartar usam a voz de texto para fala do sistema. Para adicionar gravações, veja
[Acessibilidade e Ajustes](Acessibilidade-e-Ajustes).

## Regras para mexer nos modelos

- Mantenha a pasta de cada pacote inteira. Os GLBs da Kenney apontam para
  `Textures/colormap.png` por caminho relativo. Se você tirar um `.glb` de
  perto dessa pasta, o Godot importa o modelo sem textura e sem nenhum erro.
- O Nature Kit não tem colormap. Os modelos dele usam cores nos vértices, então
  um modelo do Nature Kit sem textura está certo.
- Todos os modelos de um pacote dividem um único material `colormap`. Mudar a
  cor dele muda todos os modelos do pacote. Mude a cor de uma cópia ou use uma
  substituição por superfície.
- `assets/kenney/` guarda as licenças dos pacotes. A pasta tem um `.gdignore`, então o Godot nunca importa ela.
- O jogo ajusta todo objeto, dos dois conjuntos, para o lado maior medir 1, e
  centraliza o objeto na caixa que envolve o modelo de verdade. Assim ele gira
  em torno do próprio meio. Foi isso que corrigiu o painel solar da Kenney,
  que antes girava fora do centro.
- Todo objeto tem um contorno brilhante, laranja para fóssil e azul para
  renovável. O `minigames/energy_slice/shaders/model_outline.gdshader`
  desenha esse contorno como um casco invertido: uma cópia da malha empurrada
  para fora ao longo das normais médias, para as quinas não racharem.
- No Estilizado (B), as pás e o cubo da turbina são o nó filho `Rotor`, com a
  origem no centro do cubo. É esse nó que o jogo gira.
