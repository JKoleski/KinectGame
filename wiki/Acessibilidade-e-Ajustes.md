[English](Accessibility-and-Settings)

## Para quem é o jogo

Todos os minijogos foram pensados primeiro para pessoas com deficiência intelectual,
com amplitude de movimento reduzida, que jogam sentadas ou com um braço só.
Estas regras valem no jogo inteiro:

- Uma mão basta. As duas funcionam ao mesmo tempo. Nada exige as duas mãos, a
  mão fechada ou o braço levantado. A única exceção é entrar no
  [Jogar Juntos](Jogar-Juntos), que por padrão pede a mão levantada.
- Nenhum menu, ajuste ou etapa da calibração tem prazo. Só o aparecimento dos
  alvos durante a rodada segue um ritmo de tempo.
- Todo ícone vem com texto. Um ícone nunca carrega sentido sozinho.
- As opções dos Ajustes têm pelo menos 280 px de lado, e cada uma continua
  selecionada até 24 px além da borda. Assim, um tremor não interrompe a
  seleção.
- Perder o rastreamento congela o jogo em vez de tirar uma vida.

## Calibração

A calibração mede até onde você alcança para a esquerda, para a direita, para
cima e para baixo, e esse alcance vira a área de jogo inteira. Quem move dez
centímetros alcança no jogo o mesmo que quem move oitenta. A medida é relativa
aos seus ombros, então não importa onde você senta, a sua altura ou qual
geração do Kinect está olhando.

A página [Primeiros Passos](Primeiros-Passos) mostra as quatro etapas. Para
calibrar de novo, aperte `F2` ou use a opção Calibrar movimentos.

## Duas mãos, dois cursores

Cada mão tem o próprio cursor, a própria suavização e a própria contagem de
seleção. O cursor só se move com amostras que o sensor marca como rastreadas,
então um quadro duvidoso congela só aquela mão e nunca troca os cursores. Uma
mão abaixo de 10 por cento da sua altura calibrada conta como em repouso e é
ignorada até subir além de 16 por cento. Não existe ajuste para escolher a mão
que joga.

## Como escolher uma opção

Leve a mão até uma opção e segure parada. Um anel vai se enchendo enquanto
você segura, e um marcador na ponta do anel mostra o progresso sem depender de
cor. Um ajuste com mais de dois valores abre uma lista com todas as opções na
tela. Um ajuste de dois valores troca com uma única segurada.

Abra os ajustes pelo bloco Ajustes na tela de jogos, ou pelo botão Ajustes
nos painéis de início ou de pausa de qualquer minijogo. Energy Slice, Separe o
lixo, Cidade Verde e Guarda de Trânsito também têm esse botão no painel de fim. A
Dificuldade vale para todos os minijogos, menos EcoBot e Salvar e Descartar.

## Movimento e seleção

| Opção | Valores | O que muda |
| --- | --- | --- |
| Tempo para selecionar | Rápido, Padrão, Devagar, Mais devagar | Quanto tempo a mão fica parada numa opção até ela ser escolhida |
| Distância do movimento | Movimento pequeno, Padrão, Movimento grande | Quanto a mão precisa andar para contar como um gesto rápido |
| Posição | Sentado, Em pé | Se você joga sentado ou em pé |
| Estabilizar a mão | Desligado, Leve, Médio, Forte | Deixa o cursor mais firme se a mão treme. Mais forte fica mais lento. |
| Calibrar movimentos | | Refaz a calibração |
| Ponteiros em grupo | Um por jogador, Duas mãos | Com quantas mãos cada um aponta. Só aparece com o multijogador ativo. |

## Dificuldade, som e idioma

| Opção | O que muda |
| --- | --- |
| Idioma | O idioma dos textos e das instruções por voz. A lista mostra cada idioma escrito nele mesmo. |
| Dificuldade | Fácil, Normal ou Difícil. Não muda EcoBot nem Salvar e Descartar. Os detalhes do Energy Slice estão em [Como Jogar](Como-Jogar), e a página de cada jogo traz os dele. |
| Som | Volume e música de 0 a 100%, cada um com um controle deslizante e botões de -10% e +10%. A música começa em 40%. As instruções por voz leem em voz alta os passos da calibração |
| Fonte para dislexia | Desligado ou Ligado. Os detalhes estão em [Opções por jogo](#opções-por-jogo). |
| Tela mais calma | Sem rastros nem faíscas. O rotor da turbina gira mais devagar e o fogo do combo vira um brilho parado. |
| Restaurar padrões | Volta os ajustes para o padrão, inclusive Dificuldade, Estilo dos itens e Gráficos extras. Idioma, Fonte para dislexia e Ponteiros em grupo mantêm o valor. |
| Opções por jogo | Abre a página abaixo |

## Opções por jogo

| Opção | Valores | Jogos |
| --- | --- | --- |
| Rastro da mão | Azul, Laranja, Verde, Roxo | Energy Slice |
| Estilo dos itens | Clássico (A), Estilizado (B) | Energy Slice |
| Gráficos extras | Desligado, Ligado | Energy Slice |
| Tamanho da mão | -20, -5, +5, +20 | Energy Slice |
| Fundo | Verde-escuro, Verde, Verde-claro | Energy Slice, Separe o lixo, a tela de início do Salvar e Descartar |
| Remover itens difíceis | Desligado, Ligado | Separe o lixo |
| Um semáforo grande | Desligado, Ligado | Guarda de Trânsito |

Fonte para dislexia troca todas as fontes do jogo, nos menus e nos minijogos,
pela OpenDyslexic Bold, com o texto um pouco menor para caber no bloco. O
título do próprio bloco aparece sempre em OpenDyslexic, para você achá-lo antes
de ligar. Vale na hora e fica salvo.

O Clássico (A) é o conjunto de modelos da Kenney. O Estilizado (B) é um
conjunto feito para este jogo, e a turbina eólica dele tem um rotor que gira.
A lista mostra petróleo, vento e sol de cada conjunto numa amostra 3D
iluminada. Nos dois conjuntos, todo alvo tem um contorno brilhante, laranja
para fóssil e azul para renovável.

Gráficos extras vem desligado. Quando você liga, todo alvo ganha um brilho
nas bordas na cor da categoria e um contorno mais forte, e o combo põe fogo na
tela:

- O calor começa no combo 2 e chega ao máximo no combo 8. Ele se apaga quando
  passa 1,4 segundo sem nenhum corte.
- Saem chamas da ponta de cada rastro da mão.
- Os pedaços de uma fonte fóssil cortada pegam fogo e soltam brasas.
- Um brilho de chamas sobe pelos 34 por cento de baixo da tela. Ele fica atrás
  dos alvos, então nunca esconde nenhum.
- Com 65 por cento de calor ou mais, cada corte fóssil solta uma explosão de
  12 brasas.

Com a Tela mais calma ligada, o fogo vira um brilho parado, sem chamas nem
brasas, e os pedaços queimando brilham sem tremular. Sem ela, o fogo de um
pedaço queimando oscila no máximo cerca de 1,3 vez por segundo, então nada
pisca rápido.

Sair dos ajustes leva de volta à tela de jogos ou ao minijogo de onde você
abriu os ajustes.

## Voz

A calibração fala as instruções. Quando não existe gravação para uma fala, a
voz de texto para fala do sistema operacional lê o texto, escolhida de acordo
com o idioma da fala quando o sistema tem essa voz. Numa máquina sem voz, o
jogo considera a fala como dita e segue em frente.

Para usar uma gravação de voz humana, coloque em `assets/audio/narration/` um
arquivo com o id da fala, por exemplo `calibrate_left.ogg`. Arquivos `.wav` e
`.mp3` também funcionam. A gravação sempre tem prioridade sobre o texto para
fala, sem mudar nenhum código.

## Onde os ajustes ficam salvos

| Arquivo | Dono | Guarda |
| --- | --- | --- |
| `user://profile.cfg` | o módulo do Kinect | a sua calibração e o perfil de acessibilidade |
| `user://settings.cfg` | o jogo | idioma, instruções por voz, rastro da mão, fundo, dificuldade, estilo dos itens e gráficos extras |
| `user://bridge.cfg` | o módulo do Kinect | as escolhas de ponte feitas no painel de depuração |

`user://` é a pasta "City Power" que o Godot cria para o projeto. No
`settings.cfg`, a seção `[game]` guarda Dificuldade, Estilo dos itens,
Gráficos extras e Fonte para dislexia nas chaves `difficulty`, `model_style`,
`extra_graphics` e `dyslexic_font`.

Detalhes completos, em inglês: [ARCHITECTURE.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md)
e a seção "Hard rules" do
[CONTRACTS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/CONTRACTS.md).
