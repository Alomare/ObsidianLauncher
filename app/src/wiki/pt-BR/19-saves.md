---
title: Saves
group: Primeiros passos
summary: Saves Oficiais e Sandbox, Steam Cloud e o grupo de matchmaking Sandbox.
---

A aba [Saves](app:saves) guarda todos os saves da conta Steam conectada no PC, em dois grupos:

- Saves **Oficiais**, marcados com uma estrela, são os arquivos normais do jogo, os que a Guerra Galáctica e a Steam conhecem.
- Saves **Sandbox**, marcados com um cubo, são saves extras que o Obsidian guarda à parte, para jogar com mods, guerras personalizadas e o editor. Eles nunca chegam à Guerra Galáctica.

O save marcado **Ativo** é o que o jogo abre na próxima vez. Nada aqui muda enquanto o jogo está aberto.

A aba segue o layout da aba Mods: os saves à esquerda, com patente, amostras e tempo jogado, e os detalhes do save selecionado à direita, com botões para o que ele pode fazer. O menu do botão direito numa linha tem as mesmas ações, e um clique duplo num Sandbox abre o editor. **Novo**, no topo, cria um save Sandbox ou Oficial em branco, ou importa um Sandbox de um zip.

Saves Sandbox têm uma caixa de seleção, e **Ctrl+A** marca todos os mostrados. A barra no rodapé então exporta os marcados, um zip cada numa pasta, ou os apaga; o save ativo fica.

## Saves Oficiais {#official-saves}

Um save Oficial é o progresso que o jogo e a Steam conhecem. Na primeira vez que a aba Saves abre, os arquivos atuais do jogo entram como um save Oficial chamado Main. Um save Oficial pode:

- **Mudar para este save**, um save Oficial mais antigo, ou **Restaurar** uma cópia. O Obsidian primeiro guarda o save em uso na biblioteca e faz backup dos arquivos do jogo, depois escreve o save escolhido por cima deles.
- **Novo** começa um save Oficial em branco, guardado na biblioteca até alguém mudar para ele.
- **Cópia** guarda uma cópia do save para voltar depois.
- **Duplicar como Sandbox** copia o progresso para um novo Sandbox e deixa o save Oficial como está.
- **Apagar** remove um save Oficial guardado na biblioteca, um por vez, depois de um backup e de digitar o nome do save. O save Oficial nos arquivos do jogo não pode ser apagado: mude para outro save Oficial antes.

Saves Oficiais não podem ser renomeados, exportados nem editados.

### Steam Cloud {#steam-cloud}

O jogo carrega primeiro a cópia da Steam Cloud. Então, quando saves Oficiais são trocados com o jogo fechado, o Obsidian escreve os arquivos da Cloud além dos locais. A Steam envia o novo save na próxima sincronização e não mostra nenhuma janela. Quando a Steam não está acompanhando os arquivos, o Obsidian escreve só os locais, e o jogo recria os arquivos da Cloud no próximo salvamento. Mudar de save também apaga os resultados esperando envio aos servidores do jogo, para que saves antigos não relatem missões antigas.

Os backups dos arquivos do jogo ficam na pasta de backups ([Onde ficam os arquivos](wiki:how-obsidian-works#where-your-files-are)).

## Saves Sandbox {#sandbox-saves}

Saves Sandbox existem só neste PC, então nunca tocam a Steam Cloud nem os arquivos Oficiais. Saves Sandbox podem ser criados, duplicados (também a partir de um save Oficial), renomeados, apagados, exportados para um zip, importados de um e [editados](#the-save-editor).

Todo Sandbox novo, em branco, duplicado ou importado, começa com todos os tutoriais feitos: o treinamento básico, os tutoriais da guerra galáctica, a introdução e as dicas do almirante na nave, e as setas do hellpod.

Saves Sandbox precisam do Obsidian Loader no jogo. Se **Jogar** for apertado com um Sandbox selecionado e nada aplicado, o Obsidian pede para [aplicar](wiki:deploy-and-purge) antes, e **Aplicar o carregador**, na aba Saves, põe o carregador no jogo sem nenhum mod. Sem o carregador, o jogo abre o save Oficial, intacto.

### O grupo de matchmaking Sandbox {#the-sandbox-matchmaking-pool}

Saves Sandbox não podem mexer na guerra oficial. Enquanto um Sandbox está ativo:

- O envio de resultados aos servidores do jogo é bloqueado e os resultados pendentes são descartados.
- As conquistas são bloqueadas.
- Jogadores Sandbox só veem e entram em lobbies de outros jogadores Sandbox, e o terminal de multijogador mostra **Sandbox públicos** acima da lista de lobbies. Amigos estão incluídos: um jogador num Sandbox e um amigo num save Oficial não entram um no lobby do outro, e o convite recusado explica isso.

Saves Oficiais entram em qualquer lobby, como sempre ([Jogar online](wiki:multiplayer)). Uma guerra personalizada do Commander roda num save Sandbox, num grupo separado: qualquer Sandbox, ou o que foi criado para a guerra quando nenhum é escolhido ou quando o anfitrião restringe a guerra a ele.

## O editor de saves {#the-save-editor}

**Editar** num Sandbox abre o editor, com o jogo fechado. As mudanças esperam por **Salvar**, que escreve todas de uma vez. **Descartar**, a seta ao lado de Salvar, esquece todas, e a seta no fim de uma linha desfaz só a mudança daquela linha. As abas são:

- **Visão geral**: as estatísticas do save, **Maximizar tudo** e **Zerar progresso**. Os dois perguntam antes e gravam na hora, então não podem ter outras mudanças pendentes.
- **Personagem**: a patente (uma lista ligada ao campo de XP), as amostras com os pontos de pesquisa que elas dão, cosméticos, influência dos chefes e marcadores de tutorial.
- **Arsenal**: armas, estratagemas e vantagens, uma tabela por categoria, com uma caixa de busca. Cada linha tem um interruptor de posse, as armas têm melhorias nomeadas e os estratagemas têm um nível.
- **Mods**: uma seção por mod com dados no save. Mods desligados ficam acinzentados e mantêm os dados. Para mods que saíram da biblioteca, os dados são listados pelo nome, com um botão de apagar.

Nomes e limites dos itens vêm de uma lista tirada do jogo. Itens do save que a lista não conhece são mantidos e mostrados com o nome bruto. Itens que vêm com uma patente não podem ser desligados, já que a patente os devolve.

### DLC pago {#paid-dlc}

O Obsidian lê quais DLC a conta Steam possui nos saves Oficiais, onde o jogo registra isso a cada login.

- DLC possuído mostra **Possuído na Steam**. A Steam o concede, então o interruptor de posse fica ligado, mas as melhorias podem mudar, e os cosméticos de DLC possuído podem ser escolhidos. **Maximizar tudo** maximiza as melhorias de DLC possuído, e **Zerar progresso** as zera.
- DLC que a conta não possui aparece trancado, com um cadeado no lugar do interruptor, e as listas de cosméticos deixam esses cosméticos de fora. O editor nunca escreve esse DLC, e Maximizar tudo e Zerar progresso não mexem nele.

A verificação é tão recente quanto o último login. DLC comprado depois disso, ou desmarcado na Steam naquele login, conta como não possuído até o jogo abrir uma vez com um save Oficial. O registro dentro de um Sandbox é ignorado, já que Sandboxes importados podem trazer o registro de outro jogador.

> [!NOTE]
> Saves exportados e importados são sempre saves Sandbox. A importação confere o arquivo, remove os resultados pendentes e remove do save importado o DLC pago que a conta não possui.
