// T-Box para Safari: detecta magnets, enlaces .torrent y archivos de sitios compatibles con TorBox,
// y los manda a T-Box (tbox://add?text=…). No envía nada a ningún servidor.
(() => {
  if (window.top !== window || window.__tboxLoaded) return;
  window.__tboxLoaded = true;

  const B = typeof browser !== 'undefined' ? browser : chrome;
  // Idioma del navegador: español, portugués, francés, alemán o italiano; cualquier otro, inglés.
  const LANG = (navigator.language || '').toLowerCase().slice(0, 2);
  const TEXTS = {
    es: {
      big: 'Bajar con T-Box', small: 'Sitio compatible con T-Box', hide: 'Ocultar en este sitio', cancel: 'Cancelar',
      pick: 'Elige qué mandar a T-Box', pickNote: 'Se abre T-Box para que confirmes.', page: 'Esta página',
      send: n => `Mandar a T-Box (${n})`, badge: 'Mandar a T-Box', magnet: 'Magnet', torrent: 'Archivo .torrent',
      paused: 'En pausa en TorBox', pausedTitle: 'TorBox tiene este sitio en pausa',
      pausedNote: 'Está en la lista de TorBox, pero por ahora desactivado, así que mandar el enlace fallaría. Cuando TorBox lo reactive, este botón vuelve a funcionar solo.',
      ok: 'Entendido'
    },
    en: {
      big: 'Download with T-Box', small: 'Works with T-Box', hide: 'Hide on this site', cancel: 'Cancel',
      pick: 'Choose what to send to T-Box', pickNote: 'T-Box opens so you can confirm.', page: 'This page',
      send: n => `Send to T-Box (${n})`, badge: 'Send to T-Box', magnet: 'Magnet', torrent: '.torrent file',
      paused: 'Paused on TorBox', pausedTitle: 'TorBox has this site paused',
      pausedNote: "It's on TorBox's list but turned off for now, so sending the link would fail. When TorBox turns it back on, this button will work again by itself.",
      ok: 'Got it'
    },
    pt: {
      big: 'Baixar com o T-Box', small: 'Site compatível com o T-Box', hide: 'Ocultar neste site', cancel: 'Cancelar',
      pick: 'Escolha o que enviar para o T-Box', pickNote: 'O T-Box abre para você confirmar.', page: 'Esta página',
      send: n => `Enviar para o T-Box (${n})`, badge: 'Enviar para o T-Box', magnet: 'Magnet', torrent: 'Arquivo .torrent',
      paused: 'Em pausa no TorBox', pausedTitle: 'O TorBox pausou este site',
      pausedNote: 'Ele está na lista do TorBox, mas desativado por enquanto, então enviar o link daria erro. Quando o TorBox o reativar, este botão volta a funcionar sozinho.',
      ok: 'Entendi'
    },
    fr: {
      big: 'Télécharger avec T-Box', small: 'Site compatible avec T-Box', hide: 'Masquer sur ce site', cancel: 'Annuler',
      pick: 'Choisissez quoi envoyer à T-Box', pickNote: "T-Box s'ouvre pour que vous confirmiez.", page: 'Cette page',
      send: n => `Envoyer à T-Box (${n})`, badge: 'Envoyer à T-Box', magnet: 'Magnet', torrent: 'Fichier .torrent',
      paused: 'En pause sur TorBox', pausedTitle: 'TorBox a mis ce site en pause',
      pausedNote: "Il est dans la liste de TorBox, mais désactivé pour le moment : l'envoi du lien échouerait. Quand TorBox le réactivera, ce bouton fonctionnera de nouveau tout seul.",
      ok: 'Compris'
    },
    de: {
      big: 'Mit T-Box laden', small: 'Funktioniert mit T-Box', hide: 'Auf dieser Seite ausblenden', cancel: 'Abbrechen',
      pick: 'Wähle, was an T-Box gesendet wird', pickNote: 'T-Box öffnet sich, damit du bestätigen kannst.', page: 'Diese Seite',
      send: n => `An T-Box senden (${n})`, badge: 'An T-Box senden', magnet: 'Magnet-Link', torrent: '.torrent-Datei',
      paused: 'Bei TorBox pausiert', pausedTitle: 'TorBox hat diese Seite pausiert',
      pausedNote: 'Sie steht auf der TorBox-Liste, ist aber vorerst deaktiviert. Das Senden des Links würde also fehlschlagen. Sobald TorBox sie wieder aktiviert, funktioniert diese Taste von selbst wieder.',
      ok: 'Verstanden'
    },
    it: {
      big: 'Scarica con T-Box', small: 'Sito compatibile con T-Box', hide: 'Nascondi su questo sito', cancel: 'Annulla',
      pick: 'Scegli cosa inviare a T-Box', pickNote: 'Si apre T-Box per farti confermare.', page: 'Questa pagina',
      send: n => `Invia a T-Box (${n})`, badge: 'Invia a T-Box', magnet: 'Magnet', torrent: 'File .torrent',
      paused: 'In pausa su TorBox', pausedTitle: 'TorBox ha messo in pausa questo sito',
      pausedNote: "È nell'elenco di TorBox, ma per ora è disattivato, quindi l'invio del link non riuscirebbe. Quando TorBox lo riattiverà, questo pulsante tornerà a funzionare da solo.",
      ok: 'Ho capito'
    }
  };
  const T = TEXTS[LANG] || TEXTS.en;
  // Hugging Face: /org/modelo, /datasets/org/dataset y sus archivos (resolve, blob, tree).
  // Las primeras partes reservadas del sitio (spaces, docs, blog…) no son modelos.
  const HF = /^\/(datasets\/)?(?!(models|datasets|spaces|docs|blog|pricing|login|join|settings|organizations|collections|papers|posts|learn|tasks|chat|enterprise|new|search|api|notifications|inference-endpoints|changelog|terms-of-service|privacy)\/)[\w.-]+\/[\w.-]+(\/(resolve|blob|tree)\/.*)?\/?$/;

  // Nivel 1: sitios conocidos y cómo son sus páginas de archivo (ruta + query).
  const RULES = [
    { d: ['rapidgator.net', 'rg.to'], p: /^\/file\// },
    { d: ['1fichier.com'], p: /^\/?\?[a-z0-9]{5,}/i },
    { d: ['mega.nz', 'mega.io'], p: /^\/(file|folder)\// },
    { d: ['gofile.io'], p: /^\/d\// },
    { d: ['pixeldrain.com'], p: /^\/(u|l)\// },
    { d: ['mediafire.com'], p: /^\/(file|file_premium|folder|view)\// },
    { d: ['nitroflare.com', 'nitro.download'], p: /^\/view\// },
    { d: ['filefactory.com'], p: /^\/(file|folder)\// },
    { d: ['turbobit.net', 'turb.to', 'turb.cc'], p: /^\/[a-z0-9]+\.html/i },
    { d: ['hitfile.net'], p: /^\/[a-z0-9]{5,}/i },
    { d: ['krakenfiles.com'], p: /^\/view\// },
    { d: ['ddownload.com', 'katfile.com', 'clicknupload.click', 'clicknupload.to', 'send.cm', 'usersdrive.com', 'dropapk.to'],
      p: /^\/[a-z0-9]{8,}/i },
    { d: ['drive.google.com'], p: /^\/(file\/d\/|drive\/folders\/|open\?|uc\?)/ },
    { d: ['dropbox.com'], p: /^\/(s|sh|scl)\// },
    { d: ['youtube.com', 'm.youtube.com'], p: /^\/(watch\?|shorts\/|live\/)/, own: true },
    { d: ['youtu.be'], p: /^\/[\w-]{6,}/, own: true },
    { d: ['vimeo.com'], p: /^\/\d+/, own: true },
    { d: ['instagram.com'], p: /^\/(p|reel|reels|tv)\//, own: true },
    { d: ['tiktok.com'], p: /^\/@[^/]+\/video\//, own: true },
    { d: ['x.com', 'twitter.com'], p: /^\/[^/]+\/status\//, own: true },
    { d: ['reddit.com'], p: /^\/r\/[^/]+\/comments\//, own: true },
    { d: ['soundcloud.com'], p: /^\/[^/]+\/[^/]+/, own: true },
    { d: ['github.com'], p: /^\/[^/]+\/[^/]+\/(releases\/download|archive|raw)\// },
    { d: ['raw.githubusercontent.com'], p: /^\/[^/]+\/[^/]+\/./ },
    // Modelos y datasets de IA (TorBox v9.4, 08-dic-2026). Solo páginas de un modelo o dataset, no listados ni menús.
    { d: ['huggingface.co'], p: HF },
    { d: ['ollama.com', 'ollama.ai'], p: /^\/(library\/[\w.:-]+|(?!(blog|download|search|models|settings|signin|signup|public|pricing|docs|library)\/)[\w.-]+\/[\w.:-]+)\/?$/ },
    { d: ['hub.docker.com', 'docker.io'], p: /^\/(r\/[\w.-]+\/[\w.-]+|_\/[\w.-]+)/ },
    { d: ['kaggle.com'], p: /^\/(datasets|models)\/[\w.-]+\/[\w.-]+/ },
    { d: ['modelscope.cn', 'modelscope.ai'], p: /^\/(models|datasets)\/[\w.-]+\/[\w.-]+/ },
    { d: ['civitai.com', 'civitai.red', 'civitai.green'], p: /^\/models\/\d+/ }
  ];
  // Páginas donde nunca hay archivos (nivel 3).
  const SKIP = /^\/(login|signin|sign-in|log-in|register|signup|sign-up|premium|pricing|prices|plans|faq|help|support|contact|about|terms|tos|privacy|account|upload|dashboard|settings|news|blog)(\/|$|\.)/i;

  const matches = (host, d) => { host = host.toLowerCase(); return host === d || host.endsWith('.' + d); };
  let hosters = [];
  const hosterFor = host => hosters.find(h => h.domains.some(d => matches(host, d)));
  const ruleFor = host => RULES.find(r => r.d.some(d => matches(host, d)));
  const rest = u => u.pathname + u.search;

  // TorBox lo tiene en su lista pero desactivado por ahora (lo guardado antes de la versión 2 no trae el dato).
  const isPaused = h => !!h && h.active === false;

  function isFileURL(u) {
    const h = hosterFor(u.hostname);
    if (!h || isPaused(h)) return false;
    const rule = ruleFor(u.hostname);
    if (rule) return rule.p.test(rest(u));
    // Sin regla propia: solo enlaces que parecen un archivo (extensión conocida o código de archivo).
    // Antes bastaba cualquier ruta y se marcaban perfiles, repos y menús de esos sitios.
    if (SKIP.test(u.pathname)) return false;
    const last = u.pathname.split('/').filter(Boolean).pop() || '';
    return FILE_EXT.test(last) || looksLikeFileId(last);
  }

  // Extensiones de archivo que vale la pena mandar a TorBox.
  const FILE_EXT = /\.(zip|rar|7z|tar|gz|tgz|bz2|xz|zst|iso|img|dmg|ipa|apk|exe|msi|pkg|deb|rpm|appimage|mkv|mp4|m4v|avi|mov|wmv|webm|flv|ts|m2ts|mpg|mpeg|mp3|flac|m4a|m4b|aac|ogg|opus|wav|pdf|epub|mobi|azw3|cbz|cbr|djvu|srt|ass|nzb|gguf|safetensors|ckpt|pth|onnx|part\d+\.rar|r\d\d|\d{3})$/i;
  // Código tipo «x7k2p9q1ab»: 8 o más caracteres, con letras y números, sin guiones (los nombres legibles llevan guiones).
  function looksLikeFileId(seg) {
    const id = seg.replace(/\.html?$/i, '');
    return id.length >= 8 && /[a-z]/i.test(id) && /\d/.test(id) && !/[-.]/.test(id);
  }

  function classify(href) {
    if (!href) return null;
    if (/^magnet:\?/i.test(href)) return { kind: 'magnet', url: href };
    let u;
    try { u = new URL(href, location.href); } catch (e) { return null; }
    if (!/^https?:$/.test(u.protocol)) return null;
    if (/\.torrent$/i.test(u.pathname)) return { kind: 'torrent', url: u.href };
    // Redes sociales y sitios de video (own): sus publicaciones incrustadas o enlazadas en otra página no son
    // algo que esa página ofrezca bajar. Solo cuentan cuando se está en el sitio mismo (botón grande).
    const rule = ruleFor(u.hostname);
    if (rule && rule.own) return null;
    if (u.hostname !== location.hostname && isFileURL(u)) return { kind: 'hoster', url: u.href };
    return null;
  }

  function label(item) {
    if (item.kind === 'magnet') {
      const dn = /[?&]dn=([^&]+)/i.exec(item.url);
      let name = T.magnet;
      if (dn) { try { name = decodeURIComponent(dn[1].replace(/\+/g, ' ')); } catch (e) {} }
      return { title: name, sub: T.magnet };
    }
    const u = new URL(item.url);
    if (item.kind === 'torrent') {
      let name = u.pathname.split('/').pop();
      // Hay sitios que codifican el nombre en otro formato: se muestra tal cual en vez de fallar.
      try { name = decodeURIComponent(name); } catch (e) {}
      return { title: name, sub: T.torrent };
    }
    const h = hosterFor(u.hostname);
    return { title: item.url, sub: h ? h.name : u.hostname };
  }

  // MARK: Enviar a T-Box

  function send(urls) {
    if (!urls.length) return;
    const a = document.createElement('a');
    a.href = 'tbox://add?text=' + encodeURIComponent(urls.join('\n'));
    a.style.display = 'none';
    document.body.appendChild(a);
    a.click();
    a.remove();
  }

  const ICON = '<svg viewBox="0 0 160 160" aria-hidden="true"><polygon points="80,18 138,50 138,114 80,146 22,114 22,50" fill="#05170e" stroke="#7aeba2" stroke-width="7" stroke-linejoin="round"/><path d="M80 82L22 50M80 82l58-32M80 82v64" stroke="#7aeba2" stroke-width="3" stroke-linecap="round" opacity=".7"/><path d="M72 50h16v30h14L80 108 58 80h14z" fill="#d1ffe3" stroke="#d1ffe3" stroke-width="3" stroke-linejoin="round"/></svg>';

  // MARK: Nivel 2: ícono junto a cada enlace compatible

  let items = [];
  function scan() {
    const seen = new Set();
    const found = [];
    document.querySelectorAll('a[href]').forEach(a => {
      const item = classify(a.getAttribute('href'));
      if (!item) return;
      if (!seen.has(item.url)) { seen.add(item.url); found.push(item); }
      if (a.dataset.tbox) return;
      a.dataset.tbox = '1';
      const b = document.createElement('span');
      b.className = 'tbox-badge';
      b.setAttribute('role', 'button');
      b.setAttribute('aria-label', T.badge);
      b.innerHTML = ICON;
      b.addEventListener('click', e => { e.preventDefault(); e.stopPropagation(); send([item.url]); }, true);
      a.insertAdjacentElement('afterend', b);
    });
    items = found;
    updateFab();
    retryIfEmpty();
  }

  // MARK: Botón flotante (niveles 1 y 3)

  const site = location.hostname.replace(/^www\./, '');
  let hiddenSites = [];
  let seenSites = [];
  let fab = null;

  // Detección general (sitios compatibles sin regla propia, incluidos los de adultos):
  // la página tiene un video, se declara como video, o su dirección parece de un archivo.
  const FILE_PATH = /^\/(video|videos|watch|view|v|file|files|d|embed|e|f|movie|movies|clip|clips)\/[^/?#]+/i;
  function looksLikeFilePage() {
    if (document.querySelector('video')) return true;
    const og = document.querySelector('meta[property="og:type"]');
    if (og && /^video/i.test(og.content || '')) return true;
    if (document.querySelector('meta[property="og:video"], meta[property="og:video:url"], meta[name="twitter:player"]')) return true;
    if (FILE_PATH.test(location.pathname) || /[?&]v(iewkey)?=/i.test(location.search)) return true;
    const last = location.pathname.split('/').filter(Boolean).pop() || '';
    return FILE_EXT.test(last) || looksLikeFileId(last);
  }

  // 0 = nada, 1 = página de archivo, 4 = sitio en pausa en TorBox.
  // (El nivel 3, «sitio compatible sin archivo detectado», se quitó en 0.8.1: ofrecía mandar páginas que no eran archivos.)
  function pageLevel() {
    const h = hosterFor(location.hostname);
    if (!h) return 0;
    if (isPaused(h)) return location.pathname.length <= 1 && !location.search ? 0 : 4;
    const rule = ruleFor(location.hostname);
    if (rule) return rule.p.test(rest(location)) ? 1 : 0;
    if (location.pathname.length <= 1 && !location.search) return 0;   // portada
    if (SKIP.test(location.pathname)) return 0;
    return looksLikeFilePage() ? 1 : 0;
  }

  function updateFab() {
    const level = pageLevel();
    const want = !hiddenSites.includes(site) && (level > 0 || items.length >= 2);
    if (!want) { if (fab) { fab.remove(); fab = null; } return; }
    if (!fab) {
      fab = document.createElement('button');
      fab.type = 'button';
      fab.className = 'tbox-fab';
      fab.innerHTML = ICON + '<span class="tbox-fab-label"></span>';
      document.body.appendChild(fab);
      bindFab(fab);
      if (level !== 1 && !seenSites.includes(site)) {
        fab.classList.add('tbox-hint');
        seenSites.push(site);
        B.storage.local.set({ seenSites: seenSites.slice(-500) });
        setTimeout(() => fab && fab.classList.remove('tbox-hint'), 3500);
      }
    }
    // Solo se toca el DOM si algo cambió: el observador de cambios volvería a escanear.
    const text = level === 1 ? T.big : level === 4 ? T.paused : T.small;
    const lab = fab.querySelector('.tbox-fab-label');
    if (lab.textContent !== text) lab.textContent = text;
    if (fab.classList.contains('tbox-small') !== (level !== 1)) fab.classList.toggle('tbox-small', level !== 1);
    if (fab.classList.contains('tbox-off') !== (level === 4)) fab.classList.toggle('tbox-off', level === 4);
    const aria = level === 1 ? T.big : level === 4 ? T.pausedTitle : T.badge;
    if (fab.getAttribute('aria-label') !== aria) fab.setAttribute('aria-label', aria);
  }

  function bindFab(el) {
    let timer = null;
    let longPressed = false;
    const start = () => { longPressed = false; timer = setTimeout(() => { longPressed = true; showMenu(); }, 600); };
    const stop = () => clearTimeout(timer);
    el.addEventListener('touchstart', start, { passive: true });
    el.addEventListener('touchend', stop);
    el.addEventListener('touchmove', stop, { passive: true });
    el.addEventListener('contextmenu', e => { e.preventDefault(); showMenu(); });
    el.addEventListener('click', e => {
      e.preventDefault();
      if (longPressed) { longPressed = false; return; }
      choose();
    });
  }

  function closeOverlays() { document.querySelectorAll('.tbox-backdrop,.tbox-menu,.tbox-sheet').forEach(n => n.remove()); }

  function backdrop() {
    const bd = document.createElement('div');
    bd.className = 'tbox-backdrop';
    bd.addEventListener('click', closeOverlays);
    document.body.appendChild(bd);
  }

  function showMenu() {
    closeOverlays();
    backdrop();
    const m = document.createElement('div');
    m.className = 'tbox-menu';
    const hide = document.createElement('button');
    hide.type = 'button';
    hide.textContent = T.hide;
    hide.addEventListener('click', () => { setHidden(true); closeOverlays(); });
    const cancel = document.createElement('button');
    cancel.type = 'button';
    cancel.textContent = T.cancel;
    cancel.addEventListener('click', closeOverlays);
    m.append(hide, cancel);
    document.body.appendChild(m);
  }

  // Aviso corto, con un solo botón para cerrarlo.
  function showNote(title, text) {
    closeOverlays();
    backdrop();
    const sheet = document.createElement('div');
    sheet.className = 'tbox-sheet';
    const h = document.createElement('h2'); h.textContent = title;
    const p = document.createElement('p'); p.textContent = text;
    const ok = document.createElement('button');
    ok.type = 'button';
    ok.className = 'tbox-send';
    ok.textContent = T.ok;
    ok.addEventListener('click', closeOverlays);
    sheet.append(h, p, ok);
    document.body.appendChild(sheet);
  }

  // Un solo archivo: se manda directo. Varios: lista para elegir.
  function choose() {
    const level = pageLevel();
    // Sitio en pausa en TorBox y nada más que mandar: se explica en vez de mandar algo que va a fallar.
    if (level === 4 && items.length === 0) { showNote(T.pausedTitle, T.pausedNote); return; }
    const options = [];
    if (level > 0 && level !== 4) options.push({ url: location.href, title: T.page, sub: location.hostname, checked: items.length === 0 });
    items.forEach(it => { const l = label(it); options.push({ url: it.url, title: l.title, sub: l.sub, checked: true }); });
    if (options.length === 0) return;
    if (options.length === 1) { send([options[0].url]); return; }
    closeOverlays();
    backdrop();
    const sheet = document.createElement('div');
    sheet.className = 'tbox-sheet';
    const h = document.createElement('h2'); h.textContent = T.pick;
    const p = document.createElement('p'); p.textContent = T.pickNote;
    sheet.append(h, p);
    const boxes = options.map(o => {
      const lab = document.createElement('label');
      const cb = document.createElement('input');
      cb.type = 'checkbox';
      cb.checked = o.checked;
      const txt = document.createElement('span');
      txt.textContent = o.title;
      const small = document.createElement('small');
      small.textContent = o.sub;
      txt.appendChild(small);
      lab.append(cb, txt);
      sheet.appendChild(lab);
      return { cb, url: o.url };
    });
    const go = document.createElement('button');
    go.type = 'button';
    go.className = 'tbox-send';
    const refresh = () => { go.textContent = T.send(boxes.filter(b => b.cb.checked).length); };
    boxes.forEach(b => b.cb.addEventListener('change', refresh));
    refresh();
    go.addEventListener('click', () => { send(boxes.filter(b => b.cb.checked).map(b => b.url)); closeOverlays(); });
    const cancel = document.createElement('button');
    cancel.type = 'button';
    cancel.className = 'tbox-cancel';
    cancel.textContent = T.cancel;
    cancel.addEventListener('click', closeOverlays);
    sheet.append(go, cancel);
    document.body.appendChild(sheet);
  }

  function setHidden(hidden) {
    hiddenSites = hiddenSites.filter(s => s !== site);
    if (hidden) hiddenSites.push(site);
    B.storage.local.set({ hiddenSites });
    updateFab();
  }

  // MARK: Mensajes del botón de extensiones de Safari (popup)

  B.runtime.onMessage.addListener((msg, sender, sendResponse) => {
    if (!msg) return;
    if (msg.type === 'state') {
      const reply = () => {
        const h = hosterFor(location.hostname);
        sendResponse({
          site, compatible: !!h, paused: isPaused(h), hosterName: h ? h.name : null, pageURL: location.href,
          hidden: hiddenSites.includes(site), listOK: hosters.length > 0,
          items: items.map(it => Object.assign({ url: it.url }, label(it)))
        });
      };
      // Lista vacía: se intenta cargarla antes de responder, para que el panel no diga «no está en la lista» por error.
      if (hosters.length) { reply(); return; }
      loadHosters().then(reply);
      return true; // respuesta asíncrona
    } else if (msg.type === 'send') {
      send(msg.urls || []);
      sendResponse(true);
    } else if (msg.type === 'setHidden') {
      setHidden(!!msg.hidden);
      sendResponse(true);
    }
  });

  // MARK: Arranque

  let pending = null;
  const observer = new MutationObserver(() => {
    if (pending) return;
    pending = setTimeout(() => { pending = null; scan(); }, 800);
  });

  // Lista de sitios: primero lo guardado (no depende del background, que Safari suspende), y al
  // background solo si falta o venció, con reintentos. Antes un fallo dejaba la lista vacía hasta recargar.
  const DAY = 24 * 60 * 60 * 1000;
  const RETRY_MS = [0, 1000, 3000];
  let loading = null;
  let lastTry = 0;

  async function askBackground() {
    for (const wait of RETRY_MS) {
      if (wait) await new Promise(r => setTimeout(r, wait));
      lastTry = Date.now();
      try {
        const list = await B.runtime.sendMessage({ type: 'hosters' });
        if (Array.isArray(list) && list.length) return list;
      } catch (e) { /* background dormido o sin red: se reintenta */ }
    }
    return null;
  }

  function loadHosters() {
    if (!loading) {
      loading = askBackground().then(list => {
        loading = null;
        if (list) { hosters = list; scan(); }
      });
    }
    return loading;
  }

  // Si la lista sigue vacía, se vuelve a pedir al cambiar la página (YouTube y otros cambian de video sin recargar).
  function retryIfEmpty() {
    if (!hosters.length && !loading && Date.now() - lastTry > 5000) loadHosters();
  }

  B.storage.local.get(['hosters', 'hostersAt', 'hostersV', 'hiddenSites', 'seenSites']).catch(() => ({})).then(saved => {
    hiddenSites = saved.hiddenSites || [];
    seenSites = saved.seenSites || [];
    // Formato 2 (con el dato de sitio activo); aunque esté vencido sirve mientras llega la nueva.
    if (saved.hostersV === 2 && Array.isArray(saved.hosters)) hosters = saved.hosters;
    scan();
    observer.observe(document.body, { childList: true, subtree: true });
    const fresh = hosters.length && saved.hostersAt && Date.now() - saved.hostersAt < DAY;
    if (!fresh) loadHosters();
  });
})();
