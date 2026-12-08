// T-Box: lista de sitios compatibles de TorBox (hosters), guardada un día.
// Es la misma lista pública que usa la app (no necesita API key).
const API = 'https://api.torbox.app/v1/api/webdl/hosters';
const DAY = 24 * 60 * 60 * 1000;
const B = typeof browser !== 'undefined' ? browser : chrome;

async function hosters() {
  const saved = await B.storage.local.get(['hosters', 'hostersAt', 'hostersV']);
  // hostersV: formato de lo guardado. La versión 2 agrega si TorBox tiene el sitio activo.
  if (saved.hosters && saved.hostersV === 2 && saved.hostersAt && Date.now() - saved.hostersAt < DAY) return saved.hosters;
  try {
    // Con límite de espera: si TorBox no responde, se usa lo guardado en vez de quedarse esperando.
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 10000);
    let res;
    try { res = await fetch(API, { signal: ctrl.signal }); } finally { clearTimeout(timer); }
    if (!res.ok) throw new Error('HTTP ' + res.status);
    const json = await res.json();
    const list = (json.data || [])
      .filter(h => Array.isArray(h.domains) && h.domains.length)
      .map(h => ({
        name: String(h.name || ''),
        domains: h.domains.map(d => String(d).toLowerCase()),
        // false = TorBox lo tiene desactivado por ahora: mandar el enlace fallaría.
        active: h.status !== false
      }));
    if (list.length) {
      await B.storage.local.set({ hosters: list, hostersAt: Date.now(), hostersV: 2 });
      return list;
    }
  } catch (e) { /* sin red: se usa lo guardado, aunque sea viejo */ }
  return saved.hosters || [];
}

B.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (msg && msg.type === 'hosters') {
    hosters().then(sendResponse);
    return true; // respuesta asíncrona
  }
});
