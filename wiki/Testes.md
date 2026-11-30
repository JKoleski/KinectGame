[English](Testing)

Cada suíte é um script `SceneTree` sem interface que sai com código 0 quando
passa. Nenhum CI roda essas suítes, então rode você mesmo antes de dar push.

## Rode tudo

```bash
GODOT=/caminho/para/godot tests/run_tests.sh
```

```powershell
./tests/run_tests.ps1 -Godot C:\Godot\Godot_v4.7.2-stable_win64_console.exe
```

Aponte `GODOT` ou `-Godot` para o executável de console do Godot 4.7. O
script:

1. importa o projeto uma vez,
2. roda todos os `tests/test_*.gd` e `addons/utfpr_kinect/tests/test_*.gd`,
3. aponta `APPDATA`, e também `XDG_DATA_HOME` no Linux, para uma pasta
   temporária, assim os arquivos de `user://` nunca mexem no seu perfil de
   verdade,
4. apaga essa pasta quando todas as suítes passam, ou guarda a pasta com os
   logs quando alguma falha.

Uma suíte passa quando sai com 0 e não imprime nenhuma linha `SCRIPT ERROR`. O
script sai com 0 quando todas passam, 1 quando alguma falha, e 2 quando não
acha o Godot.

## Rode só algumas suítes

```bash
GODOT=/caminho/para/godot tests/run_tests.sh test_lobby.gd test_shadow_receiver.gd
GODOT=/caminho/para/godot tests/run_tests.sh --keep test_ui.gd
```

```powershell
./tests/run_tests.ps1 -Suite test_lobby.gd, test_shadow_receiver.gd -Keep
```

`--keep` e `-Keep` guardam a pasta temporária e os logs mesmo quando tudo
passa.

Para rodar uma suíte sem o script:

```bash
godot --headless --path . --script tests/test_energy_slice.gd
godot --headless --path . --script res://addons/utfpr_kinect/tests/test_four_corners.gd
```

## As suítes

O jogo tem 17 suítes em `tests/`:

- `test_energy_slice.gd`
- `test_energy_slice_multiplayer.gd`
- `test_sort_it.gd`
- `test_plant_city.gd`
- `test_traffic.gd`
- `test_ecobot.gd`
- `test_salvar_e_descartar.gd`
- `test_hub.gd`
- `test_navigation.gd`
- `test_calibration_flow.gd`
- `test_ui.gd`
- `test_audio.gd`
- `test_localization.gd`
- `test_input.gd`
- `test_lobby.gd`
- `test_shadow_gameplay.gd`
- `test_module_boundary.gd`

O módulo tem mais 12 em `addons/utfpr_kinect/tests/`, que também rodam a partir
deste projeto:

- `test_module_screens.gd`
- `test_hand_motion_filter.gd`
- `test_four_corners.gd`
- `test_bridge_supervisor.gd`
- `test_mouse_control.gd`
- `test_multiplayer.gd`
- `test_multiplayer_receiver.gd`
- `test_shadow_receiver.gd`
- `test_player_cursors.gd`
- `test_hand_states.gd`
- `test_bridge_unpacker.gd`
- `test_input_regressions.gd`

O `test_navigation.gd` leva cada jogo registrado pelo bloco na tela de jogos, pelo
botão Ajustes e de volta, e pelo botão Jogos até a tela de jogos.

Vale conhecer o `test_module_boundary.gd`. Ele falha quando um arquivo do
módulo cita um autoload do jogo ou um caminho fora do addon, e é isso que
mantém o módulo reaproveitável em outros jogos.

## Suítes que o script pula

- `test_bridge_integration.gd` precisa do SimBridge rodando antes.
- `smoke_bridge_supervisor.gd` inicia o próprio SimBridge e só roda no
  Windows. O cabeçalho do arquivo tem a linha de comando.

O repositório do módulo se testa com `addons/utfpr_kinect/tests/run_tests.ps1`,
que roda as mesmas suítes num projeto vazio, sem o jogo.

## Antes de lançar uma versão

Do [ARCHITECTURE.md, seção "Verification"](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md):

- `godot --headless --path . --quit` importa sem erros de script.
- Uma rodada de cada minijogo pode ser jogada do início ao fim só com mouse
  e teclado, e também com os estados da mão desligados.
- O SimBridge controla o jogo com os adaptadores de sensor ativos.
- Todas as suítes acima saem com 0.
