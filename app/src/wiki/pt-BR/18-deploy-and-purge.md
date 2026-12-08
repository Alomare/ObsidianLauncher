---
title: Aplicar e limpar
group: Primeiros passos
summary: O que uma aplicação faz, o que Limpar remove e por que o Obsidian às vezes recusa.
---

## Aplicar {#deploy}

**Aplicar** e **Limpar** são os dois ícones na ponta direita da fileira de cima da aba [Mods](app:mods). Os dois exigem o jogo fechado.

Aplicar coloca no jogo os mods ligados do perfil ativo. O ícone **Aplicar** fica verde enquanto há mudanças que só uma aplicação põe no jogo: mods ligados ou desligados, a ordem de carregamento, uma atualização e as opções cuja dica diz **Vale depois de Aplicar**. Os outros valores de opção e as teclas chegam ao jogo no próximo início do jogo, sem aplicar ([Opções e teclas](wiki:options-and-keys#reading-options-in-lua)).

Cada aplicação deixa o jogo de acordo com o perfil, então não é preciso limpar antes: um mod desligado ou removido sai do jogo na próxima aplicação. Cada mod ganha patches próprios, então uma aplicação escreve só os patches dos mods que mudaram. Patches feitos antes, para este perfil ou outro, entram no jogo por link a partir da pasta `patch-cache` ao lado dele em vez de serem escritos de novo, então desligar e religar um mod grande, ou trocar de perfil, leva um segundo. Quando só mudaram valores de opção ou teclas, nada é reconstruído. Cada aplicação segue estes passos:

1. Verifica se o jogo é a versão que o Obsidian conhece (veja abaixo).
2. Decide qual mod vence em cada recurso, seguindo a ordem de carregamento.
3. Compila o Lua de cada mod, e o carregador, em código que o jogo consegue rodar.
4. Para cada bundle do jogo, escreve os patches de cada mod que mudou como arquivos temporários ao lado dos arquivos do jogo, ou os coloca por link a partir do cache, e escreve a lista de mods aplicados para o carregador.
5. Se a pasta de saves mudou desde o último backup, faz backup dela. O primeiro backup e os 9 mais novos são guardados, então o save de antes de qualquer mod fica.
6. Coloca os patches novos no lugar dos antigos.

Quando uma aplicação demora, uma janela mostra o progresso e um botão **Cancelar**. Cancelar funciona até o passo 5: os patches temporários são apagados, e o jogo fica com os mods, as configurações e os backups da última aplicação, como se esta nunca tivesse rodado. O passo 6 leva um instante e sempre vai até o fim, então cancelar durante ele não muda nada.

**Jogar**, na barra no topo da janela, abre o jogo com os mods da última aplicação. **Jogar** não aplica, então mudanças pendentes ficam fora do jogo até **Aplicar**. Sem nada aplicado, **Jogar** pergunta antes, já que o jogo abriria vanilla. **Não perguntar de novo** para a pergunta, e **Perguntar antes de jogar sem mods**, na aba Sistema das [Configurações](app:settings), a traz de volta.

## Limpar {#purge}

Limpar apaga todos os patches que o Obsidian colocou no jogo e confere que nenhum ficou, então o jogo volta a ser o jogo vanilla. A biblioteca e os perfis ficam, e a próxima aplicação traz os mods de volta, por link a partir do cache, num instante.

A pasta `patch-cache`, em `ObsidianLauncher` na pasta do jogo, guarda até 2 GB de patches que não estão no jogo, primeiro os usados por último. O jogo nunca lê essa pasta. Os patches que estão no jogo não ocupam espaço extra ali, já que cada um é o mesmo arquivo com dois nomes. **Patches prontos**, na aba Sistema das [Configurações](app:settings), mostra o que a pasta guarda, define quanto ela guarda (nada, ou de 1 a 10 GB) e a esvazia com **Apagar patches prontos**.

> [!NOTE]
> Patches que outra ferramenta ou uma pessoa colocou na pasta do jogo aparecem em **Outros patches**, na aba Sistema das [Configurações](app:settings), e Limpar nunca os apaga. Os patches do Obsidian ficam acima deles. **Remover outros patches**, ali, os tira do jogo para a pasta `removed-patches` na pasta de dados, de onde podem ser copiados de volta à mão.

> [!WARNING]
> Limpe e use **Apagar patches prontos** antes de desinstalar o Obsidian. Os patches ficam na pasta do jogo até algo removê-los, então o jogo continuaria rodando os mods.

## A verificação da versão {#the-build-check}

O Obsidian foi feito para uma versão da Steam de HELLDIVERS. Quando alguns arquivos do jogo diferem dessa versão, a barra no topo da janela mostra **Arquivos do jogo alterados**, e um clique nesse aviso mostra quais arquivos diferem e o que fazer. Aplicar e Jogar continuam funcionando, e o Obsidian nunca escreve por cima de um arquivo original do jogo.

HD1 não recebe atualização desde 2020, então isso quase sempre quer dizer que um mod foi copiado direto para a pasta `contents`. Os mods do Obsidian carregam por cima dele, e onde os dois mudam a mesma coisa, vence o do Obsidian. Para recuperar os arquivos conhecidos, limpe, verifique os arquivos do jogo na Steam e então adicione o mod copiado com **Adicionar**. Adicionar mods espera até os arquivos baterem de novo, já que compara cada mod com os arquivos originais.

O carregador confere a versão do jogo toda vez que o jogo abre. Numa versão que ele não conhece, nenhum mod roda e o jogo avisa.

## Saves {#saves}

Uma aplicação nunca edita o progresso. Enquanto há conteúdo de sessão em jogo, o carregador só apaga os resultados esperando envio, para que não cheguem à Guerra Galáctica depois. Mods de sessão podem mudar progresso, como XP e desbloqueios, e o Obsidian não desfaz isso, por isso cada aplicação faz um backup antes. Os backups ficam na pasta `backups` da pasta de dados do app, e a lista **Backups dos saves**, na aba Sistema das [Configurações](app:settings), abre cada um. O [editor de saves](wiki:saves#the-save-editor) é a única parte do Obsidian que muda progresso, e só em saves Sandbox.
