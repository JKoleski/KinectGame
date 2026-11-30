[English](Play-Together)

O Jogar juntos deixa várias pessoas dividirem uma rodada: uma tela, uma
pontuação e um conjunto de vidas. Esta página fala do que os jogadores veem.
A lista de jogadores, as pontes e a API de multijogador estão na
[wiki do utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect/wiki).

## Quantos jogadores

| Entrada | Vagas |
| --- | --- |
| Kinect v2 | 6 |
| Kinect v1 | 2 |
| Mouse | 1 |

## Entrando na sala

1. Na tela de jogos ou no painel de início de um minijogo, segure a mão em
   Jogar juntos. O EcoBot e o Salvar e Descartar não têm esse botão.
2. A sala chama uma vaga por vez, sempre a menor que estiver livre:
   "Jogador 1, levante a mão!", depois o Jogador 2, e assim por diante.
3. Segure a mão levantada por 600 ms para ocupar a vaga. O jogo diz "Oi,
   Jogador 1!" e chama o próximo.
4. Quando todo mundo tiver entrado, qualquer jogador da sala segura Começar.

Cada vaga tem um cartão com a cor da vaga, uma etiqueta como "P1", o nome do
jogador e um estado: Livre, Entrou ou Volte aqui. O texto da etiqueta
identifica o jogador, então ninguém precisa distinguir cores. A vaga que está
sendo chamada tem borda amarela. Todo aviso aparece na tela e também é falado.

Se duas pessoas levantam a mão ao mesmo tempo, as duas entram. Se um jogador
se afasta, a vaga fica reservada por 1,5 segundo e mostra "Volte aqui". Depois
disso a vaga fica livre de novo e a sala volta a chamar por ela.

Com o mouse, segure o botão esquerdo para levantar a mão do jogador simulado.

## Começar e Voltar

- Começar mantém as vagas e volta para a tela de jogos ou para o minijogo de
  onde você veio.
- Voltar libera todas as vagas e volta para o mesmo lugar.
- As vagas não sobrevivem quando o jogo é fechado e aberto de novo.

Abrir a sala liga o multijogador só para aquela sessão. Jogadores novos só
entram enquanto a sala está aberta.

## Durante a rodada

- Cada jogador da sala tem um cursor colorido com etiqueta e joga com ele.
- Energy Slice: todos cortam na mesma tela e dividem os pontos e as vidas.
- Separe o lixo: cada jogador a mais traz mais itens, mais espaço na esteira
  e mais 15 segundos, até o limite de três minutos.
- Cidade Verde: todos plantam na mesma cidade.
- Guarda de Trânsito: o mapa começa com um cruzamento por jogador, e qualquer um pode trocar qualquer semáforo.
- As sombras dos corpos no Kinect mostram quem está jogando.
- A rodada continua se um jogador sair do rastreamento enquanto outro ainda
  está sendo visto. Quem saiu só volta a jogar quando reaparecer.
- Quem controla a pausa é o líder: o jogador com o menor número, até alguém tocar
  a cabeça com a mão direita entre as rodadas. Quem tem lugar e faz isso vira o
  líder, e quem não tem assume o lugar do líder.

## Ponteiros em grupo

Com o multijogador ativo, a página Movimento e seleção dos Ajustes mostra a
opção Ponteiros em grupo, com dois valores:

- Um por jogador: cada jogador aponta com uma mão.
- Duas mãos: cada jogador ganha um cursor para cada mão.

## Limitações conhecidas

- A sala sempre diz "levante a mão". O modo de entrada `stand_still` aceita um
  jogador que estica a mão para a frente, mas o aviso ainda não diz isso.
- O rastreamento de várias pessoas só foi testado com o SimBridge. O código de
  multijogador do v1 e do v2 ainda não rodou com um sensor de verdade.

## Para desenvolvedores

Com o painel `F1` aberto, `F11` liga e desliga o multijogador, e `Shift+F11`
alterna o modo de entrada: `raise_hand`, `stand_still`, `either`. Para o
SimBridge simular vários corpos, passe `--bridge-players=<1..6>` para o jogo
depois de `--`.

A sala e a rodada compartilhada são testadas por `tests/test_lobby.gd` e
`tests/test_energy_slice_multiplayer.gd`.
