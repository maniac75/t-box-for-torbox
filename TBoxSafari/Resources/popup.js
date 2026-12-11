// Ventana del botón de extensiones de Safari: lo encontrado en la página y el botón por sitio.
const B = typeof browser !== 'undefined' ? browser : chrome;
// Idioma del navegador: español, portugués, francés, alemán o italiano; cualquier otro, inglés.
const LANG = (navigator.language || '').toLowerCase().slice(0, 2);
const TEXTS = {
  es: {
    compatible: n => `Este sitio funciona con T-Box (${n}).`, notCompatible: 'Este sitio no está en la lista de TorBox.',
    noList: 'No pude cargar la lista de sitios de TorBox. Recarga la página para intentarlo de nuevo.',
    paused: n => `TorBox tiene ${n} en pausa por ahora: mandar esta página fallaría.`,
    nothing: 'No encontré magnets, .torrent ni archivos de sitios compatibles en esta página.',
    noAccess: 'Da permiso a la extensión en este sitio para que pueda revisarlo (botón "aA" › Administrar extensiones).',
    page: 'Esta página', send: n => `Mandar a T-Box (${n})`, show: 'Mostrar el botón en este sitio', hide: 'Ocultar el botón en este sitio'
  },
  en: {
    compatible: n => `This site works with T-Box (${n}).`, notCompatible: "This site isn't on TorBox's list.",
    noList: "Couldn't load TorBox's list of sites. Reload the page to try again.",
    paused: n => `TorBox has ${n} paused for now: sending this page would fail.`,
    nothing: 'No magnets, .torrent files or supported-site files found on this page.',
    noAccess: 'Allow the extension on this site so it can check it ("aA" button › Manage Extensions).',
    page: 'This page', send: n => `Send to T-Box (${n})`, show: 'Show the button on this site', hide: 'Hide the button on this site'
  },
  pt: {
    compatible: n => `Este site funciona com o T-Box (${n}).`, notCompatible: 'Este site não está na lista do TorBox.',
    noList: 'Não consegui carregar a lista de sites do TorBox. Recarregue a página para tentar de novo.',
    paused: n => `O TorBox pausou ${n} por enquanto: enviar esta página daria erro.`,
    nothing: 'Não encontrei magnets, arquivos .torrent nem arquivos de sites compatíveis nesta página.',
    noAccess: 'Permita a extensão neste site para que ela possa verificá-lo (botão "aA" › Gerenciar Extensões).',
    page: 'Esta página', send: n => `Enviar para o T-Box (${n})`, show: 'Mostrar o botão neste site', hide: 'Ocultar o botão neste site'
  },
  fr: {
    compatible: n => `Ce site fonctionne avec T-Box (${n}).`, notCompatible: "Ce site n'est pas dans la liste de TorBox.",
    noList: "Impossible de charger la liste des sites de TorBox. Rechargez la page pour réessayer.",
    paused: n => `TorBox a mis ${n} en pause pour le moment : l'envoi de cette page échouerait.`,
    nothing: 'Aucun magnet, fichier .torrent ni fichier de site compatible sur cette page.',
    noAccess: "Autorisez l'extension sur ce site pour qu'elle puisse l'analyser (bouton « aA » › Gérer les extensions).",
    page: 'Cette page', send: n => `Envoyer à T-Box (${n})`, show: 'Afficher le bouton sur ce site', hide: 'Masquer le bouton sur ce site'
  },
  de: {
    compatible: n => `Diese Seite funktioniert mit T-Box (${n}).`, notCompatible: 'Diese Seite steht nicht auf der TorBox-Liste.',
    noList: 'Die TorBox-Liste der Seiten konnte nicht geladen werden. Lade die Seite neu, um es noch einmal zu versuchen.',
    paused: n => `TorBox hat ${n} vorerst pausiert: Das Senden dieser Seite würde fehlschlagen.`,
    nothing: 'Keine Magnet-Links, .torrent-Dateien oder Dateien unterstützter Seiten auf dieser Seite gefunden.',
    noAccess: 'Erlaube die Erweiterung auf dieser Seite, damit sie sie prüfen kann (Taste „aA“ › Erweiterungen verwalten).',
    page: 'Diese Seite', send: n => `An T-Box senden (${n})`, show: 'Taste auf dieser Seite anzeigen', hide: 'Taste auf dieser Seite ausblenden'
  },
  it: {
    compatible: n => `Questo sito funziona con T-Box (${n}).`, notCompatible: "Questo sito non è nell'elenco di TorBox.",
    noList: "Non sono riuscito a caricare l'elenco dei siti di TorBox. Ricarica la pagina per riprovare.",
    paused: n => `TorBox ha messo in pausa ${n} per ora: l'invio di questa pagina non riuscirebbe.`,
    nothing: 'Nessun magnet, file .torrent o file di siti compatibili in questa pagina.',
    noAccess: "Consenti l'estensione su questo sito perché possa controllarlo (pulsante \"aA\" › Gestisci estensioni).",
    page: 'Questa pagina', send: n => `Invia a T-Box (${n})`, show: 'Mostra il pulsante su questo sito', hide: 'Nascondi il pulsante su questo sito'
  }
};
const T = TEXTS[LANG] || TEXTS.en;

const $ = id => document.getElementById(id);

async function main() {
  const [tab] = await B.tabs.query({ active: true, currentWindow: true });
  let state = null;
  try { state = await B.tabs.sendMessage(tab.id, { type: 'state' }); } catch (e) { state = null; }
  if (!state) { $('status').textContent = T.noAccess; return; }

  const status = $('status');
  if (state.paused) {
    status.textContent = T.paused(state.hosterName);
  } else if (state.compatible) {
    status.textContent = T.compatible(state.hosterName);
    status.className = 'status ok';
  } else if (state.listOK === false) {
    // La lista no cargó: no se sabe si el sitio es compatible, así que no se dice que no lo es.
    status.textContent = T.noList;
  } else {
    status.textContent = T.notCompatible;
  }

  const options = [];
  const hasPage = state.compatible && !state.paused;
  if (hasPage) options.push({ url: state.pageURL, title: T.page, sub: state.site });
  state.items.forEach(it => options.push(it));

  const list = $('list');
  if (!options.length) {
    const p = document.createElement('p');
    p.className = 'empty';
    p.textContent = T.nothing;
    list.appendChild(p);
  }
  const boxes = options.map((o, i) => {
    const lab = document.createElement('label');
    const cb = document.createElement('input');
    cb.type = 'checkbox';
    // "Esta página" queda sin marcar cuando además hay enlaces encontrados.
    cb.checked = !hasPage || options.length === 1 || i > 0;
    const txt = document.createElement('span');
    txt.textContent = o.title;
    const small = document.createElement('small');
    small.textContent = o.sub;
    txt.appendChild(small);
    lab.append(cb, txt);
    list.appendChild(lab);
    return { cb, url: o.url };
  });

  const send = $('send');
  const refresh = () => {
    const n = boxes.filter(b => b.cb.checked).length;
    send.textContent = T.send(n);
    send.disabled = n === 0;
  };
  if (boxes.length) {
    send.hidden = false;
    boxes.forEach(b => b.cb.addEventListener('change', refresh));
    refresh();
    send.addEventListener('click', async () => {
      await B.tabs.sendMessage(tab.id, { type: 'send', urls: boxes.filter(b => b.cb.checked).map(b => b.url) });
      window.close();
    });
  }

  if (state.compatible || state.items.length) {
    const toggle = $('toggle');
    toggle.hidden = false;
    let hidden = state.hidden;
    const label = () => { toggle.textContent = hidden ? T.show : T.hide; };
    label();
    toggle.addEventListener('click', async () => {
      hidden = !hidden;
      await B.tabs.sendMessage(tab.id, { type: 'setHidden', hidden });
      label();
    });
  }
}

main();
