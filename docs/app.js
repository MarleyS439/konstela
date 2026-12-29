(function () {
  const root = document.documentElement;
  const themeBtn = document.getElementById("themeToggle");
  const themeLabel = document.getElementById("themeLabel");
  const sunIcon = document.getElementById("themeIconSun");
  const moonIcon = document.getElementById("themeIconMoon");
  const langBtn = document.getElementById("langToggle");
  const langLabel = document.getElementById("langLabel");

  const previewImg = document.getElementById("previewImage");
  const lightbox = document.getElementById("lightbox");
  const lightboxImg = document.getElementById("lightboxImg");
  const lightboxClose = document.getElementById("lightboxClose");

  // English comes from the page itself; these are the texts that are not in
  // the markup, plus the Portuguese translation.
  const extra = {
    en: {
      themeLight: "Light",
      themeDark: "Dark",
      btnCopied: "Copied"
    },
    pt: {
      themeLight: "Claro",
      themeDark: "Escuro",
      btnCopied: "Copiado"
    }
  };

  const pt = {
      "panelBadge": "KDE Plasma 6",
      "navFeatures": "Recursos",
      "navSecurity": "Segurança",
      "navScreens": "Telas",
      "navInstall": "Instalar",
      "navApps": "Mais apps",
      "heroKicker": "Navegador web para KDE Plasma 6 · v1.0.45",
      "heroTitle": "Um navegador web privado e isolado, feito para o KDE Plasma",
      "heroLead": "O Konstela roda cada site dentro de um isolamento, bloqueia anúncios e rastreadores, guarda suas senhas cifradas e põe as abas paradas em repouso para a memória render. Feito com Qt WebEngine, PySide6 e Kirigami, ele se encaixa no Plasma: downloads no painel, abas abertas no KRunner e compartilhamento pelo KDE Connect.",
      "ctaDownload": "Baixar",
      "ctaSource": "Código-fonte",
      "chipSandbox": "Isolado (bubblewrap + Landlock)",
      "chipBlock": "Bloqueador de anúncios e rastreadores",
      "chipMemory": "Abas em repouso",
      "chipSync": "Sync com o Nextcloud",
      "tabStart": "Página inicial",
      "tabBrowse": "Navegando",
      "tabTasks": "Gerenciador de tarefas",
      "zoomHint": "Clique para ampliar",
      "featEyebrow": "Tudo em um só lugar",
      "featTitle": "Um navegador que respeita você e o seu computador",
      "featSub": "Feito para parecer parte do Plasma 6: segue seu esquema de cores, fontes, ícones e idioma.",
      "f1Title": "Isolado por padrão",
      "f1Desc": "O navegador inteiro roda num isolamento do bubblewrap, com uma regra Landlock do kernel e um D-Bus filtrado. Ele só enxerga Downloads, suas pastas pessoais (só leitura) e os próprios dados; um site malicioso não alcança o resto dos seus arquivos.",
      "f2Title": "Anúncios e rastreadores bloqueados",
      "f2Desc": "Bloqueador embutido com EasyList, EasyPrivacy, EasyList Português, a lista de Peter Lowe e listas do AdGuard opcionais, bloquear elemento pelo botão direito, AdGuard DNS por HTTPS opcional, sem client hints, permissões por site com indicador de câmera e microfone em uso, avisos de endereços enganosos e um registro de segurança.",
      "f3Title": "Senhas cifradas",
      "f3Desc": "Os logins salvos são cifrados com AES-256-GCM, com uma chave derivada da sua senha mestra (scrypt), e guardados no KWallet como entradas embaralhadas. Quem ler a carteira não vê as senhas nem de quais sites elas são.",
      "f4Title": "Leve na memória",
      "f4Desc": "Abas paradas congelam, são comprimidas no zram (uma aba congelada cai de centenas de MB para quase nada e volta na hora, sem recarregar) e depois saem da memória, mais cedo quando o kernel acusa falta de memória: primeiro a que libera mais e você menos usa. Aba de fundo que gasta processador congela antes quando falta CPU. A sessão restaura sem carregar todas as abas, abas do mesmo site dividem um processo, um gerenciador de tarefas (Shift+Esc) mostra quanto cada aba gasta e permite travar abas para impedir a suspensão (travar muitas abas aumenta o uso de memória e CPU), e o YouTube recebe um formato que a placa de vídeo decodifica (H.264 quando ela não faz VP9).",
      "f5Title": "Abas do seu jeito",
      "f5Desc": "Arraste abas entre janelas ou para fora, numa janela nova; visualização dividida lado a lado ou empilhada (Ctrl+Shift+D) com divisória arrastável, Ctrl+1..9 para trocar de aba, tela cheia real (F11) ocultando as barras do navegador, pastas de favoritos na página inicial e no painel lateral com organização por arraste, janelas anônimas que esquecem tudo ao fechar, reabrir aba fechada, modo escuro nos sites, código QR da página, menu completo no botão direito (compartilhar, salvar, imprimir, código-fonte), sugestões de pesquisa, extensões e ferramentas de desenvolvedor.",
      "f6Title": "Em casa no Plasma",
      "f6Desc": "Downloads no painel do Plasma com progresso na barra de tarefas; downloads pausados ou em andamento sobrevivem ao fechamento do navegador e continuam de onde pararam; favoritos, histórico e abas abertas no KRunner; envio para o celular pelo KDE Connect; janelas que seguem as Atividades e configurações em Kirigami.",
      "f7Title": "Sincronize com o seu Nextcloud",
      "newPill": "Novo",
      "f7Desc": "Favoritos e senhas acompanham você entre computadores pelo seu próprio Nextcloud, sem conta no Konstela e sem servidor de terceiros. Entre com o login oficial do Nextcloud (uma senha de aplicativo que você revoga quando quiser), escolha uma senha do cofre, e tudo é cifrado de ponta a ponta com AES-256-GCM antes de sair do computador: o servidor só guarda dados cifrados. As mudanças se mesclam sozinhas, mesmo com vários computadores, e as exclusões também viajam.",
      "f7a": "Seu perfil do Nextcloud: foto, nome e e-mail no menu",
      "f7b": "Backups cifrados diários (os 7 últimos), listados nas configurações com Restaurar e Excluir",
      "f7c": "Formato de backup documentado e versionado, que as próximas versões continuam lendo",
      "f7d": "Senhas só sincronizam desbloqueadas; proteção contra cópias antigas reapresentadas",
      "secEyebrow": "Segurança",
      "secTitle": "Camadas de proteção, explicadas",
      "secSub": "Nenhum navegador deixa você totalmente seguro, mas o Konstela limita o que um site ruim pode fazer e mostra o que bloqueou.",
      "p1Title": "Isolamento em volta do navegador",
      "p1Desc": "Além da sandbox do próprio Chromium, o Konstela abre dentro do <strong>bubblewrap</strong> com a pasta pessoal vazia, uma regra <strong>Landlock</strong> contra sockets ocultos e sinais, e um <code>xdg-dbus-proxy</code> que só deixa passar as chamadas D-Bus de que ele precisa.",
      "p2Title": "Menos rastreamento por padrão",
      "p2Desc": "Anúncios e rastreadores bloqueados, client hints desligados, o idioma enviado aos sites segue o do sistema, e as <strong>janelas anônimas</strong> guardam cookies e histórico só até a última fechar. Apagar os dados ao sair existe, mas nunca vem ligado.",
      "p3Title": "Você decide as permissões",
      "p3Desc": "Câmera, microfone, compartilhamento de tela, localização e notificações são pedidos site a site, podem ser revogados a qualquer momento e mostram um indicador enquanto estão em uso. As correções de segurança chegam pelo pacote <code>qt6-webengine</code> da sua distribuição.",
      "scrEyebrow": "Mais telas",
      "scrTitle": "Um olhar mais de perto",
      "scrSub": "Clique em qualquer captura para ampliar. Elas seguem o tema claro ou escuro escolhido no topo. A interface é em português do Brasil.",
      "winPerf": "Konstela — Desempenho",
      "winPrivacy": "Konstela — Privacidade",
      "winPlasma": "Konstela — Integração com o Plasma",
      "s1Title": "Desempenho",
      "s1Desc": "Memória agora, abas em repouso e o vídeo mais leve no YouTube.",
      "s2Title": "Privacidade",
      "s2Desc": "O bloqueador, suas listas e os dados de navegação.",
      "s3Title": "Integração com o Plasma",
      "s3Desc": "Downloads, Atividades, KRunner e KDE Connect, cada um pode ser desligado.",
      "shotCredit": "As páginas mostradas nas capturas são do kde.org, sob CC BY-SA 4.0.",
      "compatEyebrow": "Compatibilidade",
      "compatTitle": "Feito para o Plasma 6 no Linux",
      "cColComponent": "Camada / Integração",
      "cColDetails": "Suporte",
      "cRowDesktopLabel": "Área de trabalho",
      "cRowDesktop": "KDE Plasma 6, no Wayland ou no X11. Outras áreas de trabalho funcionam, sem as integrações do Plasma.",
      "cRowEngineLabel": "Motor e toolkit",
      "cRowEngine": "Qt WebEngine (Chromium) via PySide6, Kirigami e Kirigami Addons. Testado com PySide6 6.12, Chromium 140, Kirigami 6.32 e Plasma 6.8.",
      "cRowSandboxLabel": "Isolamento",
      "cRowSandbox": "<code>bubblewrap</code> e <code>xdg-dbus-proxy</code>; o Landlock precisa do Linux 6.12 ou mais novo (em kernels antigos ele é pulado).",
      "cRowDistroLabel": "Distribuições",
      "cRowDistroVal": "Pacote pronto para Arch Linux e derivadas (CachyOS, EndeavourOS, Manjaro). Em outras distribuições, o instalador de uma linha instala para o seu usuário, se a distribuição tiver o PySide6 com Qt WebEngine.",
      "cRowOptLabel": "Opcionais",
      "cRowOptVal": "<code>kwallet</code> para salvar senhas, <code>kdeconnect</code> para mandar páginas ao celular, <code>kactivitymanagerd</code> para as Atividades e <code>krunner</code> para achar abas e favoritos.",
      "cRowLangLabel": "Idioma",
      "cRowLangVal": "Interface em português do Brasil. Os sites recebem o idioma do sistema.",
      "cRowLicLabel": "Licença",
      "cRowLicVal": "Proprietária, gratuita para baixar e usar em casa e no trabalho, em quantos computadores quiser. Redistribuição, modificação e revenda não são permitidas.",
      "instEyebrow": "Instalar",
      "instTitle": "Instale o Konstela no seu sistema",
      "instSub": "O pacote Arch e o arquivo do código-fonte são gerados pelo GitHub Actions a cada versão, com somas SHA-256.",
      "tabScript": "Instalador de uma linha",
      "archNote": "O pacote não é assinado, então o pacman não instala direto da URL. Baixe-o junto com o SHA256SUMS na mesma pasta, confira e instale o arquivo local. As dependências vêm dos repositórios oficiais.",
      "btnDownloadArch": "Baixar .pkg.tar.zst (v1.0.45)",
      "btnCopy": "Copiar",
      "scriptTitle": "Qualquer distribuição, só para o seu usuário",
      "scriptNote": "Baixa a versão mais recente, confere o SHA-256 e instala o Konstela em <code>~/.local</code> com atalho no menu, o comando <code>konstela</code> e o plugin do KRunner. <strong>Nunca usa sudo</strong>: se faltar alguma dependência, diz qual e para. Rodar de novo atualiza o Konstela.",
      "scriptOptions": "Acrescente <code>-s -- --uninstall</code> depois de <code>bash</code> para remover; seus favoritos, histórico, senhas e configurações são mantidos.",
      "footLicense": "Proprietário, gratuito para usar",
      "footRepo": "Repositório",
      "footLicenseLink": "Licença",
      "footApps": "Todos os apps",
      "footNote": "O Konstela é um projeto independente, não feito pelo KDE, pelo Google nem pela Mozilla. KDE® e Plasma® são marcas da KDE e.V."
  };

  // Snapshot of the English texts that ship in the markup.
  const en = {};
  document.querySelectorAll("[data-i18n]").forEach((el) => {
    en[el.getAttribute("data-i18n")] = el.textContent.trim();
  });
  document.querySelectorAll("[data-i18n-html]").forEach((el) => {
    en[el.getAttribute("data-i18n-html")] = el.innerHTML.trim();
  });
  const strings = { en: en, pt: pt };

  let currentLang = "en";
  let currentScreen = "start";

  function resolvedDark() {
    const mode = root.getAttribute("data-theme");
    if (mode === "dark") return true;
    if (mode === "light") return false;
    return window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;
  }

  function shotSrc(name) {
    return "screenshots/" + name + (resolvedDark() ? "-dark" : "") + ".png";
  }

  function syncShots() {
    document.querySelectorAll("img[data-shot]").forEach((img) => {
      const src = shotSrc(img.getAttribute("data-shot"));
      if (img.getAttribute("src") !== src) img.setAttribute("src", src);
    });
  }

  function syncThemeUI() {
    const isDark = resolvedDark();
    sunIcon.style.display = isDark ? "block" : "none";
    moonIcon.style.display = isDark ? "none" : "block";
    themeLabel.textContent = isDark ? extra[currentLang].themeLight : extra[currentLang].themeDark;
    syncShots();
  }

  function applyLang(lang) {
    currentLang = lang;
    root.setAttribute("data-lang", lang);
    root.lang = lang === "pt" ? "pt-BR" : "en";
    langLabel.textContent = lang === "pt" ? "EN" : "PT";
    const dict = strings[lang];
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      if (dict[key] !== undefined) el.textContent = dict[key];
    });
    document.querySelectorAll("[data-i18n-html]").forEach((el) => {
      const key = el.getAttribute("data-i18n-html");
      if (dict[key] !== undefined) el.innerHTML = dict[key];
    });
    syncThemeUI();
  }

  themeBtn.addEventListener("click", () => {
    root.setAttribute("data-theme", resolvedDark() ? "light" : "dark");
    syncThemeUI();
  });

  if (window.matchMedia) {
    window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", syncThemeUI);
  }

  langBtn.addEventListener("click", () => {
    applyLang(currentLang === "pt" ? "en" : "pt");
  });

  document.querySelectorAll(".win-tab").forEach((btn) => {
    btn.addEventListener("click", () => {
      currentScreen = btn.getAttribute("data-screen");
      document.querySelectorAll(".win-tab").forEach((b) => {
        const active = b === btn;
        b.classList.toggle("active", active);
        b.setAttribute("aria-selected", active ? "true" : "false");
      });
      previewImg.setAttribute("data-shot", currentScreen);
      syncShots();
    });
  });

  document.querySelectorAll(".inst-tab").forEach((btn) => {
    btn.addEventListener("click", () => {
      const target = btn.getAttribute("data-install");
      document.querySelectorAll(".inst-tab").forEach((b) => {
        const active = b === btn;
        b.classList.toggle("active", active);
        b.setAttribute("aria-selected", active ? "true" : "false");
      });
      document.querySelectorAll(".install-pane").forEach((pane) => {
        pane.classList.toggle("active", pane.id === "pane-" + target);
      });
    });
  });

  document.querySelectorAll(".copy-btn").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const codeEl = document.getElementById(btn.getAttribute("data-copy"));
      if (!codeEl) return;
      try {
        await navigator.clipboard.writeText(codeEl.textContent.trim());
        btn.textContent = extra[currentLang].btnCopied;
        setTimeout(() => {
          btn.textContent = strings[currentLang].btnCopy;
        }, 1600);
      } catch (_) {}
    });
  });

  document.querySelectorAll(".viewport-zoom").forEach((btn) => {
    btn.addEventListener("click", () => {
      const img = btn.querySelector("img");
      lightboxImg.src = img.src;
      lightboxImg.alt = img.alt;
      lightbox.hidden = false;
    });
  });

  lightboxClose.addEventListener("click", () => {
    lightbox.hidden = true;
  });

  lightbox.addEventListener("click", (e) => {
    if (e.target === lightbox) lightbox.hidden = true;
  });

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && !lightbox.hidden) lightbox.hidden = true;
  });

  const preferred = (navigator.languages && navigator.languages[0]) || navigator.language || "en";
  applyLang(preferred.toLowerCase().startsWith("pt") ? "pt" : "en");
})();
