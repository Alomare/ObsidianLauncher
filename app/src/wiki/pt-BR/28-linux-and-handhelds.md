---
title: Linux e portáteis
group: Conheça as abas
summary: O Obsidian no Linux, no Modo Jogo do Steam Deck e no DroidDeck, e o que muda numa tela de toque pequena.
---

O Obsidian roda no Linux em beta, com todos os recursos da versão para Windows: aplicações, saves, atualizações por dentro do app e o Commander. O HELLDIVERS roda pelo Proton, e o Obsidian acha o jogo e o prefixo Proton na biblioteca da Steam, com a Steam instalada como pacote do sistema, Flatpak ou Snap.

## Instalar {#installing}

| Download | Para |
|---|---|
| `Obsidian.Launcher_<version>_amd64.AppImage` | Qualquer distribuição, SteamOS e DroidDeck. Permita que ele rode como programa (`chmod +x`, ou a aba Permissões das propriedades do arquivo) e abra. No Ubuntu 24.04 e posteriores, instale o FUSE 2 antes: `sudo apt install libfuse2t64` |
| `Obsidian.Launcher_<version>_amd64.deb` | Ubuntu, Linux Mint, Pop!_OS e Debian: `sudo apt install ./Obsidian.Launcher_<version>_amd64.deb`. Uma atualização pode pedir a senha do sistema |
| `Obsidian.Launcher_<version>_aarch64.AppImage` | Dispositivos ARM64: portáteis e celulares com DroidDeck, Asahi Linux, notebooks ARM. No DroidDeck, adicione-o em **Desktop** > **Add app** |
| `Obsidian.Launcher_<version>_arm64.deb` | Dispositivos ARM64 com Ubuntu ou Debian |

Todos se atualizam por dentro do app, como no Windows, exceto os apps adicionados no DroidDeck: o DroidDeck instala as novas versões deles. Os arquivos que o Obsidian guarda no Linux estão em [Onde ficam os arquivos](wiki:how-obsidian-works#where-your-files-are).

## Steam Deck e outras sessões gamescope {#steam-deck-and-other-gamescope-sessions}

O Modo Jogo do Steam Deck e o DroidDeck rodam apps no gamescope, uma sessão sem área de trabalho e sem bordas de janela. Para usar o Obsidian ali:

1. Abra o AppImage uma vez: pelo Modo Desktop num Steam Deck, ou abrindo-o no DroidDeck.
2. Em **Configurações** > **Sistema** > **Steam**, clique em **Adicionar à Steam**. No Modo Desktop, o Obsidian reinicia a Steam depois de perguntar. No gamescope, fechar a Steam encerraria a sessão, então feche a Steam antes e abra o Obsidian fora dela.
3. O Obsidian fica então na biblioteca da Steam, com arte, e abre pelo Modo Jogo como um jogo.

No gamescope o Obsidian abre em tela cheia. Como não há borda de janela, o botão **Sair** na barra de status o fecha, e o HELLDIVERS continua aberto. Se nenhuma escala da interface estiver definida na aba Tema das [Configurações](app:settings), o Obsidian escolhe a escala pela altura da tela, para o texto ficar legível em telas pequenas.

## Telas de toque e portáteis {#touch-screens-and-handhelds}

Num portátil ou numa tela de toque, os botões da barra de status e os botões de fechar ficam maiores, e os controles deslizantes pulam para o ponto tocado. Deslizar o dedo rola listas e páginas. Para mover mods na lista **Mods**, pressione e segure um mod e então arraste-o. As **Animações** começam desligadas ali; ligue-as na aba Tema para mudar isso.

Um controle funciona em todo o app ([Controle](wiki:tab-settings#controller)). Em aparelhos onde a janela não vê o controle, como no DroidDeck, o Obsidian o lê do sistema, sem configuração.

## Commander no Linux {#commander-on-linux}

Hospedar e entrar em guerras funciona no Linux. Quando o firewalld ou o ufw mantêm as portas fechadas, o Obsidian oferece **Permitir guerras na LAN**, que as abre depois da senha do sistema ([Hospedar uma guerra](wiki:commander-hosting#share)). Um celular com DroidDeck pode hospedar uma guerra em que os amigos entram pelos PCs ([Hospedar num celular](wiki:commander-phone-host)).
