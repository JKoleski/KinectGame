[English](How-to-Play)

## A tela de jogos

A tela "Escolha um jogo" é a primeira depois da calibração. Ela tem um bloco
grande para cada minijogo, com o nome e uma frase curta, e depois Jogar juntos
e Ajustes. Segure a mão parada sobre um bloco pelo seu tempo para selecionar,
ou clique nele, para abrir. Com mais de quatro minijogos, a tela os organiza em
duas fileiras iguais. São seis minijogos:

| Minijogo | Página |
| --- | --- |
| Corte a energia suja, o Energy Slice | [abaixo](#energy-slice) |
| Separe o lixo | [Separe o lixo](Separe-o-Lixo) |
| Cidade Verde | [Cidade Verde](Cidade-Verde) |
| Guarda de Trânsito | [Guarda de Trânsito](Guarda-de-Transito) |
| EcoBot | [abaixo](#ecobot) |
| Salvar e Descartar | [abaixo](#salvar-e-descartar) |

Energy Slice, Separe o lixo, Cidade Verde e Guarda de Trânsito abrem num painel
com as instruções e os botões Começar, Jogar juntos, Ajustes e Jogos. Jogos volta
para a tela de jogos. Os painéis de pausa e de fim deles têm os mesmos botões
Ajustes e Jogos, e o de fim tem Jogar de novo. EcoBot e Salvar e Descartar têm
telas próprias de início, de pausa e de resultado, e nenhum dos dois tem Jogar
juntos.

O ajuste Dificuldade tem Fácil, Normal e Difícil e vale a partir da próxima
rodada para todos os minijogos, menos EcoBot e Salvar e Descartar. A página de
cada jogo diz o que muda.

## Começar, pausar e perder o rastreamento

A checagem e o congelamento abaixo valem para Energy Slice, Separe o lixo, Cidade
Verde e Guarda de Trânsito. EcoBot e Salvar e Descartar não têm checagem, contagem
regressiva, relógio nem vidas.

- Cada rodada, e cada volta da pausa, começa com uma checagem. O jogo espera
  ver pelo menos uma mão, ou o mouse, por um segundo e depois faz uma contagem
  regressiva a partir de 3.
- `Esc` pausa. Segurar a mão parada no botão Pausar, no canto superior
  direito, também pausa. Uma mão passando por ali a mais de 420 px/s não conta,
  então um corte que atravessa o canto nunca pausa o jogo.
- Se o sensor perder você, a rodada congela até ele te encontrar de novo.
  Perder o rastreamento nunca custa uma vida nem tempo no relógio.

## Botões

Os botões dos painéis de início, de pausa e de fim aceitam um clique
ou a mão parada pelo seu tempo para selecionar. Uma mão segura um botão por
vez. Se ela sair, a outra mão pode começar a própria contagem. Um botão que já
está embaixo da sua mão quando o painel abre espera a mão sair primeiro, então
nada dispara sem querer.

## Energy Slice

### O objetivo

Na tela, em português, o jogo se chama "Corte a energia suja". O objetivo
está no nome: corte a energia suja e poupe a energia limpa.

| Corte estes | Poupe estes |
| --- | --- |
| PETRÓLEO, um tanque grande | ÁGUA, uma caixa-d'água |
| GÁS, um tanque pequeno | VENTO, um moinho de vento |
| CARVÃO, uma rocha | SOL, um painel solar |

Cada alvo é um modelo 3D dentro de uma esfera brilhante, laranja para fóssil e
azul para renovável, e cada um tem o nome escrito. O formato do modelo e o
nome já bastam, então o jogo nunca depende de cor.

### Pontuação

- Cada corte fóssil vale 10 pontos vezes o seu combo, até 50.
- Cortes com menos de 1,4 segundo de intervalo mantêm o combo.
- Vidas e pontos aparecem sempre como números. As estrelas no topo da tela
  também mostram as vidas: cheias para cada vida que sobra, vazadas para cada
  uma perdida.

### Vidas

- Você começa com três.
- Cortar uma renovável tira uma vida e zera o combo e a contagem para
  recuperar vida.
- Deixar uma fonte fóssil cair por baixo da tela, ou sair por uma lateral,
  tira uma vida e zera só o combo. Uma renovável que sai não custa nada.
- Com menos de três vidas, doze cortes fósseis sem cortar nenhuma renovável
  devolvem uma vida.
- Quando as vidas acabam, a rodada termina. O painel mostra "Fim da rodada", a
  sua pontuação e o botão Jogar de novo, que começa uma rodada nova na mesma
  cena.

### Ritmo

- O intervalo entre alvos cai de 1,55 segundo para 0,57 segundo nos primeiros
  95 segundos.
- Depois de 11 segundos, as fontes fósseis podem vir em dupla. Depois de 38
  segundos, às vezes vêm em trio, e um movimento longo corta várias.
- Cerca de 72 por cento dos alvos são fósseis.
- Um arco na parte de baixo da tela mostra de onde vem o próximo alvo: âmbar
  para fóssil, verde-azulado para renovável.

### Dificuldade

No Energy Slice, a Dificuldade muda só o jeito como os alvos voam. Pontos,
vidas e ritmo continuam iguais. Uma escolha nova vale a partir da próxima
rodada.

| Dificuldade | Como os alvos voam |
| --- | --- |
| Fácil | Cada alvo tem o seu próprio lançamento, então os alvos sobem a alturas diferentes. Perto do topo, o tempo fica mais lento para aquele alvo até ele quase parar, mas ele continua caindo. Depois de uns 2 segundos, ele volta a acelerar. |
| Normal | Cada alvo sobe a partir de baixo e depois cai. |
| Difícil | 45 por cento dos lançamentos voam como no Normal, 30 por cento vêm em diagonal e 25 por cento são altos. |

No Fácil, cada alvo fica com a sua faixa até sair, e o jogo escolhe uma altura livre
dos outros, então dois alvos nunca se sobrepõem enquanto flutuam.

No Difícil:

- Um lançamento em diagonal começa perto da borda esquerda ou da direita,
  entre 3 e 8 por cento da largura da tela para dentro. Ele atravessa em
  direção ao outro lado e percorre entre metade e a largura inteira da tela
  durante o voo.
- Um lançamento alto sobe até um ponto entre 10 e 40 por cento da altura da
  tela acima do topo e depois volta a cair na tela.
- Uma fonte fóssil que sai por uma lateral tira uma vida, igual a uma que cai
  por baixo da tela.

### Como o corte funciona

A cada quadro, o jogo pega a posição na tela de cada mão rastreada e testa a
linha entre as duas últimas posições contra o círculo de cada alvo. Um
movimento menor que cerca de 1,2 por cento da largura da tela não conta, então
uma mão parada sobre um alvo nunca corta. O tamanho do acerto depende de
quanto o alvo aparece grande na tela, não da profundidade dele na cena 3D.

As duas mãos cortam ao mesmo tempo quando as duas estão rastreadas. Com o
mouse, só corta quem arrasta com o botão esquerdo apertado.

Detalhes completos, em inglês: [ARCHITECTURE.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md), seções "Minigames", "Energy Slice interaction" e "Energy Slice rules".

## EcoBot

### O objetivo

Leve cada item reciclável para a lixeira certa, um item por vez, em três setores
da cidade. Segure a mão um instante sobre o scanner para pegar o item, leve até
uma lixeira e segure ali para soltar. Com o mouse, clique no scanner e depois na
lixeira. A lixeira não faz nada com a mão vazia. Se o sensor perder a mão que
carrega o item por meio segundo, o item volta para o scanner.

| Fase | Lixeiras | Itens para separar |
| --- | --- | --- |
| 1, Vila Residencial | Plástico, Papel | 5 |
| 2, Distrito Comercial | Plástico, Papel, Metal | 8 |
| 3, Central da Cidade Inteligente | Plástico, Papel, Metal, Vidro | 12 |

O plástico é vermelho, o papel é azul, o metal é amarelo e o vidro é verde. Toda
lixeira e todo item também têm o nome escrito. São 12 itens diferentes, três por
lixeira, e o jogo fala em voz alta o nome de cada item.

### Erros e ajuda

Não há cronômetro nem vidas, então você pode tentar quantas vezes precisar.

- No primeiro erro em um item, o EcoBot dá um aviso curto.
- A partir do segundo erro, o EcoBot diz qual é a lixeira certa, por escrito e
  por voz, e a lixeira acende.

### Fim de cada fase

Próxima Fase abre o setor seguinte. Depois do terceiro setor, a tela tem Jogar
Novamente e Jogos. `Esc` ou o botão Pausar pausa, e a tela de pausa tem Ajustes e
Jogos. A Dificuldade não muda o EcoBot.

Regras no código: `minigames/ecobot/ecobot_catalog.gd` e
`minigames/ecobot/ecobot_session.gd`, testados por `tests/test_ecobot.gd`.

## Salvar e Descartar

### O objetivo

Leve a energia limpa até a estrutura dela e descarte a energia ruim, em três
fases.

| Fase | Leve para a zona Energia boa | Estrutura | Leve para a zona Energia ruim |
| --- | --- | --- | --- |
| 1 | Vento | Estruturas eólicas | Carvão |
| 2 | Sol | Painéis solares | Petróleo |
| 3 | Água | Usinas hidrelétricas | Lixo nuclear |

### Como jogar uma fase

Cada fase tem seis esferas de energia, três limpas e três ruins.

1. Segure a mão parada sobre uma esfera por 1,25 segundo. A esfera segue a sua
   mão.
2. Leve a esfera até a zona Energia boa, à direita, ou a zona Energia ruim, à
   esquerda. Ela fica ali assim que a sua mão entra na zona.

Um sinal de certo ou um X mostra se você acertou. Colocar no lugar errado conta
como erro e não interrompe a fase. Não há cronômetro nem vidas.

### Resultado

Depois de cada fase, um painel mostra os acertos e os erros. Depois da terceira
fase, ele também mostra os totais, e a tela de jogos guarda os acertos como a sua
pontuação, no máximo 18. `Esc` ou o botão Pausar pausa. A Dificuldade não muda o
Salvar e Descartar, e o ajuste Fundo só muda a tela de início dele, porque cada
fase tem o próprio fundo.

Regras no código: `minigames/salvar_e_descartar/salvar_e_descartar.gd`, testado
por `tests/test_salvar_e_descartar.gd`.
