[English](Home)

Energy Slice é um conjunto de seis minijogos para Kinect sobre uma cidade
mais limpa. Você escolhe um na tela de jogos:

- [Corte a energia suja](Como-Jogar#energy-slice), o Energy Slice: passe as
  mãos pelo petróleo, gás e carvão que voam e deixe passar água, vento e sol.
- [Separe o lixo](Separe-o-Lixo): leve o lixo da esteira para a lixeira da cor
  certa.
- [Cidade Verde](Cidade-Verde): distribua árvores e painéis solares por uma
  cidade gerada.
- [Guarda de Trânsito](Guarda-de-Transito): troque os semáforos de um
  cruzamento para levar as pessoas e deixar o ar limpo.
- [EcoBot](Como-Jogar#ecobot): leve itens recicláveis para a lixeira certa em
  três setores da cidade.
- [Salvar e Descartar](Como-Jogar#salvar-e-descartar): leve a energia limpa até a
  estrutura dela e descarte a energia ruim.

Todos os minijogos funcionam com o Kinect v1, o Kinect v2 e o mouse. A mão
fechada, que o Kinect v2 e o mouse conseguem informar, é um atalho e nunca uma
exigência.

O jogo foi feito para pessoas com deficiência intelectual, com amplitude de
movimento reduzida, que jogam sentadas ou que usam um braço só. Uma mão basta,
e a calibração transforma o alcance que você tem na tela inteira. Sem sensor
conectado, o mouse e o teclado fazem tudo.

Esta wiki é o guia de leitura. A referência completa, em inglês, fica na
[pasta docs](https://github.com/lucthesloth/KinectGame/tree/main/docs) do
repositório.

## Para jogar e configurar

- [Primeiros Passos](Primeiros-Passos): clonar com o submódulo, abrir o
  projeto e jogar com Kinect, mouse ou SimBridge.
- [Como Jogar](Como-Jogar): a tela de jogos, os painéis comuns e as regras do
  Energy Slice, do EcoBot e do Salvar e Descartar.
- [Separe o lixo](Separe-o-Lixo), [Cidade Verde](Cidade-Verde) e
  [Guarda de Trânsito](Guarda-de-Transito): as regras e os níveis de
  dificuldade de cada jogo.
- [Acessibilidade e Ajustes](Acessibilidade-e-Ajustes): a calibração e cada
  opção dos Ajustes.
- [Jogar Juntos](Jogar-Juntos): a sala e as rodadas compartilhadas para até
  seis pessoas.

## Para mexer no projeto

- [Arquitetura](Arquitetura): camadas, fluxo das cenas, como adicionar um
  minijogo e como usar o jogo de modelo.
- [Idiomas](Idiomas): de onde vêm os textos e como adicionar um idioma.
- [Testes](Testes): as suítes sem interface e os scripts que rodam elas.
- [Exportar o Jogo](Exportar-o-Jogo): gerar o executável para Windows e
  distribuir as pontes.
- [Arte e Som](Arte-e-Som): de onde veio cada modelo, ícone e som.
- [Problemas Comuns](Problemas-Comuns): problemas que a documentação já
  conhece.

## Links

- Repositório: [lucthesloth/KinectGame](https://github.com/lucthesloth/KinectGame)
- Módulo do Kinect: [lucthesloth/utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect)
  e a [wiki dele](https://github.com/lucthesloth/utfpr_kinect/wiki), que cobre
  a API de entrada, as pontes, o protocolo e o multijogador.

O projeto Godot e o executável exportado ainda se chamam "City Power". A pasta
de salvamento em `user://` segue esse nome, então renomear o projeto apagaria
os ajustes salvos.
