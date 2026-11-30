[English](Architecture)

Esta página é um passeio rápido. A referência que vale, em inglês, é o
[docs/ARCHITECTURE.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md)
para a estrutura e o
[docs/CONTRACTS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/CONTRACTS.md)
para cada classe, sinal e método público. Leia o CONTRACTS antes de mudar o
código.

## Uma regra: o hardware para no adaptador

Cada geração do Kinect tem o próprio processo de ponte. A ponte usa só o SDK
da sua geração e envia as articulações normalizadas por UDP local. O jogo
nunca usa um Kinect SDK. Tudo acima do adaptador recebe as mesmas onze
articulações e a mesma posição de mão de 0 a 1, com qualquer sensor ou sem
nenhum.

```
bridge process -> input adapter -> UTFKctInputManager -> UTFKctAccessibilityManager
    -> minigame shell (minigames/common/) -> a minigame (minigames/<id>/) -> GameManager
```

As dependências só seguem essas setas. Se o script do jogo menciona o Kinect,
é um bug.

## Camadas

| Camada | Onde | Conhece |
| --- | --- | --- |
| Entrada do dispositivo | `addons/utfpr_kinect/core/adapters/`, `core/models/`, `core/bridge_supervisor.gd` | UDP, JSON, gerações do Kinect, processos de ponte |
| Entrada normalizada | `addons/utfpr_kinect/core/input_manager.gd`, `accessibility_manager.gd`, `gestures/`, `hand_motion_filter.gd` | metros, faixas de 0 a 1, limites dos gestos |
| Jogo | `minigames/common/`, `minigames/<id>/`, `data/minigames.gd` | o fluxo da rodada, alvos, regras, pontos |
| Estado da sessão | `autoload/game_manager.gd`, `scene_manager.gd`, `save_manager.gd` | rodadas jogadas e melhor pontuação de cada minijogo, tela aberta e para onde voltar, ajustes no disco |
| Apresentação | `ui/`, `addons/utfpr_kinect/ui/`, `autoload/audio_manager.gd`, `localization_manager.gd` | aparência, som e textos |

O módulo do Kinect é um repositório separado,
[lucthesloth/utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect). Ele
nunca cita um autoload do jogo nem um caminho `res://` fora do addon. Ele só
chega ao jogo pelos hooks do `UTFKctHost`, pelos próprios sinais e pelas
configurações de projeto `utfpr_kinect/*`. O `tests/test_module_boundary.gd`
falha se essa regra for quebrada.

## Fluxo das cenas

```
main.tscn (ui/boot.gd)
  |-- no saved profile --> calibration.tscn --> hub.tscn
  |-- saved profile ------------------------> hub.tscn

hub.tscn
  a game tile      --> scenes/minigames/<id>.tscn
  Play together    --> lobby.tscn (Start or Back) --> return target
  Settings         --> settings.tscn --> return target

scenes/minigames/<id>.tscn
  Start or Play again --> new round in place
  Play together  --> lobby.tscn (Start or Back) --> return target
  Settings       --> settings.tscn --> return target
  Games          --> hub.tscn
F2 (debug)       --> calibration.tscn --> hub.tscn
```

As telas do módulo nunca trocam de cena. A calibração emite `finished`, a sala
emite `closed`, e o painel de ajustes emite `closed` e `calibration_requested`.
O `SceneManager` e o `ui/settings_host.gd` transformam esses sinais no fluxo
acima. O destino de volta é a tela de jogos ou o último minijogo aberto,
então os Ajustes e a sala levam o jogador de volta para onde ele estava.

O `GameManager` guarda as rodadas jogadas, a última e a melhor pontuação de
cada minijogo, e mostra tudo no painel `F1`. Ele não salva pontuações.

## Os minijogos

Três partes mantêm o conjunto de pé:

- O `data/minigames.gd` é a lista de minijogos. Ele guarda o id, a cena, o
  ícone e a cor de destaque de cada jogo, na ordem da tela de jogos. Um jogo só aparece na tela
  de jogos depois que o arquivo da cena dele existe.
- A `scenes/hub.tscn`, com o `ui/hub.gd`, é a tela de jogos. Ela desenha um
  bloco grande de dwell para cada jogo disponível, depois Jogar juntos e
  Ajustes, e chama `SceneManager.open_minigame(id)`. Com mais de quatro jogos, ela
  usa duas fileiras iguais.
- O `minigames/common/minigame_base.gd` é a base comum. Ele cuida dos painéis
  de título, de pausa e de fim, do canto de pausa, da checagem antes de
  começar, da contagem regressiva, dos cursores dos jogadores e da faixa do
  placar. Um jogo herda dele, preenche ganchos como `_build_game()` e
  `_on_round_process(delta)` e termina a rodada com `_finish_round(score)`. EcoBot
  e Salvar e Descartar não usam essa base. Eles têm telas próprias de início, de
  pausa e de resultado, e se integram pelo `SceneManager` e pelo
  `GameManager.finish_round(score, id)`.

O `minigames/common/stage_viewport.gd` monta a camada 3D de um jogo, e o
`load_model(path)` dele nunca devolve null. Assim o jogo roda mesmo antes de
os modelos serem importados.

| Jogo | Pasta | Script de regras | Suíte |
| --- | --- | --- | --- |
| Energy Slice | `minigames/energy_slice/` | `energy_slice_rules.gd` | `tests/test_energy_slice.gd` |
| Separe o lixo | `minigames/sort_it/` | `sort_it_rules.gd` | `tests/test_sort_it.gd` |
| Cidade Verde | `minigames/plant_city/` | `plant_city_rules.gd` | `tests/test_plant_city.gd` |
| Guarda de Trânsito | `minigames/traffic/` | `traffic_rules.gd` | `tests/test_traffic.gd` |
| EcoBot | `minigames/ecobot/` | `ecobot_catalog.gd`, `ecobot_session.gd` | `tests/test_ecobot.gd` |
| Salvar e Descartar | `minigames/salvar_e_descartar/` | dentro de `salvar_e_descartar.gd` | `tests/test_salvar_e_descartar.gd` |

Todo script de regras não tem cena, então a suíte roda ele direto. O Salvar e
Descartar mantém as regras no script da própria cena.

## Como adicionar um minijogo

1. Acrescente uma entrada com `id`, `scene`, `icon` e `accent` (a cor do
   selo na tela de jogos) ao `ALL` do `data/minigames.gd`. Acrescente `music` se o
   jogo usar a faixa de outro jogo.
2. Crie `scenes/minigames/<id>.tscn` com um `Control` de tela cheia na raiz.
   O script dele herda de `res://minigames/common/minigame_base.gd`.
3. Implemente `_minigame_id()` e `_text_keys()`. As chaves incluem
   `ui.<id>.title`, `ui.<id>.tagline`, `instructions` e `gesture`.
4. Monte a área de jogo em `_build_game()` e rode um quadro de jogo em
   `_on_round_process(delta)`. Nunca sobrescreva `_ready`, `_process` nem
   `_exit_tree`.
5. Coloque os textos em todos os arquivos de `locales/`.
6. Deixe as regras num script sem cena e teste esse script em `tests/`.
7. Faça o jogo funcionar só com dwell, mão levantada ou inclinação do corpo.
   A mão fechada pode ser um atalho quando `supports_hand_states()` devolve
   verdadeiro.

O `docs/ARCHITECTURE.md`, seção "Adding a minigame", e o `docs/CONTRACTS.md`
têm a lista completa de ganchos e as regras, em inglês.

## Por dentro do Energy Slice

Só o `energy_slice.gd` mexe na cena. Ele herda da base comum, como o Separe o lixo,
o Cidade Verde e o Guarda de Trânsito. Os outros scripts em
`minigames/energy_slice/` têm uma tarefa cada. Os de regras e de lançamentos
são só contas, então os testes rodam eles sem cena.

| Script | Tarefa |
| --- | --- |
| `energy_slice.gd` | lançamentos, leitura das mãos, cortes, desenho e painéis |
| `energy_slice_rules.gd` | pontos, vidas e combo |
| `energy_slice_throws.gd` | a física dos lançamentos no Fácil, no Normal e no Difícil, só com contas |
| `energy_slice_visuals.gd` | os objetos 3D dos dois conjuntos de modelos, o contorno brilhante e os materiais dos gráficos extras |
| `energy_slice_fire.gd` | as partículas do fogo do combo e o brilho na borda de baixo. Só existe com Gráficos extras ligado. |
| `hand_trail.gd` | o rastro de uma mão |

O `energy_slice.gd` lê Dificuldade, Estilo dos itens e Gráficos extras do
`SaveManager` e lê de novo a cada `settings_changed`. A Dificuldade vale a
partir da próxima rodada, e o Estilo dos itens a partir do próximo lançamento.
Gráficos extras troca na hora todos os objetos que estão na tela.

## Usando o jogo como modelo

O Energy Slice é a integração de referência do módulo. Um jogo novo
adicionaria estas partes, nesta ordem:

1. `project.godot`: ative o plugin, liste os dois autoloads `UTFKct*` antes
   dos autoloads do jogo e preencha a seção `[utfpr_kinect]`. Este jogo fixa o
   perfil em `user://profile.cfg`, a configuração da ponte em
   `user://bridge.cfg` e o tema da interface em
   `assets/ui/theme/game_theme.tres`.
2. `ui/boot.gd`: instale o painel `F1`, ligue o sinal do `F2` à calibração,
   carregue o perfil salvo e abra a calibração ou a tela de jogos conforme
   `has_saved_profile()`.
3. `autoload/scene_manager.gd`: o `connect_screen()` leva os sinais das telas
   do módulo de volta para o jogo.
4. `autoload/localization_manager.gd` e `autoload/audio_manager.gd`: instalam
   os hooks do `UTFKctHost`, para as telas do módulo usarem os textos, a voz e
   os sons do jogo.
5. `ui/settings_host.gd` e `ui/game_settings_pages.gd`: hospedam o painel de
   ajustes do módulo e acrescentam as opções e páginas do jogo.
6. `minigames/common/minigame_base.gd` e cada minijogo: leem
   `get_pointer_ids()`, `get_hand_cursor()` e `is_hand_tracked()` para cada
   mão, a lista de jogadores para saber quem pode pausar,
   `get_shadow_frame()` para as sombras dos corpos e `supports_hand_states()`
   antes de qualquer atalho de mão fechada. Eles nunca citam um sensor.
7. `tests/test_module_boundary.gd`: mantém o módulo reaproveitável.

O módulo também tem um exemplo menor, `examples/four_corners/`, com uma cena e
nenhum autoload próprio.

## Histórico

O projeto começou como "City Power", uma história de cinco minutos com sete
minijogos sobre energia renovável, e o Energy Slice era um jogo extra. A
história, a cidade e os outros minijogos saíram, e o Energy Slice virou o jogo
inteiro. A entrada, a calibração, os ajustes, os idiomas e o áudio ficaram sem
mudança, porque o código de hardware estava abaixo de uma interface
normalizada. Depois, o código do Kinect foi para o módulo `utfpr_kinect`. O
nome do projeto e a pasta de salvamento continuam "City Power" para os perfis
antigos seguirem funcionando. Mais tarde, a base comum, a lista de minijogos e
a tela de jogos fizeram do jogo um conjunto de novo, e Separe o lixo, Cidade
Verde e Guarda de Trânsito se juntaram ao Energy Slice.
