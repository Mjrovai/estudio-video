# Manual do Video Editor Studio

O Video Editor Studio edita aulas gravadas e cria vídeos narrados. Quase tudo roda no próprio Mac: a transcrição, a voz, a tradução e as sugestões da IA. Ele não usa serviços pagos.

Este manual vale para a versão 1.0. Há também um vídeo de 5 minutos e meio que mostra os mesmos passos: menu **Ajuda → Vídeo de apresentação**. O manual está no mesmo menu, como página e em **PDF**.

> Na dúvida sobre um botão, pare o mouse em cima dele: aparece uma explicação curta.

## Por onde começar

![Tela de início do Video Editor Studio, com cinco opções](telas/inicio.jpg)

| Você tem | Escolha | Veja |
|---|---|---|
| Fotos, vídeos e sons soltos | **Projeto novo** | [Editar na linha do tempo](#editar-na-linha-do-tempo) |
| Uma apresentação de PowerPoint | **De um PowerPoint** | [Vídeo narrado a partir de slides](#vídeo-narrado-a-partir-de-slides) |
| Uma aula ou reunião gravada | **De uma gravação** | [Aula gravada, do começo ao fim](#aula-gravada-do-começo-ao-fim) |
| Um vídeo pronto, para outra voz narrar | **Trocar a voz** | [Trocar a voz de um vídeo pronto](#trocar-a-voz-de-um-vídeo-pronto) |
| Um projeto já começado | **Abrir projeto…** ou a lista de recentes | |

Cada projeto é uma pasta com tudo dentro:

- `projeto.json`: a montagem.
- `midias`: cópias dos vídeos, fotos e sons. Os originais não são movidos nem alterados.
- `legendas`: um arquivo por língua.
- `videos`: o lugar sugerido para os vídeos exportados.

A pasta pode mudar de lugar ou de computador. Para vê-la no Finder, use **Arquivo → Mostrar a pasta do projeto**.

## A janela

![Janela principal: mídias à esquerda, vídeo no centro, ajustes à direita e linha do tempo embaixo](telas/geral.jpg)

- **Esquerda, Mídias:** os arquivos do projeto. O sinal verde indica que a mídia está em uso.
- **Centro:** o vídeo e os botões mais usados. Para assistir em **tela cheia**, clique nas duas setas ou aperte **F**. Na tela cheia, mexa o mouse para ver os controles; **F** ou **Esc** volta à edição.
- **Direita:** os ajustes do que estiver selecionado. Sem nada selecionado, mostra o projeto e o volume de cada trilha.
- **Embaixo, linha do tempo:** uma trilha para cada coisa. A linha vermelha é o cursor.

## Editar na linha do tempo

![Linha do tempo com três fotos e um som](telas/edicao.jpg)

1. Traga os arquivos com **⌘I**, ou arraste-os do Finder para **Mídias**.
2. Arraste cada mídia para uma trilha. Para criar uma trilha nova, solte abaixo da última.
3. Toque e pause com a **barra de espaço**.
4. Com a **mãozinha**, no meio do clipe, arraste para mudá-lo de lugar ou de trilha. Na ponta, o cursor vira uma **seta dupla**: ali você encurta ou alonga. Num clipe muito estreito, aproxime com **⌘+** para alcançar a ponta.

### Cortar um pedaço

1. Leve o cursor ao começo do pedaço e aperte **⌘B**. O clipe vira dois.
2. Leve o cursor ao fim do pedaço e aperte **⌘B** de novo.
3. Clique no pedaço do meio e aperte **Delete**.
4. Arraste o clipe seguinte para fechar o espaço.

Apagar um clipe não apaga a mídia: ela continua em **Mídias**, sem o sinal verde de uso. Para tirá-la de lá, use o botão direito → **Tirar da biblioteca**.

Clicar num clipe da linha do tempo destaca a mídia dele em **Mídias**.

Errou? **⌘Z** desfaz e **⇧⌘Z** refaz.

### Inserir uma imagem ou um vídeo

Arrastar uma mídia para a trilha põe a mídia **por cima** do que já está lá. Para **inserir**, empurrando o que vem depois, há dois jeitos:

- Leve o cursor até o ponto, clique na mídia da biblioteca com o **botão direito** e escolha **Inserir no cursor, empurrando o resto**.
- Arraste a mídia e solte com a tecla **⌥** apertada.

Perto do começo ou do fim de uma cena, ela entra na emenda, sem cortar nada. Todas as trilhas andam juntas, com vozes, títulos e legendas.

Um som que passa pelo ponto, como uma música de fundo, é dividido em dois, com silêncio durante a parte inserida. O app avisa quando isso acontece. ⌘Z desfaz.

### Passagem entre dois clipes

- **Corte seco:** um termina e o outro começa.
- **Fusão:** um desaparece enquanto o outro aparece. Clique no segundo clipe e aperte **⌘T**.

### O painel da direita

![Painel de ajustes de uma foto](telas/painel.jpg)

- **Início e Duração:** em segundos. O valor vale só para o clipe selecionado.
- **Lugar na tela:** tela cheia, ou **Pequeno num canto**, por cima do resto. Mude o lugar arrastando na tela do vídeo.
- **Foto na tela:** inteira, ou preenchendo a tela.
- **Movimento:** aproxima, afasta ou desliza a foto devagar. Em **Do meu jeito**, você marca o quadro do começo e o do fim.
- **Entrada e saída pelo preto:** o clipe surge do preto e volta a ele.
- **Transição:** fusão ou corte seco com o clipe anterior.

### Títulos

Use o botão **Aa** ou **Linha do tempo → Novo título**. Há três modelos: abertura, letreiro com nome e cargo, e créditos finais. **Título antes do vídeo** empurra o resto para abrir espaço.

### Vários clipes juntos

Selecione com **⌘clique**, ou todos com **⌘A**, e arraste um deles. **Esc** desfaz a seleção.

### Separar o som do vídeo

Selecione o clipe e aperte **⌥⌘B**. O som vai para uma trilha própria, onde dá para cortá-lo ou mudar o volume.

## Aula gravada, do começo ao fim

A ordem recomendada é: limpar, pôr abertura e fechamento, gerar as legendas, corrigir os nomes, traduzir, revisar e exportar.

Limpe antes de gerar as legendas: elas saem só do que ficou no vídeo.

### 1. Limpar a gravação

1. Na tela de início, escolha **De uma gravação**. Num projeto aberto, use **Linha do tempo → Limpar gravação…**
2. Se quiser, escreva os nomes próprios e técnicos da aula. Isso ajuda a transcrição.
3. Clique em **Analisar a gravação** e espere. Uma aula longa demora alguns minutos.

![Janela Limpar gravação com as sugestões à esquerda e a transcrição à direita](telas/limpar-lista.jpg)

À esquerda aparecem as sugestões: trechos pessoais, avisos, problemas técnicos, pausas e palavras repetidas. À direita, tudo o que foi dito. **Nada é cortado sem a sua decisão.**

4. Em cada sugestão, clique em **Cortar** ou **Manter**. O botão **Ouvir** toca o trecho; **Como fica** toca como se ele já tivesse saído.

![Sugestões decididas: três para cortar e uma para manter](telas/limpar-decididos.jpg)

Neste exemplo, o aviso sobre a entrega do trabalho foi marcado como **Manter**, porque a sugestão levaria junto um pedaço da aula.

5. Para cortar só uma parte, clique na frase da transcrição e aperte **Delete**. Depois do primeiro clique, dá para escolher uma palavra.

![Uma única frase riscada na transcrição](telas/limpar-marcados.jpg)

6. Clique em **Aplicar cortes**. O vídeo se fecha sozinho.

A gravação original não muda. Para recuperar um trecho, abra **Limpar gravação…** outra vez e use **Trazer de volta**.

> **Aceitar tudo de uma vez:** o menu com a contagem (por exemplo, **Nestes 5**) tem **Cortar todos** e **Cortar só os que não têm aviso**. O segundo é mais seguro: deixa para você os trechos que podem ser parte da aula.

> **Alunos:** a análise procura trechos pessoais, mas pode deixar passar algum. Antes de publicar, confira se aparecem nomes, notas, rostos ou vozes de alunos.

### 2. Abertura e fechamento

![Janela Abertura e fechamento, com o primeiro e o último slide](telas/cartoes.jpg)

1. Abra **Linha do tempo → Abertura e fechamento…**
2. Escolha o PowerPoint da aula. O primeiro slide abre o vídeo e o último visível fecha.
3. A duração, a passagem e o movimento já vêm no padrão das suas aulas. Mude se quiser.
4. Clique em **Pôr no vídeo**.

Para usar outra figura, clique em **Usar outra imagem…**

### 3. Legendas em português

![Janela Gerar legendas da fala](telas/fala.jpg)

Abra **Linha do tempo → Gerar legendas da fala…** e clique em **Criar legendas em português**. Se a gravação já passou por Limpar gravação, elas saem na hora.

### 4. Corrigir nomes

![Lista de trocas sugeridas para nomes escritos errado](telas/nomes.jpg)

A transcrição escreve nomes técnicos pelo som. No exemplo, "XIAOML Kit" virou "Xiaomi Kit".

1. A lista abre sozinha depois das legendas. Também está em **Linha do tempo → Corrigir nomes nas legendas…**
2. Confira cada linha. O botão ▶ toca o trecho.
3. Mude o texto da direita se for preciso e desmarque o que estiver errado.
4. Clique em **Corrigir**.

Para arrumar uma legenda isolada, clique nela na linha do tempo e edite o texto no painel da direita.

> **Corrija o português antes de traduzir.** Um erro que fica passa para as outras línguas. Se corrigir depois, traduza de novo ou arrume também a tradução.

### 5. Traduzir

![Janela Traduzir legendas, para inglês e espanhol](telas/traduzir.jpg)

1. Deixe o **Splash** ou o **Ollama** aberto.
2. Abra **Linha do tempo → Traduzir legendas…**
3. Marque as línguas e clique em **Traduzir**. Uma aula de 50 minutos leva cerca de 2 minutos por língua com o Splash.

### 6. Revisar a tradução

![Revisão lado a lado, português e inglês](telas/revisar.jpg)

Em **Linha do tempo → Revisar tradução…**, o português fica à esquerda e a tradução à direita. Clique no tempo para ver aquele ponto no vídeo. O que você muda entra na hora no projeto; salve com **⌘S**.

![A aula pronta, com cartões e legendas na linha do tempo](telas/aula-pronta.jpg)

## Vídeo narrado a partir de slides

### 1. Importar

Escolha **De um PowerPoint** ou use **⇧⌘N**. Cada slide visível vira uma imagem e as notas viram o texto da narração. O arquivo original não muda.

As animações e os vídeos do PowerPoint não são importados. O Video Editor Studio tem a sua própria animação, explicada adiante.

### 2. Revisar os textos no Roteiro

![Janela Roteiro, com os slides à esquerda e os textos à direita](telas/roteiro.jpg)

Abra com **⌘R**.

- Leia e corrija cada texto. Uma linha nova faz uma pausa maior.
- **Escrever com IA:** o modelo olha os slides sem texto e escreve um rascunho. Confira nomes, números e fatos.
- **Expressão:** põe no texto uma pausa, uma risada ou uma surpresa. A legenda não mostra essas marcas.
- **Voz**, ao lado de cada texto: quem fala naquela cena. Assim um vídeo pode ter duas vozes, como o professor e uma personagem.
- **Voz de todas**, no alto: troca a voz do vídeo inteiro. Se houver mais de uma, o app pergunta antes.
- **Narrar em** e **Qualidade:** a língua e quantas tomadas por frase.
- **Marcar todos** e **Desmarcar todos**, embaixo: escolhem quais cenas serão gravadas agora.

### 3. Gerar a voz

Clique em **Gerar áudio e legendas**. Cada slide espera a sua fala terminar.

- **Ouvir** toca a fala. **Outra tomada** grava de novo o mesmo texto.
- Se aparecer **Ouça com atenção**, o app achou que uma palavra pode ter saído errada.
- Se mudar o texto depois, gere outra vez aquele slide.
- Se a voz ler mal uma sigla, escreva no painel da direita como ela deve ser dita. A legenda continua com a escrita normal.

### 4. Animar os slides

![Janela de animação, com as partes do slide numeradas](telas/animacao.jpg)

**Animar todos…** faz as partes de cada slide aparecerem quando a fala chega nelas. Para ajustar, clique em **Animação** no slide:

- **Entrou na hora errada?** Clique na parte e depois na palavra certa.
- **Falta uma parte?** Clique nela na imagem, ou arraste para marcar uma área.
- **Ver** toca só aquele slide.

Confira cada slide. A animação automática às vezes junta várias partes na mesma palavra, como neste exemplo.

### Corrigiu o PowerPoint depois?

Use **Arquivo → Atualizar slides da apresentação…** O app compara os slides e troca as imagens. Os textos e as vozes ficam.

### O mesmo vídeo em outra língua

**Arquivo → Criar versão em outra língua…** faz uma cópia do projeto e traduz os textos. Revise no Roteiro e gere a voz. O projeto original não muda.

### Trocar a voz de um vídeo feito no Video Editor Studio

Abra o projeto e o Roteiro (**⌘R**). Mude a **Voz** de uma cena, ou **Voz de todas**, e clique em **Gerar áudio e legendas**. As cenas em foto se ajustam à nova fala. Nas cenas em vídeo, confira o final: a fala nova pode ficar mais longa ou mais curta.

### Trocar a voz de um vídeo pronto

Serve para qualquer vídeo que já tenha fala, mesmo feito em outro programa. O app escreve o que é dito, você muda o texto e outra voz grava tudo de novo.

1. Na tela de início, clique em **Trocar a voz** e escolha o vídeo. Com o vídeo já no projeto, use **Linha do tempo → Trocar a voz do vídeo…**
![Janela Trocar a voz do vídeo](telas/trocar.jpg)

2. Escolha a **língua falada**, a **voz nova** e a trilha onde está a fala. Clique em **Escrever a fala**.
3. O **Roteiro** abre com a fala dividida em trechos, cada um no seu tempo. **Ouvir o original** toca o vídeo naquele ponto.
4. Corrija e mude os textos. Para tirar uma fala, apague o texto dela. Se duas pessoas falam, escolha a **Voz** de cada trecho.
5. Clique em **Gerar áudio e legendas**. A voz nova entra no lugar da antiga, com as legendas.

O que convém saber:

- **Corte o vídeo antes.** Os trechos ficam presos ao tempo, e um corte depois tira a fala do lugar.
- **A música some junto.** Se ela está gravada com a fala, o app não separa as duas. Ponha outra música numa trilha de áudio.
- **Texto mais longo que o original:** o app acelera a voz um pouco, até 1,2 vez. Se ainda não couber, o Roteiro avisa para encurtar o texto.
- **Pessoa falando na tela:** a boca não acompanha a voz nova.
- **Outra língua:** troque a voz primeiro e depois use **Arquivo → Criar versão em outra língua…**
- **Para voltar atrás:** ⌘Z desfaz. O arquivo original do vídeo nunca muda.

### Narrar uma foto num projeto comum

Clique na foto e depois em **Escrever narração…**, no painel da direita.

## Exportar

No menu **Arquivo**:

| Opção | Para quê |
|---|---|
| **Exportar Original 1080p (YouTube, filmes)…** | Filmes e animações, com a melhor qualidade |
| **Exportar Aula 1080p (YouTube, tela e slides)…** | Aulas longas: arquivo cerca de cinco vezes menor |
| **Exportar Celular 720p…** | Mandar por mensagem, como no WhatsApp |

No **Celular 720p**, a miniatura cobre os três primeiros quadros (um décimo de segundo). Assim a prévia no WhatsApp não fica branca. A duração e as legendas não mudam.

Com o vídeo saem as legendas de cada língua, em dois formatos: **SRT** (YouTube) e **VTT** (páginas da internet).

Por padrão, a legenda **não** é desenhada na imagem. Para desenhá-la, escolha a língua em **No vídeo**, no painel das legendas. Para o YouTube, deixe em **Nenhuma (só arquivos)**.

### Miniatura

Cada exportação grava também a miniatura, ao lado do vídeo: `nome-miniatura.jpg`, em 1280×720. Ela mostra os títulos da tela, mas não as legendas.

O app escolhe um quadro do começo do vídeo. Para escolher outro, leve o cursor até ele e use **Arquivo → Usar o quadro do cursor como miniatura**. A escolha fica no projeto. **Miniatura automática** desfaz a escolha.

Se já houver uma miniatura com o mesmo nome, a antiga vai para o Lixo.

Para guardar qualquer quadro como imagem, em 1920×1080, use **Arquivo → Salvar o quadro do cursor como imagem…**

## Publicar no YouTube

O Video Editor Studio não publica nada; ele entrega os arquivos. O caminho que funcionou no teste da aula:

1. Suba o vídeo como **privado**.
2. Diga ao YouTube que a língua falada é o português.
3. Envie os arquivos SRT em português, inglês e espanhol.
4. Espere as dublagens automáticas, se estiverem ligadas no seu canal.
5. Ouça alguns trechos em cada língua.
6. Só então torne o vídeo público.

No teste, as falas dubladas só apareceram depois que o vídeo ficou público. Não sabemos se isso é regra ou coincidência.

Se usou a voz clonada, marque no YouTube a opção de conteúdo alterado ou gerado por IA.

## Salvar e recuperar

- **⌘S** salva. **⇧⌘S** cria uma cópia em outra pasta.
- O que ainda não foi salvo é copiado sozinho, cerca de 2 segundos depois de cada mudança. Se o app fechar de repente, ele oferece recuperar na próxima vez que abrir.
- Essa cópia não substitui um backup. Guarde a pasta do projeto também em outro disco.

## Atalhos

| Tecla | O que faz |
|---|---|
| Espaço | Toca e pausa |
| F | Assiste em tela cheia, e volta |
| ← → | Um quadro; com ⇧, um segundo |
| Home e End | Começo e fim |
| ⌘B | Divide o clipe no cursor |
| Delete | Apaga o que está selecionado |
| ⌥/ | Apara o clipe até o cursor |
| ⌘T | Fusão de 0,5 s com o clipe anterior |
| ⌘D | Duplica |
| ⌘A | Seleciona todos os clipes |
| Esc | Desfaz a seleção |
| ⌥⌘B | Separa o som do vídeo |
| M | Põe um marcador no cursor |
| ⌥← e ⌥→ | Marcador anterior e próximo |
| ⌘+ e ⌘− | Aproxima e afasta a linha do tempo |
| ⌘Z e ⇧⌘Z | Desfaz e refaz |
| ⌘R | Roteiro |
| ⌘I | Importa mídia |
| ⌘N | Projeto novo |
| ⇧⌘N | Projeto a partir de um PowerPoint |
| ⌘O | Abre um projeto |
| ⌘S e ⇧⌘S | Salva e salva como |

## Quando algo não funciona

| O que acontece | O que fazer |
|---|---|
| "Nem o Splash nem o Ollama estão respondendo" | Abra um dos dois e tente de novo |
| A IA não escreve o texto dos slides | O modelo precisa ler imagens; escolha outro na lista |
| A voz demora para começar | Na primeira vez o programa de voz carrega o modelo; espere |
| Uma palavra saiu errada na voz | Clique em **Outra tomada**, ou mude a escrita para o som certo |
| Os slides não são importados | Veja em **Ajuda → Preparar este Mac…** se o PowerPoint está **Pronto** |
| A legenda não aparece no vídeo exportado | É o padrão: ela sai em arquivos separados |
| A abertura ficou com a imagem errada | Abra **Abertura e fechamento…** e escolha o PowerPoint outra vez |
| Cortou o que não devia | **⌘Z**, ou **Trazer de volta** em Limpar gravação |

## Instalar em outro Mac

O Mac precisa ter chip Apple (M1 ou mais novo) e macOS 15 ou mais novo. São precisos cerca de 14 GB livres.

1. Baixe `Video-Editor-Studio.zip` em [mjrovai.com/video-editor-studio](https://mjrovai.com/video-editor-studio/) e abra-o com dois cliques. Aparece a pasta **Video Editor Studio**, com o app e este manual em PDF.
2. Arraste o **Video Editor Studio** para **Aplicativos** e tente abrir. O macOS bloqueia.
3. Em **Ajustes do Sistema → Privacidade e Segurança**, clique em **Abrir Mesmo Assim**.
4. Na tela de início, clique em **Preparar este Mac…** e depois em **Instalar o que falta**.

![Janela Preparar este Mac, com as três partes](telas/preparar.jpg)

**Já tinha o Video Editor Studio?** Feche-o, arraste o novo para **Aplicativos** e escolha **Substituir**. Se o Mac bloquear, repita o passo 3.

**Já tinha a versão antiga, chamada Estúdio?** Feche-a, arraste o Video Editor Studio para **Aplicativos** e jogue o **Estudio** antigo no Lixo. Os projetos, as vozes e o que já foi instalado continuam valendo.

Deixe o app aberto e o Mac na tomada até as três linhas mostrarem **Pronto**. Se uma falhar, clique em **Instalar** de novo.

## Criar uma voz

1. Abra **Ajuda → Vozes…** e escreva o nome da pessoa.
![Janela Vozes, com o texto a ler e o botão Gravar](telas/vozes.jpg)

2. Clique em **Gravar** e leia o texto da tela em voz normal, num lugar quieto. Também dá para usar uma gravação de 5 a 20 segundos.
3. Clique em **Terminar** e depois em **Ouvir**. O texto tem de ser exatamente o que foi dito; corrija se precisar.
4. Marque a autorização e clique em **Guardar a voz**.

A voz passa a aparecer na lista de vozes da narração. Para ela falar outra língua, grave outra amostra com o mesmo nome. A amostra fica só naquele Mac.

> Só clone a voz de quem autorizou. O modelo de voz (OmniVoice) só permite **uso não comercial**.

## Programas que o Video Editor Studio usa

Se um deles faltar, só a função correspondente para. Para instalar, use **Ajuda → Preparar este Mac…**

| Função | Programa |
|---|---|
| Ouvir a fala e escrever | Whisper |
| Voz da narração | OmniVoice |
| Abrir o PowerPoint | LibreOffice |
| Traduzir, sugerir cortes e escrever textos | Splash ou Ollama |

## Licença

O Video Editor Studio é livre e aberto, sob a licença MIT. O código está em [github.com/Mjrovai/estudio-video](https://github.com/Mjrovai/estudio-video). Os programas da tabela acima têm as suas próprias licenças; a lista está no arquivo `TERCEIROS.md`, que vem com o app.

## O que ele ainda não faz

- Capítulos e resumo da aula.
- Borrar rostos ou nomes na imagem.
- Importar as animações do PowerPoint.
- Usar IAs pagas pela internet, como o DeepSeek.
- Enviar o vídeo ao YouTube.
