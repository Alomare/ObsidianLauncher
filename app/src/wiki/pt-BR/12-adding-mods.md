---
title: Adicionar e atualizar mods
group: Primeiros passos
summary: O Obsidian Kit, importar um mod, requisitos, atualizações e remover um mod.
---

## Importar {#importing}

A [Loja](app:store) instala mods com um clique. Para um mod baixado em outro lugar, arraste a pasta ou o `.zip` para a lista de mods na aba [Mods](app:mods), ou clique no botão verde **Adicionar** acima da lista e escolha **Importar .zip** ou **Importar pasta**. Vários arquivos podem entrar de uma vez, e uma notificação diz o que aconteceu com cada um.

O Obsidian copia o mod para a biblioteca, então o download pode ser apagado depois. Nada chega ao jogo até a próxima aplicação.

### Mods feitos para o Obsidian {#mods-made-for-obsidian}

Um mod feito para o Obsidian tem um arquivo `obsidian.json` no topo da pasta ou do arquivo compactado. O Obsidian lê dele o nome, a versão, as opções e as teclas, e os mostra nos detalhes do mod.

### Mods antigos {#older-mods}

A maioria dos mods de HD1 compartilhados hoje substitui bundles inteiros do jogo, com arquivos de nomes como `9e13b2414b41b842`. O Obsidian compara cada bundle desse mod com o do jogo e guarda só os recursos que o mod muda de fato, então dois mods antigos que mexem em coisas diferentes podem rodar juntos. Mods que trazem arquivos `.patch_0` ou `.patch_1` também são importados, sem renomear nada à mão.

Mods antigos entram com o escopo **não especificado**, porque o Obsidian não sabe o que eles mudam num jogo compartilhado. Eles rodam como mods de cliente: nunca deixam um jogador fora de um lobby e não podem desligar no meio de uma missão ([Escopos](wiki:scopes)). Se mods antigos mudam só bancos de som, eles entram como mods de **cliente**, já que mudanças de som ficam num PC só.

Um patch para outro mod não traz esse mod junto. Importe os dois e ponha o patch mais abaixo na lista. Confira para qual versão o patch foi feito: os arquivos que os dois compartilham vêm do patch, então um patch para uma versão antiga leva esses arquivos de volta àquela versão.

Um mod que é só um preset do ReShade (um `ReShadePreset.ini`) não é um mod do jogo. Ele precisa do ReShade na pasta do jogo, e a importação avisa.

> [!NOTE]
> Quando os arquivos do jogo diferem dos originais, a importação para, já que comparar bundles precisa dos arquivos originais. Mods copiados à mão para a pasta do jogo causam isso: verifique os arquivos do jogo na Steam e importe de novo.

## O Obsidian Kit {#the-obsidian-kit}

Três mods vêm com o Obsidian, na pasta trancada **Obsidian Kit** no topo da lista:

- **Obsidian Patches**: pequenas correções, cada uma uma opção ([F.A.Q](wiki:faq#what-is-obsidian-patches)). Ligado desde o início.
- **Obsidian API**: a biblioteca em que o Patches, o Trainer e muitos outros mods se baseiam ([Obsidian API](wiki:obsidian-api)). Ligado desde o início.
- **[Obsidian Trainer](wiki:trainer)**: um menu no jogo que muda quase tudo. Desligado até ser ligado.

São mods como os outros: ligam e desligam, se atualizam pelo GitHub e podem ser removidos. Um clique no cadeado destranca a pasta, e então os mods podem mudar de lugar e a pasta pode ser renomeada ou apagada. Um mod do Kit removido se instala de novo pela fileira Obsidian Kit no topo da Loja.

## Requisitos {#dependencies}

Alguns mods precisam de outros para funcionar, como o Obsidian API. Ligar e desligar mods nunca muda outros mods: um mod sem um requisito ainda é aplicado e inicia, sem ele. Uma corrente partida laranja ao lado do nome marca esse mod, e a dica diz o que falta ou está desligado.

Um clique na corrente abre a aba **Dependências** nos detalhes do mod. Ela lista cada mod que este exige, com o estado à direita (**Ligado**, **Desligado** ou **Não instalado**), e os mods que exigem este. Se a Loja lista um mod ausente, um link **Loja** aparece ao lado dele.

## Atualizar {#updating}

Importe a nova versão do mesmo jeito. Se a biblioteca tem um mod com o mesmo id, a nova versão o substitui, e a notificação mostra os números da versão antiga e da nova. Valores das opções e teclas ficam, exceto em opções cujo tipo o autor mudou.

### Pelo GitHub {#from-github}

Mods podem indicar um repositório do GitHub. Para esses mods, o Obsidian pergunta ao GitHub por novas versões quando pedido, e ao iniciar, a menos que tenha perguntado nas últimas seis horas:

- **Procurar atualizações de todos**, um ícone no topo da aba Mods, pergunta sobre cada um desses mods.
- **Procurar atualizações**, na barra no rodapé da lista, pergunta sobre os mods marcados.

Quando um mod tem uma nova versão, a coluna Versão a mostra em dourado, e os detalhes mostram **Atualizar para**. Um clique em qualquer um mostra a nova versão e um link para o changelog, depois pede confirmação. O botão dourado com um número, no topo da aba Mods, instala de uma vez todas as atualizações pendentes. Só releases estáveis com versão maior são oferecidas, e nada instala sem um clique. Aplique depois para pôr as novas versões no jogo.

A aba Versões nos detalhes lista cada release, por canal, com o que cada uma mudou, e instala qualquer uma, inclusive as mais antigas ([Canais](wiki:sharing#channels)).

## Remover {#removing}

Clique com o botão direito num mod e escolha **Remover**, ou use a lixeira abaixo do botão de fechar nos detalhes. Para remover vários, marque-os e use **Remover** na barra no rodapé da lista. O mod sai do jogo na próxima aplicação.

## Imagens {#pictures}

Um mod pode trazer uma imagem quadrada. Para usar outra, abra o mod nos detalhes e clique na imagem. Perfis recebem uma imagem do mesmo jeito.
