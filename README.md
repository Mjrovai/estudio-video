# Video Editor Studio

App livre e aberto para Mac que edita aulas gravadas e cria vídeos narrados. A transcrição, a voz, a tradução e as sugestões de IA rodam no próprio Mac, sem serviços pagos e sem chaves.

*A free, open-source Mac app for editing recorded lectures and creating narrated videos, with local AI. The interface and the manual are in Portuguese.*

**[Página do app](https://mjrovai.com/video-editor-studio/)** · **[Baixar](https://github.com/Mjrovai/estudio-video/releases/latest)** · **[Manual](manual/MANUAL.md)**

![Janela principal do Video Editor Studio](manual/telas/geral.jpg)

## O que faz

- Linha do tempo com trilhas, cortes, transições, títulos, imagem sobre imagem e movimento em fotos.
- Limpeza de gravações de aula (pausas, trechos que não são aula, nomes de pessoas) a partir da transcrição.
- Abertura e fechamento a partir dos slides originais.
- Legendas, correção de nomes técnicos e tradução para inglês e espanhol.
- Narração com voz clonada, importação de PowerPoint, animação de slides e roteiro com ajuda de IA.
- Exportação para YouTube, aula e celular, com as legendas em arquivos separados.

## Instalar

Precisa de um Mac com chip Apple (M1 ou mais novo), macOS 15 ou mais novo e cerca de 14 GB livres para a voz e as legendas.

1. Baixe `Video-Editor-Studio.zip` em [Releases](https://github.com/Mjrovai/estudio-video/releases/latest) e abra-o.
2. Arraste o app para **Aplicativos** e tente abrir. O macOS bloqueia, porque o app não tem a assinatura paga da Apple.
3. Em **Ajustes do Sistema → Privacidade e Segurança**, clique em **Abrir Mesmo Assim**.
4. Na tela de início, clique em **Preparar este Mac…** para instalar a voz, as legendas e a IA.

Cortes, títulos e exportação funcionam sem o passo 4.

## Compilar

Precisa das Command Line Tools da Apple (não precisa do Xcode) e do [uv](https://docs.astral.sh/uv/), que o app usa para instalar a voz.

```bash
git clone https://github.com/Mjrovai/estudio-video.git
```

```bash
cd estudio-video && ./instalar.sh
```

O `empacotar.sh` só compila, em `build/`. O manual em PDF só é gerado se houver Python com Playwright e o Google Chrome; sem eles, o app sai sem o PDF.

## Programas que o app usa

Ficam fora deste repositório. Sem um deles, só a função correspondente para.

| Função | Programa |
|---|---|
| Transcrição | Whisper (mlx-whisper) e FFmpeg |
| Narração | OmniVoice e uma amostra de voz, gravada no app |
| Slides | LibreOffice |
| Tradução, limpeza e roteiro | Ollama ou Splash, em `localhost` |

## Licença

O código está sob a [licença MIT](LICENSE): pode usar, mudar e distribuir. Os programas e modelos de terceiros têm as suas próprias licenças, em [TERCEIROS.md](TERCEIROS.md).

**Atenção:** o modelo de voz do OmniVoice só permite uso não comercial. E só clone a voz de quem autorizou.

## Créditos

Código gerado por Claude Opus 5.5 e Claude Opus 5.6 (Anthropic), sob a direção de Marcelo Rovai.

As notas de projeto estão em [ESPECIFICACAO.md](ESPECIFICACAO.md).
