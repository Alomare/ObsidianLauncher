---
title: Hospedar num celular
group: Hospedar e compartilhar
summary: Um servidor de guerra que fica ligado, num celular Android com DroidDeck, alcançado pelo Wi-Fi ou pelo Tailscale.
---

Uma guerra só anda enquanto o anfitrião roda o Obsidian, então uma guerra hospedada num PC de jogo para sempre que esse PC desliga. Um celular Android com DroidDeck pode ser o anfitrião: ele roda a versão para Linux do Obsidian e o pacote do Commander, gasta pouca energia no carregador e mantém a guerra aberta enquanto todos os PCs dos jogadores estão desligados. Os jogadores entram pelo Obsidian como em qualquer outro anfitrião.

> [!NOTE]
> O DroidDeck roda apps Linux x86 no Android por tradução. O Obsidian e o servidor da guerra rodam ali, mais devagar que num PC, então as telas da guerra respondem devagar. O próprio servidor da guerra faz pouco trabalho entre as missões.

## Preparar o celular {#setting-up-the-phone}

1. Instale o DroidDeck e, nele, a Steam e o HELLDIVERS. O servidor da guerra lê os nomes das regiões do jogo, e o celular também pode jogar a guerra.
2. Abra o AppImage do Obsidian no DroidDeck ([Linux e portáteis](wiki:linux-and-handhelds)). **Adicionar à Steam**, na aba Sistema das Configurações, o coloca na biblioteca da Steam do DroidDeck para as próximas vezes.
3. Na aba [Guerras](app:commander), **Instalar pacote**. O Obsidian baixa o pacote assinado do Commander para Linux, como num PC.
4. Crie uma guerra com **Nova guerra**, ou traga uma: **Restaurar** um [backup de guerra](wiki:commander-hosting#war-backups) feito em outro PC, ou **Importar** um arquivo de guerra exportado.
5. Abra a guerra, depois **Share** e **LAN**.

Deixe o Obsidian aberto com o servidor da guerra rodando. Mantenha o celular no carregador e deixe o DroidDeck rodar em segundo plano nas configurações de bateria do Android, para o sistema não pausá-lo com a tela desligada.

## Alcançar o celular {#reaching-the-phone}

| Onde estão os jogadores | O que funciona |
|---|---|
| No mesmo Wi-Fi do celular | **LAN** em Share. Quando a guerra não aparece em **Entrar em guerra**, digite o endereço local do celular e a porta em **Em outra rede**, como `192.168.1.30:17494`. O endereço está nos detalhes do Wi-Fi do Android |
| Em qualquer lugar | [Tailscale](wiki:commander-sharing#vpn) no celular e em cada PC de jogador, com **LAN** em Share. Os jogadores digitam o endereço Tailscale do celular e a porta. Sem código de convite e sem configurar o roteador |

Os dados móveis quase sempre põem o celular atrás de um endereço dividido com outros clientes (CGNAT), onde nenhum redirecionamento de porta chega. O Tailscale funciona nos dados móveis e no Wi-Fi, e acompanha o celular entre redes, então o endereço que os jogadores digitaram continua valendo.

Quando o celular está no Wi-Fi de casa, **Internet** com redirecionamento de porta ou túnel também funciona, do mesmo jeito que num PC ([Compartilhar uma guerra](wiki:commander-sharing)).

## Jogar no celular {#playing-on-the-phone}

O celular também pode jogar a guerra, como qualquer anfitrião. Escolha a guerra no menu ao lado de **Jogar** e abra o jogo pelo Obsidian. Contas Steam rodam o jogo num aparelho por vez. Então, quando o celular está conectado à mesma conta de um PC, ele joga no modo offline da Steam, ou não joga enquanto esse PC joga.

## Levar a guerra de volta {#moving-the-war-back}

Faça backup da guerra no celular e use **Restaurar** num PC, ou **Export War** e **Importar**. Nos dois casos o PC recebe uma cópia separada, e os jogadores entram nessa cópia de novo.
