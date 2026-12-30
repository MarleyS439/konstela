<div align="center">
  <img src="icons/konstela.svg" width="96" height="96" alt="Ícone do Konstela" />
  <h1>Konstela</h1>
  <p><strong>Um navegador web privado e isolado, feito para o KDE Plasma</strong></p>
  <p>
    <a href="https://github.com/MarleyS439/konstela/actions/workflows/ci.yml"><img src="https://github.com/MarleyS439/konstela/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <a href="https://github.com/MarleyS439/konstela/releases/latest"><img src="https://img.shields.io/github/v/release/MarleyS439/konstela" alt="Última versão" /></a>
    <img src="https://img.shields.io/badge/Desktop-KDE%20Plasma%206-1D99F3.svg" alt="KDE Plasma 6" />
    <img src="https://img.shields.io/badge/Motor-Qt%20WebEngine-41CD52.svg" alt="Qt WebEngine" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/Licen%C3%A7a-Propriet%C3%A1ria%2C%20uso%20gratuito-lightgrey.svg" alt="Licença: proprietária, uso gratuito" /></a>
  </p>
  <p>
    <a href="https://marleys439.github.io/konstela/"><strong>Site</strong></a> ·
    <a href="https://github.com/MarleyS439/konstela/releases/latest"><strong>Baixar</strong></a> ·
    <a href="https://marleys439.github.io/">Mais apps</a> ·
    <a href="README.md">English</a>
  </p>
</div>

---

O **Konstela** é um navegador web para o **KDE Plasma 6**, feito com **Qt WebEngine (Chromium), PySide6 e Kirigami**. Ele roda dentro de um isolamento, bloqueia anúncios e rastreadores, guarda suas senhas cifradas e põe as abas paradas em repouso, e se encaixa no Plasma: downloads no painel, abas abertas no KRunner e compartilhamento pelo KDE Connect.

A interface é em **português do Brasil**; os sites recebem o idioma do sistema.

## Capturas de tela

<p align="center">
  <img src="docs/screenshots/start.png" width="49%" alt="Página inicial com pesquisa e sites fixados" />
  <img src="docs/screenshots/browse-dark.png" width="49%" alt="Navegando no kde.org no Breeze Escuro" />
  <img src="docs/screenshots/tasks.png" width="49%" alt="Gerenciador de tarefas com memória e CPU por aba" />
  <img src="docs/screenshots/performance-dark.png" width="49%" alt="Configurações de desempenho no Breeze Escuro" />
</p>

As versões clara e escura de cada tela estão em [`docs/screenshots/`](docs/screenshots/). As páginas mostradas são do kde.org (CC BY-SA 4.0).

## Recursos

1. **Isolamento**
   * O navegador inteiro roda no **bubblewrap**, além da sandbox do próprio Chromium: pasta pessoal vazia, só com Downloads (leitura e escrita), suas pastas pessoais (só leitura) e os dados do Konstela.
   * Uma regra **Landlock** (Linux 6.12+) bloqueia sockets abstratos ocultos e sinais para outros programas.
   * O D-Bus passa pelo **xdg-dbus-proxy**, que só libera as chamadas de que o Konstela precisa (notificações, KWallet, portais, painel de downloads, KDE Connect, Atividades, teclas de mídia).
   * Opções perigosas do Chromium (`--no-sandbox`, depuração remota e afins) são ignoradas, venham de onde vierem.
2. **Privacidade**
   * **Bloqueador de anúncios e rastreadores** embutido, com EasyList, EasyPrivacy, EasyList Português e a lista de Peter Lowe, atualizadas sozinhas, e **listas do AdGuard** opcionais (base, rastreamento, português/espanhol, avisos de cookies, pop-ups, redes sociais).
   * **Bloquear elemento** pelo botão direito, e regras próprias na sintaxe do AdBlock e do AdGuard.
   * **AdGuard DNS** opcional, por HTTPS: domínios de anúncio e rastreio nem chegam a ser encontrados.
   * **Client hints desligados**; o `Accept-Language` enviado aos sites segue o idioma do sistema.
   * **Janelas anônimas**: cookies, logins, cache e histórico duram só até a última aba anônima fechar.
   * **Apagar dados ao fechar** existe, com confirmação, e nunca vem ligado.
3. **Segurança**
   * **Permissões por site** para câmera, microfone, compartilhamento de tela, localização e notificações, com indicador ao vivo e revogação em um clique.
   * Avisos de endereços enganosos (`https://banco.com:x@atacante.com/`), erros de certificado e links para aplicativos externos.
   * **Registro de segurança** do que foi bloqueado e uma página com as proteções ativas.
4. **Senhas**
   * Os logins salvos são cifrados com **AES-256-GCM**; a chave vem da sua **senha mestra** (scrypt) e só fica na memória enquanto as senhas estão desbloqueadas.
   * Guardadas no **KWallet** como entradas embaralhadas, de nomes aleatórios: quem ler a carteira não vê as senhas nem os sites.
   * **Sincronização com o Nextcloud** de favoritos e senhas, **cifrada de ponta a ponta**: você entra pela página do seu Nextcloud, o servidor só guarda dados embaralhados e mantém um backup cifrado por dia (os 7 últimos), que você restaura ou exclui nas configurações. O formato do backup é versionado para continuar valendo nas próximas versões. A foto, o nome e o e-mail da conta aparecem no menu.
5. **Leve na memória**
   * Abas paradas **congelam** (sem usar processador) depois de 5 minutos e **saem da memória** depois de 1 hora; os dois tempos podem ser mudados. Congeladas, elas são **comprimidas no zram** do sistema: a memória delas cai para quase nada e a aba volta na hora, sem recarregar.
   * Quando a memória aperta (memória livre ou a pressão PSI do kernel), sai primeiro a aba que mais vale tirar: a que libera mais memória, está parada há mais tempo e é menos usada (o uso soma a cada visita e cai pela metade a cada 30 minutos, então as abas a que você sempre volta ficam). Abas travadas no gerenciador de tarefas, tocando som ou vídeo, usando câmera, microfone ou tela, carregando ou com texto não enviado nunca entram em repouso.
   * Quando falta processador (a pressão PSI do kernel), uma aba de fundo que continua gastando CPU congela antes, e a aba que você usa fica com o processador. Nada é limitado com valores fixos.
   * **Páginas leves**: as regras do bloqueador que escondem anúncios entram no instante em que a página nasce, antes de ter conteúdo, então o navegador nunca precisa refazer o estilo de uma página pronta; a detecção de formulários de login só olha o que acabou de entrar na página, sem forçar o layout; a sessão e o histórico só são gravados quando mudam.
   * **Restaurar a sessão sem carregar tudo**: só a aba visível carrega; as outras, quando você abrir.
   * **Um processo por site**: abas do mesmo site dividem um processo (sites diferentes continuam isolados).
   * **Gerenciador de tarefas** (Shift+Esc): memória e processador de cada aba, em todas as janelas, com Ir para, Travar (impede a suspensão; travar muitas abas aumenta o uso de memória e CPU), Tirar da memória e Fechar.
   * Decodificação de vídeo pela placa de vídeo (VA-API) pelo Qt WebEngine, e a opção de **vídeo mais leve no YouTube**: sem AV1 e, se a placa de vídeo não decodificar VP9 (o próprio motor informa), H.264, o formato mais leve para o processador.
6. **Abas e janelas**
   * Arraste abas entre janelas, ou para fora da janela para abrir uma nova.
   * **Visualização dividida** lado a lado ou empilhada (Ctrl+Shift+D ou menu do botão direito da aba), com divisória arrastável, controles de trocar/orientação/fechar e duplo clique para centralizar; **Ctrl+1..9** troca de aba e **Ctrl+N** abre uma nova janela.
   * Reabrir abas fechadas, sites fixados e mais visitados na página inicial, buscadores com atalhos.
   * Modo escuro nos sites, código QR da página, extensões e ferramentas de desenvolvedor.
   * **Menu do botão direito** para links, imagens, texto e páginas (compartilhar, código QR, salvar como MHTML, imprimir pelo Plasma, código-fonte, inspecionar), com os atalhos de teclado em todos os menus.
   * **Sugestões de pesquisa** do buscador em uso.
7. **Integração com o Plasma** (cada uma pode ser desligada)
   * Downloads no **painel do Plasma**, com cancelar, e progresso no ícone da **barra de tarefas**.
   * Downloads concluídos em **Recentes**, e o endereço de origem gravado no arquivo (o Dolphin mostra).
   * **KRunner**: favoritos, histórico, abas abertas e `ks: termo` para pesquisar.
   * **KDE Connect**: mande a página atual para o celular.
   * **Atividades**: cada janela reabre na Atividade em que estava.
   * Janela de **configurações em Kirigami** (Ctrl+Shift+,), visual Breeze e o esquema de cores do sistema.
8. **Downloads**
   * Downloads pausados ou em andamento **sobrevivem a fechar e reabrir o Konstela**: o arquivo parcial fica numa pasta privada de dados, aparece em Downloads e continua de onde parou (HTTP Range), inclusive pelo painel de downloads.
   * Histórico de downloads, aviso de conclusão e integração com Recentes; downloads de janelas anônimas duram só até a sessão anônima terminar e nunca são guardados.

## Instalação

### Arch Linux e derivadas (CachyOS, EndeavourOS, Manjaro)

Baixe o pacote e o `SHA256SUMS` da [versão mais recente](https://github.com/MarleyS439/konstela/releases/latest), confira e instale:

```bash
curl -LO https://github.com/MarleyS439/konstela/releases/download/v1.0.35/konstela-1.0.35-1-any.pkg.tar.zst
curl -LO https://github.com/MarleyS439/konstela/releases/download/v1.0.35/SHA256SUMS
sha256sum -c SHA256SUMS --ignore-missing
sudo pacman -U konstela-1.0.35-1-any.pkg.tar.zst
```

O pacote é gerado pelo GitHub Actions a partir do código da tag, com o [`packaging/PKGBUILD`](packaging/PKGBUILD); as dependências vêm dos repositórios oficiais.

### Qualquer distribuição (só para o seu usuário)

```bash
curl -fsSL https://raw.githubusercontent.com/MarleyS439/konstela/main/install.sh | bash
```

O instalador baixa a versão mais recente, **confere o SHA-256** e instala o Konstela em `~/.local/share/konstela-app`, com atalho no menu, o comando `konstela` (`~/.local/bin`) e o plugin do KRunner. Ele nunca usa `sudo`: se faltar alguma dependência, diz qual e para. Rode de novo para atualizar; acrescente `-s -- --uninstall` depois de `bash` para remover (seus dados em `~/.local/share/konstela` são mantidos).

Ele precisa do **PySide6 com Qt WebEngine**, Kirigami, Kirigami Addons, qqc2-desktop-style, Prison, PyGObject, python-cryptography, dbus-python, **bubblewrap** e **xdg-dbus-proxy**. No Arch:

```bash
sudo pacman -S --needed pyside6 qt6-webengine kirigami kirigami-addons qqc2-desktop-style prison \
  python-gobject python-cryptography python-dbus bubblewrap xdg-dbus-proxy breeze-icons
```

### A partir de uma cópia local

```bash
git clone https://github.com/MarleyS439/konstela.git
cd konstela
./install.sh
```

O app sempre roda da própria cópia em `~/.local/share/konstela-app`, nunca da pasta clonada, e essa pasta fica invisível dentro do isolamento.

## Uso

* `konstela [endereço…]` abre endereços; `-n` abre numa janela nova e `-p` numa aba anônima (`-n -p`: uma janela anônima).
* `KONSTELA_NO_SANDBOX=1 konstela` roda sem o isolamento externo (não recomendado; a sandbox do Chromium continua ligada).
* Seus dados ficam em `~/.local/share/konstela` (favoritos, histórico, configurações, dados dos sites) e `~/.cache/konstela`. As senhas ficam no KWallet, cifradas.
* As correções de segurança do motor chegam com as atualizações do `qt6-webengine` da sua distribuição; **Configurações → Segurança** mostra a versão do Chromium e o nível de correções em uso.

## Estrutura do projeto

| Caminho | O que é |
| --- | --- |
| `main.py` | O navegador: perfis, janelas, bloqueador, senhas, permissões, integração com o Plasma, gerenciamento de memória |
| `sandbox.py` | Abre o Konstela dentro do bubblewrap, xdg-dbus-proxy e Landlock |
| `konstela/` | Pacote Python interno (`security/` para o armazém cifrado de segredos, `ai/` para ponte desacoplada de IA/Kepler) |
| `qml/` | Interface (Kirigami / Qt Quick) |
| `js/` | Scripts injetados nas páginas (preenchimento de senhas, barras de rolagem, preferência de codec do YouTube) |
| `krunner/` | Plugin do KRunner (D-Bus) |
| `packaging/PKGBUILD` | Pacote Arch |
| `install.sh` | Instalador por usuário |
| `docs/` | Site (GitHub Pages) |

## Licença

© 2026 MarleyS439. Todos os direitos reservados.

O Konstela é **software proprietário de uso gratuito**: você pode baixá-lo das versões oficiais, instalar e usar em quantos computadores quiser, em casa ou no trabalho. Redistribuir, modificar, revender ou reaproveitar o código não é permitido. Veja a [LICENSE](LICENSE) (em inglês e português) e o [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) com os componentes de código aberto que ele usa.

O Konstela é um projeto independente, sem vínculo com o KDE, o Google ou a Mozilla, nem endossado por eles. KDE® e Plasma® são marcas da KDE e.V.
