// Pruebas de la extensión de Safari (content.js) con casos reales.
// Uso: npm i jsdom (en cualquier carpeta) y luego: NODE_PATH=<esa carpeta>/node_modules node tools/test_safari.mjs
// También corren en GitHub Actions antes de compilar (build.yml).
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const require = createRequire(import.meta.url);
const { JSDOM } = require('jsdom');
const here = path.dirname(fileURLToPath(import.meta.url));
const script = readFileSync(path.join(here, '../TBoxSafari/Resources/content.js'), 'utf8');

// Subconjunto de webdl/hosters de TorBox (dominios reales; «filehost.example» es un sitio sin regla propia).
const HOSTERS = [
  { name: 'GitHub', domains: ['github.com'], active: true },
  { name: 'YouTube', domains: ['youtube.com', 'youtu.be'], active: true },
  { name: 'Instagram', domains: ['instagram.com'], active: true },
  { name: 'Google Drive', domains: ['drive.google.com'], active: true },
  { name: 'Rapidgator', domains: ['rapidgator.net'], active: true },
  { name: 'FileHost', domains: ['filehost.example'], active: true },
  { name: 'Paused', domains: ['paused.example'], active: false },
  { name: 'HuggingFace', domains: ['huggingface.co'], active: true },
  { name: 'Ollama', domains: ['ollama.com', 'ollama.ai'], active: true },
  { name: 'Docker Hub', domains: ['hub.docker.com', 'docker.io'], active: true },
  { name: 'Kaggle', domains: ['kaggle.com'], active: true },
  { name: 'ModelScope', domains: ['modelscope.cn', 'modelscope.ai'], active: true },
  { name: 'CivitAI', domains: ['civitai.com', 'civitai.red', 'civitai.green'], active: true }
];

// opts: sendMessage (respuesta del background), saved (lo guardado en storage.local), wait (ms antes de mirar).
async function page(url, body, opts = {}) {
  const dom = new JSDOM(`<!doctype html><html><head></head><body>${body}</body></html>`, { url, runScripts: 'outside-only' });
  const w = dom.window;
  const listeners = [];
  const calls = { sendMessage: 0 };
  w.browser = {
    runtime: {
      sendMessage: async msg => { calls.sendMessage++; return opts.sendMessage ? opts.sendMessage(msg, calls.sendMessage) : HOSTERS; },
      onMessage: { addListener(f) { listeners.push(f); } }
    },
    storage: { local: { get: async () => Object.assign({}, opts.saved || {}), set: async () => {} } }
  };
  w.eval(script);
  await new Promise(r => setTimeout(r, opts.wait || 30));
  const d = w.document;
  const badged = [...d.querySelectorAll('a[data-tbox]')].map(a => a.getAttribute('href'));
  const fab = d.querySelector('.tbox-fab');
  // Lo que respondería al panel de la extensión (popup).
  const state = () => new Promise(resolve => {
    for (const f of listeners) { if (f({ type: 'state' }, {}, resolve) !== true) return; }
  });
  return { badged, fab: !!fab, big: !!fab && !fab.classList.contains('tbox-small'), w, calls, state };
}

let fails = 0;
function check(name, got, want) {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) fails++;
  console.log(`${ok ? 'ok ' : 'MAL'} ${name}${ok ? '' : `\n    esperado ${JSON.stringify(want)}\n    obtenido ${JSON.stringify(got)}`}`);
}

// 1. maniac75.com (caso del 08-dic): solo la descarga real lleva ícono; sin botón flotante.
let r = await page('https://maniac75.com/', `
  <a href="https://github.com/maniac75/t-box-for-torbox/releases/download/v0.8.0/T-Box-0.8.0.ipa">Download</a>
  <a href="https://github.com/maniac75/t-box-for-torbox">View the code</a>
  <a href="https://github.com/maniac75">GitHub</a>
  <a href="https://github.com/sponsors/maniac75">Sponsors</a>
  <a href="https://github.com/maniac75/stremio-nuvio-wizard/archive/refs/heads/main.zip">zip</a>`);
check('maniac75.com: íconos', r.badged, [
  'https://github.com/maniac75/t-box-for-torbox/releases/download/v0.8.0/T-Box-0.8.0.ipa',
  'https://github.com/maniac75/stremio-nuvio-wizard/archive/refs/heads/main.zip']);
check('maniac75.com: botón flotante con 2 archivos', r.fab, true);

r = await page('https://maniac75.com/', `<a href="https://github.com/maniac75/t-box-for-torbox">code</a><a href="https://github.com/maniac75">me</a>`);
check('sitio con enlaces a GitHub sin archivos: nada', { badged: r.badged, fab: r.fab, big: r.big }, { badged: [], fab: false, big: false });

// Publicaciones de redes incrustadas en un sitio cualquiera: no son descargas de ese sitio.
r = await page('https://blog.example/', `<a href="https://www.instagram.com/p/AAAAAAAAAAA/">1</a><a href="https://www.instagram.com/p/BBBBBBBBBBB/">2</a><a href="https://www.instagram.com/reel/CCCCCCCCCCC/">3</a><a href="https://www.youtube.com/watch?v=aqz-KE-bpKQ">4</a>`);
check('sitio con publicaciones de Instagram y YouTube: nada', { badged: r.badged, fab: r.fab }, { badged: [], fab: false });
r = await page('https://www.instagram.com/p/AAAAAAAAAAA/', '');
check('publicación en Instagram mismo: botón grande', { fab: r.fab, big: r.big }, { fab: true, big: true });

// 2. Páginas de un sitio compatible que no son archivos: ya no se ofrece «esta página».
r = await page('https://github.com/maniac75/t-box-for-torbox', '<p>repo</p>');
check('repo de GitHub: sin botón', r.fab, false);
r = await page('https://filehost.example/user/john-doe', '<p>perfil</p>');
check('perfil en sitio sin regla: sin botón', r.fab, false);
r = await page('https://filehost.example/browse/movies', '<p>lista</p>');
check('listado en sitio sin regla: sin botón', r.fab, false);

// 3. Páginas que sí son archivos.
r = await page('https://filehost.example/x7k2p9q1ab', '<p>archivo</p>');
check('código de archivo en sitio sin regla: botón grande', r.big, true);
r = await page('https://filehost.example/some-movie-name', '<video src="a.mp4"></video>');
check('página con video en sitio sin regla: botón grande', r.big, true);
r = await page('https://github.com/maniac75/t-box-for-torbox/releases/download/v0.8.0/T-Box-0.8.0.ipa', '');
check('descarga de GitHub abierta: botón grande', r.big, true);
r = await page('https://www.youtube.com/watch?v=aqz-KE-bpKQ', '');
check('video de YouTube: botón grande', r.big, true);

// 4. Enlaces en otros sitios.
r = await page('https://blog.example/post', `
  <a href="https://filehost.example/x7k2p9q1ab">código</a>
  <a href="https://filehost.example/files/movie.mkv">mkv</a>
  <a href="https://filehost.example/user/john-doe">perfil</a>
  <a href="https://filehost.example/premium">premium</a>
  <a href="https://rapidgator.net/file/abc123">rg</a>
  <a href="https://rapidgator.net/article/premium">rg menú</a>
  <a href="https://drive.google.com/file/d/1AbC/view">drive</a>
  <a href="https://paused.example/x7k2p9q1ab">pausado</a>
  <a href="magnet:?xt=urn:btih:abc">magnet</a>
  <a href="https://tracker.example/t/file.torrent">torrent</a>`);
check('blog con enlaces variados', r.badged, [
  'https://filehost.example/x7k2p9q1ab', 'https://filehost.example/files/movie.mkv',
  'https://rapidgator.net/file/abc123', 'https://drive.google.com/file/d/1AbC/view',
  'magnet:?xt=urn:btih:abc', 'https://tracker.example/t/file.torrent']);

// 5. Sitio en pausa: sigue el aviso.
r = await page('https://paused.example/x7k2p9q1ab', '');
check('sitio en pausa: botón de aviso', r.fab, true);

// 7. Modelos y datasets de IA (TorBox v9.4): páginas de un modelo sí, listados y menús no.
const bigOn = async url => (await page(url, '')).big;
check('Hugging Face: modelo', await bigOn('https://huggingface.co/Qwen/Qwen3-8B'), true);
check('Hugging Face: dataset', await bigOn('https://huggingface.co/datasets/mozilla-foundation/common_voice_17_0'), true);
check('Hugging Face: archivo de un modelo', await bigOn('https://huggingface.co/Qwen/Qwen3-8B/blob/main/config.json'), true);
check('Hugging Face: portada de una organización', await bigOn('https://huggingface.co/Qwen'), false);
check('Hugging Face: listado de modelos', await bigOn('https://huggingface.co/models'), false);
check('Hugging Face: un Space (no soportado)', await bigOn('https://huggingface.co/spaces/user/demo'), false);
check('Hugging Face: documentación', await bigOn('https://huggingface.co/docs/hub'), false);
check('Ollama: modelo', await bigOn('https://ollama.com/library/qwen3'), true);
check('Ollama: blog', await bigOn('https://ollama.com/blog/new-models'), false);
check('Docker Hub: imagen oficial', await bigOn('https://hub.docker.com/_/ubuntu'), true);
check('Docker Hub: imagen de un usuario', await bigOn('https://hub.docker.com/r/ollama/ollama'), true);
check('Docker Hub: búsqueda', await bigOn('https://hub.docker.com/search?q=redis'), false);
check('Kaggle: dataset', await bigOn('https://www.kaggle.com/datasets/user/some-data'), true);
check('Kaggle: competencias', await bigOn('https://www.kaggle.com/competitions'), false);
check('ModelScope: modelo', await bigOn('https://modelscope.cn/models/Qwen/Qwen3-8B'), true);
check('CivitAI: modelo', await bigOn('https://civitai.com/models/12345/some-model'), true);
check('CivitAI: listado', await bigOn('https://civitai.com/models'), false);

r = await page('https://blog.example/ai', `
  <a href="https://huggingface.co/Qwen/Qwen3-8B">modelo</a>
  <a href="https://huggingface.co/Qwen">org</a>
  <a href="https://huggingface.co/Qwen/Qwen3-8B/resolve/main/model.safetensors">pesos</a>
  <a href="https://filehost.example/files/llama-3-8b.Q4_K_M.gguf">gguf</a>
  <a href="https://ollama.com/library/qwen3">ollama</a>`);
check('blog con enlaces a modelos', r.badged, [
  'https://huggingface.co/Qwen/Qwen3-8B',
  'https://huggingface.co/Qwen/Qwen3-8B/resolve/main/model.safetensors',
  'https://filehost.example/files/llama-3-8b.Q4_K_M.gguf',
  'https://ollama.com/library/qwen3']);

// 6. Carga de la lista de sitios (caso del 08-dic en YouTube: el background no respondió y la lista quedó vacía).
const fail = async () => { throw new Error('background dormido'); };
const YT = 'https://m.youtube.com/watch?v=aqz-KE-bpKQ';

r = await page(YT, '', { sendMessage: (m, n) => n === 1 ? fail() : HOSTERS, wait: 1300 });
check('background falla una vez y luego responde: botón', r.big, true);

r = await page(YT, '', { sendMessage: fail, saved: { hosters: HOSTERS, hostersV: 2, hostersAt: Date.now() - 3 * 86400000 } });
check('background no responde pero hay lista guardada (vencida): botón', r.big, true);

r = await page(YT, '', { saved: { hosters: HOSTERS, hostersV: 2, hostersAt: Date.now() } });
check('lista guardada al día: no se pide al background', r.calls.sendMessage, 0);
check('lista guardada al día: botón', r.big, true);

r = await page(YT, '', { sendMessage: fail, wait: 4300 });
let st = await r.state();
check('sin lista: el panel sabe que no cargó', { listOK: st.listOK, compatible: st.compatible }, { listOK: false, compatible: false });
check('sin lista: sin botón', r.fab, false);

// Sigue sin lista tras los reintentos; después el background vuelve y el usuario pasa a otro video sin recargar.
let up = false;
r = await page('https://m.youtube.com/', '<div id="app"></div>', { sendMessage: () => up ? HOSTERS : fail(), wait: 4300 });
up = true;
await new Promise(res => setTimeout(res, 4500));   // los reintentos se vuelven a hacer pasados 5 s del último
r.w.history.pushState({}, '', '/watch?v=aqz-KE-bpKQ');
r.w.document.getElementById('app').appendChild(r.w.document.createElement('video'));
await new Promise(res => setTimeout(res, 1500));
check('lista vacía se vuelve a pedir al cambiar de video: botón', !!r.w.document.querySelector('.tbox-fab'), true);

// El panel abierto con la lista vacía la pide de nuevo antes de responder.
let ok = false;
r = await page(YT, '', { sendMessage: () => ok ? HOSTERS : fail(), wait: 4300 });
ok = true;
st = await r.state();
check('panel con lista vacía: la vuelve a pedir', { listOK: st.listOK, compatible: st.compatible }, { listOK: true, compatible: true });

// 7. Un .torrent con el nombre mal codificado (Latin-1) no rompe el botón ni el panel: se muestra tal cual.
r = await page('https://blog.example/t', `
  <a href="https://blog.example/files/pel%EDcula.torrent">uno</a>
  <a href="https://blog.example/files/otra%20peli.torrent">dos</a>`);
st = await Promise.race([r.state().catch(() => null), new Promise(res => setTimeout(() => res(null), 500))]);
check('.torrent mal codificado: el panel responde con la lista', st && st.items.map(i => i.title), ['pel%EDcula.torrent', 'otra peli.torrent']);
r.w.addEventListener('error', e => e.preventDefault());
r.w.document.querySelector('.tbox-fab').click();
check('.torrent mal codificado: el botón flotante abre la lista', r.w.document.querySelectorAll('.tbox-sheet input').length, 2);

console.log(fails ? `\n${fails} prueba(s) fallaron` : '\nTodas las pruebas pasaron');
process.exit(fails ? 1 : 0);
