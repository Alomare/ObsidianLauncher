---
title: Hospedar uma guerra
group: Hospedar e compartilhar
summary: O que o PC do anfitrião faz, o que para quando o Obsidian fecha, backups de guerras e onde as guerras ficam guardadas.
---

## O PC do anfitrião {#the-host-pc}

O PC com o pacote do Commander hospeda todas as guerras criadas nele. O servidor da guerra roda dentro do Obsidian ali, responde aos jogos de todos os jogadores da guerra e mantém o relógio da guerra. O anfitrião pode jogar na mesma guerra pelo mesmo PC como qualquer outro jogador.

Toda guerra precisa desse PC ligado e do Obsidian aberto nele. Quando o Obsidian fecha, o servidor da guerra para junto: o relógio da guerra congela, os jogos dos outros jogadores mostram a guerra como offline e a guerra se fecha para a rede. Depois do próximo início, abra **Share** e ligue de novo **LAN** e **Internet**. O código de convite continua o mesmo, então os jogadores não precisam de um novo.

Um anfitrião que fica ligado o dia todo, como um PC de sobra ou um celular com DroidDeck, mantém a guerra ao alcance enquanto o PC de jogo está desligado ([Hospedar num celular](wiki:commander-phone-host)).

## Share {#share}

**Share**, na tela da guerra, abre as opções de compartilhamento daquela guerra: **LAN** para jogadores na mesma rede, **Internet** para jogadores em outros lugares, e o código de convite que a Internet exige. [Compartilhar uma guerra](wiki:commander-sharing) cobre cada um. Uma etiqueta ao lado da temporada mostra quando uma guerra está aberta para a LAN ou para a internet.

Na primeira vez que uma guerra abre para a rede, o Windows pergunta se o servidor da guerra pode passar pelo firewall. Permita em redes privadas, senão os PCs da rede não alcançam a guerra. Quando o Windows lista a rede de casa como pública, mude antes o perfil de rede para privado nas configurações de rede do Windows. O Obsidian nunca cria sozinho regras de firewall no Windows, e **Remover todos os dados do Commander** pode remover a regra de novo.

No Linux, quando o firewalld ou o ufw mantêm as portas fechadas, o Obsidian oferece **Permitir guerras na LAN**: ele abre as portas TCP 17494 a 17499 e a porta UDP 17493 depois que o sistema pede a senha. **Remover todos os dados do Commander** as fecha de novo.

## Backups de guerras {#war-backups}

**Backups**, na fileira abaixo da lista de guerras, guarda uma cópia de cada guerra hospedada neste PC no Gist secreto que a [sincronização](wiki:tab-account#sync) usa na conta do GitHub, então precisa de login no GitHub com acesso a Gists.

- **Fazer backup automaticamente**, ligado por padrão, envia a cada 10 minutos as guerras que mudaram desde o último backup.
- **Fazer Backup Agora** envia na hora.
- **Restaurar** importa um backup como uma guerra nova, neste PC ou em qualquer outro conectado à mesma conta. Os jogadores entram de novo na guerra nova, como depois de uma importação.
- A lixeira remove um backup do Gist.

Um backup guarda a guerra, o feed e o histórico, como **Export War**. O código de convite fica de fora.

## Onde as guerras ficam guardadas {#where-wars-are-kept}

As guerras do anfitrião, com histórico e estatísticas, ficam em `commander/server` na pasta de dados do app: `%LOCALAPPDATA%\ObsidianLauncher\commander\server` no Windows e `~/.local/share/ObsidianLauncher/commander/server` no Linux. **Export War**, na tela da guerra, salva uma guerra num único arquivo.

Uma guerra tem um anfitrião por vez. Dois PCs não podem dividir a hospedagem, e uma guerra importada ou restaurada em outro PC é uma cópia separada, em que os jogadores entram de novo.
