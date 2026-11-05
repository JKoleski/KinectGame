[English](Localization)

O Energy Slice vem em inglês, alemão e português do Brasil. Sem nada salvo, o
jogo começa em português do Brasil.

## Onde ficam os textos

Toda palavra na tela e toda fala vêm de um arquivo JSON:

| Pasta | Guarda |
| --- | --- |
| `locales/` | os textos do jogo: `en.json`, `de.json`, `pt-br.json` |
| `addons/utfpr_kinect/locales/` | os textos do módulo para calibração, ajustes e a sala do Jogar juntos |

O `locales/en.json` define o conjunto oficial de chaves. Os arquivos são
aninhados por domínio e viram chaves com ponto no carregamento, então
`{"ui": {"energy_slice": {"start": ...}}}` vira `ui.energy_slice.start`.
Existem dois domínios:

- `ui.*` para rótulos, dicas e ajustes, como `ui.energy_slice.*` e
  `ui.accessibility.tiles.<tile_id>`.
- `calibration.*` para as instruções e rótulos da calibração.

O `LocalizationManager` junta as tabelas do módulo por baixo das do jogo, então
uma chave do jogo com o mesmo nome ganha. É assim que o jogo troca o nome da
opção "Mais ajustes" do módulo por "Dificuldade, som e idioma". O código do jogo pede
uma chave e nunca guarda uma frase.

## Ordem de busca

Cada chave é resolvida nesta ordem:

1. o idioma ativo
2. o inglês
3. a própria chave, registrada uma vez no log

Uma tradução pela metade ainda mostra palavras de verdade.

## Adicione um idioma

1. Copie `locales/en.json` e salve como `locales/<código>.json`, por exemplo
   `locales/es.json`.
2. Traduza os valores. Mantenha todas as chaves.
3. Coloque em `ui.accessibility.tiles.acc_lang` o nome do idioma escrito nele
   mesmo, como "Español". A lista mostra cada idioma assim, para a pessoa
   achar o dela qualquer que seja o idioma ativo.
4. Rode a suíte de idiomas:

   ```bash
   godot --headless --path . --script tests/test_localization.gd
   ```

   Ela falha se os conjuntos de chaves forem diferentes.

O jogo reconhece o arquivo pelo nome. Não precisa mudar código.

O módulo só junta os textos dele para os códigos que o jogo tem, e a pasta
`locales/` do módulo tem `en`, `de` e `pt-br`. Para um código novo, os textos
da calibração e dos ajustes caem para o inglês até o repositório do módulo
ganhar um arquivo para esse código, ou até você colocar essas chaves no
arquivo do jogo.

Idiomas que precisam de escrita CJK ou da direita para a esquerda precisam
antes de uma fonte, e essa fonte precisa de uma entrada no
[docs/ASSETS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ASSETS.md).
A fonte padrão do Godot cobre os alfabetos latino, cirílico e grego.

## Troque o idioma no jogo

Abra Ajustes, vá até Dificuldade, som e idioma, segure a mão na opção de idioma e
depois no seu idioma. O jogo salva a escolha em `user://settings.cfg`, seção
`game`, chave `locale`.

A narração usa as mesmas tabelas. A voz de texto para fala é escolhida a cada
fala, de acordo com o idioma que forneceu as palavras.

O painel de depuração `F1` e o aviso de "scene missing" para desenvolvedores
ficam em inglês de propósito.

Detalhes completos, em inglês: a seção "Localization" do
[ARCHITECTURE.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md)
e o `LocalizationManager` no
[CONTRACTS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/CONTRACTS.md).
