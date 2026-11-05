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
| [UI Pack](https://kenney.nl/assets/ui-pack) | 2.0 | painéis, estrelas de vida, as fontes Kenney Future, dois sons de clique |
| [Game Icons](https://kenney.nl/assets/game-icons) | 1.0 | ícones dos ajustes |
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

Só esses seis modelos da Kenney estão em `assets/models/`. Para usar outro,
baixe o pacote na página dele e copie o modelo junto com a pasta `Textures/`
do pacote.

## Feito para este projeto

- Os três fundos de folhas em `assets/ui/backgrounds/` foram cedidos para este
  projeto.
- Seis ícones em `assets/ui/theme/icons/` foram feitos para o jogo:
  `globe.svg`, `seat.svg`, `wave.svg`, `comet.svg`, `tiles.svg` e `leaf.svg`.
- `tools/build_ui_vectors.py` gera a mira e os 21 quadros do anel de seleção.
- `tools/build_audio.py` gera o `minigame_success.wav`, o som de vida extra,
  usando só a biblioteca padrão do Python.
- `tools/build_ui_theme.gd` gera o tema do jogo,
  `assets/ui/theme/game_theme.tres`.
- `tools/build_models.py` gera os seis modelos do Estilizado (B) em
  `assets/models/stylized/` usando só a biblioteca padrão do Python. Eles
  seguem a licença MIT do projeto. Cada um fica abaixo de 2.500 triângulos,
  usa cores simples sem textura e sai idêntico, byte a byte, a cada geração.

Para gerar de novo:

```bash
python tools/build_ui_vectors.py
python tools/build_audio.py
python tools/build_models.py
godot --headless --path . -s tools/build_ui_theme.gd
```

`python tools/build_models.py --check` confere os arquivos dos modelos sem
gravar nada.

## Som

O jogo não tem música. Três efeitos sonoros tocam:

| Arquivo | Toca quando | Origem |
| --- | --- | --- |
| `confirm.ogg` | uma seleção termina, uma etapa da calibração é registrada ou uma fonte fóssil é cortada | Kenney UI Pack 2.0 |
| `lights_off.ogg` | uma renovável é cortada ou uma fonte fóssil escapa | Kenney UI Pack 2.0 |
| `minigame_success.wav` | um corte devolve uma vida | `tools/build_audio.py` |

O som gerado começa e termina suave, porque um estalo é pior do que nenhum som
para quem se assusta fácil.

Ainda não existem gravações de narração. As quatro instruções da calibração
usam a voz de texto para fala do sistema. Para adicionar gravações, veja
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
- `assets/kenney/` guarda as licenças dos pacotes e os sons de origem da
  interface. A pasta tem um `.gdignore`, então o Godot nunca importa ela.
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
