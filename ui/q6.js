// Q6 window. Talks to Q6.ps1 on 127.0.0.1 with the token it was opened with.
'use strict';
const T = new URLSearchParams(location.search).get('t') || sessionStorage.getItem('q6t') || '';
sessionStorage.setItem('q6t', T);
if (location.search) history.replaceState(null, '', location.pathname);

const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
function h(html) { const t = document.createElement('template'); t.innerHTML = html.trim(); return t.content.firstElementChild; }

async function api(path, body) {
  const r = await fetch('/api/' + path, { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Q6-Token': T }, body: JSON.stringify(body || {}) });
  let j = null; try { j = await r.json(); } catch { }
  if (!r.ok) throw new Error((j && j.error) || ('HTTP ' + r.status));
  return j;
}
function toast(msg, bad, ms) { const t = $('#toast'); t.textContent = msg; t.className = 'toast' + (bad ? ' bad' : ''); t.hidden = false; clearTimeout(toast.t); toast.t = setTimeout(() => t.hidden = true, ms || (bad ? 6000 : 3000)); }
async function safe(fn) { try { return await fn(); } catch (e) { toast(e.message, true); } }
function ago(iso) {
  if (!iso) return 'never'; const d = new Date(iso); const s = (Date.now() - d) / 1000;
  if (s < 60) return 'just now'; if (s < 3600) return Math.round(s / 60) + ' min ago'; if (s < 86400) return Math.round(s / 3600) + ' h ago';
  return d.toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' }) + ', ' + d.toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
}
function modal(html, onOk) {
  const m = $('#modal'), c = $('#modalCard'); c.innerHTML = html; m.hidden = false;
  const close = () => { m.hidden = true; c.innerHTML = ''; };
  $$('[data-close]', c).forEach(b => b.onclick = close);
  const ok = $('[data-ok]', c); if (ok) ok.onclick = async () => { if ((await onOk(c)) !== false) close(); };
  const inp = $('input', c); if (inp) { inp.focus(); inp.onkeydown = e => { if (e.key === 'Enter' && ok) ok.click(); }; }
  m.onclick = e => { if (e.target === m) close(); };
}
function confirmBox(title, text, okText, fn) { modal(`<h3>${esc(title)}</h3><p>${text}</p><div class="foot"><button class="btn ghost" data-close>Cancel</button><button class="btn primary" data-ok>${esc(okText)}</button></div>`, fn); }

let S = null;                 // /api/state
let page = 'play';

// --- navigation ---------------------------------------------------------------------------------
$$('.rail button[data-page]').forEach(b => b.onclick = () => go(b.dataset.page));
function go(p) {
  page = p;
  $$('.rail button[data-page]').forEach(b => b.classList.toggle('on', b.dataset.page === p));
  $$('.page').forEach(s => s.classList.toggle('on', s.id === 'page-' + p));
  ({ play: renderPlay, mods: loadMods, settings: loadSettings, saves: loadSaves, backups: loadBackups, tools: loadTools, q6: renderQ6 })[p]?.();
  $('main').scrollTop = 0;
}

// --- state --------------------------------------------------------------------------------------
async function refresh() {
  S = await api('state');
  document.body.dataset.build = S.build;
  $('#q6ver').innerHTML = 'v' + esc(S.version);
  const ub = $('#updBadge'); ub.hidden = !S.updates; ub.textContent = S.updates || '';
  $$('.bname').forEach(e => e.textContent = S.builds[S.build].long);
  if (!S.setupDone) showSetup(); else $('#setup').hidden = true;
  if (S.job && S.job.state === 'running') watchJob();
  if (page === 'play') renderPlay();
  return S;
}

// --- PLAY ---------------------------------------------------------------------------------------
function renderPlay() {
  if (!S) return;
  const b = S.build, bi = S.builds[b];
  $('#heroBuildLong').textContent = bi.long;
  const box = $('#buildCards'); box.innerHTML = '';
  for (const k of Object.keys(S.builds)) {
    const x = S.builds[k];
    const c = h(`<div class="bcard ${k === b ? 'on' : ''}" data-b="${k}" role="button" tabindex="0">
      <div class="bc-top"><div class="mark">${esc(x.mark || x.name[0])}</div>
        <div><div class="bc-name">${esc(x.long)}</div><div class="bc-ver">${x.installed ? esc(x.version || 'installed') : 'Not installed'}</div></div>
        <div class="bc-state">${k === b ? 'Active' : x.installed ? 'Switch' : 'Get it'}</div></div>
      <p>${esc(x.blurb)}</p></div>`);
    c.onclick = () => pickBuild(k);
    box.appendChild(c);
  }
  const chips = $('#chips'); chips.innerHTML = '';
  const add = (html, cls, fn) => { const c = h(`<span class="chip ${cls || ''}">${html}</span>`); if (fn) { c.classList.add('link'); c.onclick = fn; } chips.appendChild(c); return c; };
  const PT = S.playtime || {};
  if (PT.total) { const c = add(`Played <b>${hrs(PT.total)}</b>`); c.title = Object.keys(S.builds).map(k => `${S.builds[k].long} ${hrs(PT[k])}`).join(' · ') + (PT.ignition ? ` (includes ${hrs(PT.ignition)} from Ignition)` : ''); }
  if (bi.installed) add(`<span class="dot"></span>${esc(bi.long)} <b>${esc(bi.version || '')}</b>`);
  if (S.updates) add(`<span class="dot"></span><b>${S.updates}</b> update${S.updates > 1 ? 's' : ''} ready`, 'warn', () => go('mods'));
  else add(`Checked <b>${ago(S.checked)}</b>`, '', () => go('mods'));
  add(`Saves: <b>${esc(S.saveProfile)}</b>`, '', () => go('saves'));
  if (!S.gameDir) add(`<span class="dot"></span><b>Find the game</b>`, 'warn', askGameDir);
  if (S.lastPlay) add(`Last played <b>${ago(S.lastPlay)}</b>`);
  const us = $('#updStrip'); us.hidden = !(bi.installed && S.updates);
  if (!us.hidden) {
    $('#updTxt').textContent = `${S.updates} update${S.updates > 1 ? 's' : ''} available`;
    $('#updSub').textContent = S.running ? `for ${bi.long}: install after you close the game` : `for ${bi.long}`;
    $('#updGo').disabled = !!S.running;
    $('#updGo').onclick = () => safe(() => startJob('autoupdate'));
    $('#updSee').onclick = () => go('mods');
  }
  const pb = $('#playBtn'), pt = $('#playTxt');
  pb.classList.toggle('running', !!S.running);
  if (!bi.installed) { pt.textContent = 'Install ' + bi.name; pb.disabled = false; }
  else if (S.running) { pt.textContent = 'Playing'; pb.disabled = true; }
  else { pt.textContent = S.gameDir ? 'Play' : 'Find the game'; pb.disabled = false; }
  $('#heroSub').textContent = S.running ? 'The game is running. Have fun.' : !bi.installed ? `${bi.long} isn't installed yet. Q6 can get it and bring your mods along.` : 'Pick a build, check your mods, and play.';
  renderProgress(S.progress);
  renderLoadout();
}
async function renderLoadout() {
  const lo = $('#loadout'), g = $('#loGrid');
  if (!S.builds[S.build].installed) { lo.hidden = true; return; }
  if (!mods || mods.build !== S.build) { try { mods = await api('mods'); pending = {}; } catch { lo.hidden = true; return; } }
  lo.hidden = false; g.innerHTML = '';
  for (const r of mods.rows.filter(r => r.installed)) {
    const [c1, c2] = tileColors[r.kind] || ['#888', '#555'];
    const st = !r.enabled ? 'Off' : r.update ? `<span class="upd">${esc(r.newest)} is out</span>` : esc(r.version || 'on');
    const c = h(`<div class="lo ${r.enabled ? '' : 'off'}" title="${esc(r.desc)}"><div class="tile" style="background:linear-gradient(135deg,${c1},${c2})">${esc(r.title[0])}</div><div class="lo-t"><b>${esc(r.title)}</b><span>${st}</span></div></div>`);
    c.onclick = () => go('mods'); g.appendChild(c);
  }
  $('#loMods').onclick = () => go('mods');
}
function renderProgress(p) {
  const bb = $('#buildbar');
  if (!p || p.ended || p.what === 'game' || (!p.total && p.what !== 'check')) { bb.hidden = true; return; }
  bb.hidden = false;
  const pct = p.total ? Math.min(100, 100 * p.done / p.total) : 0;
  $('#bbWhat').textContent = p.what === 'check' ? 'Checking shaders ...' : 'Building shaders before the game starts';
  $('#bbNum').textContent = p.total ? `${p.done.toLocaleString()} / ${p.total.toLocaleString()}${p.left ? ' · ' + Math.ceil(p.left / 60) + ' min left' : ''}` : '';
  $('.bar', bb).classList.toggle('indet', !p.total);
  $('#bbFill').style.width = pct + '%';
}
$('#playBtn').onclick = () => safe(async () => {
  const bi = S.builds[S.build];
  if (!bi.installed) return installBuild(S.build);
  if (!S.gameDir) return askGameDir();
  if (S.autoUpdate && S.updates) {
    modal(`<h3>Updates are ready</h3><p>${S.updates} update${S.updates > 1 ? 's are' : ' is'} ready for ${esc(bi.long)}. Install ${S.updates > 1 ? 'them' : 'it'} first?</p><div class="foot"><button class="btn ghost" data-close>Cancel</button><button class="btn ghost" id="updSkip">Skip, play now</button><button class="btn primary" data-ok>Update, then play</button></div>`,
      async () => { await startJob('autoupdate', {}, { then: 'play' }); });
    $('#updSkip').onclick = () => { $('#modal').hidden = true; $('#modalCard').innerHTML = ''; safe(playNow); };
    return;
  }
  await playNow();
});
async function playNow() {
  const bi = S.builds[S.build];
  const pr = await api('play');
  if (pr && pr.note) toast(pr.note, false, 15000); else toast('Starting ' + bi.long + ' ...'); setTimeout(refresh, 2500);
}
async function pickBuild(k) {
  if (k === S.build) return;
  await safe(async () => { await api('build', { build: k }); await refresh(); toast('Switched to ' + S.builds[k].long); if (!S.builds[k].installed) installBuild(k); });
}
function askGameDir() {
  modal(`<h3>Where is the game?</h3><p>Q6 couldn't find game_scarlett_master.exe. Pick the game's folder, or find the exe itself.</p>
    <div class="pathrow"><input type="text" id="agPath" value="${esc(S.suggestedGameDir || '')}" spellcheck="false"><button class="btn" id="agPick">Browse</button><button class="btn" id="agExe">Find the exe</button></div>
    <div class="foot"><button class="btn ghost" data-close>Cancel</button><button class="btn primary" data-ok>Use it</button></div>`,
    async c => { try { await api('gamedir', { path: $('#agPath', c).value.trim() }); await refresh(); toast('Game found'); } catch (e) { toast(e.message, true); return false; } });
  $('#agPick').onclick = () => safe(async () => { const r = await api('pickfolder', { title: 'Pick the game folder' }); if (r.path) $('#agPath').value = r.path; });
  $('#agExe').onclick = () => safe(async () => { const r = await api('pickexe', {}); if (r.path) $('#agPath').value = r.path; });
}
function installBuild(k) {
  const others = Object.keys(S.builds).filter(o => o !== k && S.builds[o].installed);
  const pref = others.includes(S.build) ? S.build : others[0];
  const hasOther = others.length > 0;
  const nv = S.builds[k].nvidiaOnly ? '<p class="muted">For NVIDIA graphics cards only (RTX recommended). Q6 also downloads NVIDIA\'s DLSS and Streamline files it needs, checked against their known fingerprints.</p>' : '';
  modal(`<h3>Install ${esc(S.builds[k].long)}</h3><p>Q6 downloads the newest release into <code>${esc(S.paths.Builds)}\\${k}</code>, then the graphics runtimes it needs. Your saves, keys and shared settings come along.</p>${nv}
    ${hasOther ? `<div class="ticks"><label><input type="checkbox" class="check" id="cpMods" checked> Bring my mods and their settings from <select id="cpFrom">${others.map(o => `<option value="${o}" ${o === pref ? 'selected' : ''}>${esc(S.builds[o].long)}</option>`).join('')}</select></label></div>` : ''}
    <div class="foot"><button class="btn ghost" data-close>Not now</button><button class="btn primary" data-ok>Install</button></div>`,
    async c => { await startJob('installbuild', { build: k, copyMods: hasOther && $('#cpMods', c).checked, from: hasOther ? $('#cpFrom', c).value : null }); });
}

// --- jobs ---------------------------------------------------------------------------------------
let jobTimer = null, jobAfter = null, jobShown = null;
async function startJob(path, body, after) {
  const r = await api(path, body);
  jobAfter = after || null; jobShown = r.id;
  $('#job').hidden = false; $('#job').classList.remove('fail');
  $('#jobNotes').innerHTML = ''; $('#jobBtns').innerHTML = '';
  watchJob();
  return r;
}
function watchJob() { if (!jobTimer) { jobTimer = setInterval(pollJob, 700); pollJob(); } }
async function pollJob() {
  let r; try { r = await api('job'); } catch { return; }
  const j = r.job; renderProgress(r.progress);
  if (!j) { clearInterval(jobTimer); jobTimer = null; return; }
  if (j.id !== jobShown && j.state !== 'running') { clearInterval(jobTimer); jobTimer = null; return; }
  jobShown = j.id;
  const box = $('#job'); box.hidden = false;
  $('#jobTitle').textContent = j.title;
  $('#jobStep').textContent = j.state === 'failed' ? (j.error || 'Failed') : j.step || '';
  const bar = $('.bar', box); bar.classList.toggle('indet', j.state === 'running' && (j.pct == null || j.pct === 0));
  $('#jobFill').style.width = (j.pct || 0) + '%';
  $('#jobLog').textContent = (j.log || []).join('\n');
  const btns = $('#jobBtns');
  if (j.state === 'running') {
    if (j.type === 'warmup' && !$('#jobCancel')) btns.innerHTML = '<button class="btn small ghost" id="jobCancel">Stop</button>';
    const jc = $('#jobCancel'); if (jc) jc.onclick = () => api('cancel');
    return;
  }
  clearInterval(jobTimer); jobTimer = null;
  box.classList.toggle('fail', j.state === 'failed');
  $('#jobNotes').innerHTML = (j.notes || []).map(n => `<div>${esc(n)}</div>`).join('');
  btns.innerHTML = '';
  if (j.result === 'restart') { btns.innerHTML = '<button class="btn small primary" id="jobRestart">Restart Q6</button>'; $('#jobRestart').onclick = async () => { await api('restart'); setTimeout(() => location.reload(), 3500); }; }
  if (j.state === 'done' && !(j.notes || []).length && j.result !== 'restart') setTimeout(() => { if (jobShown === j.id) box.hidden = true; }, 2500);
  const after = jobAfter; jobAfter = null;
  await refresh();
  if (j.state === 'done' && after && after.then === 'play') { const pr = await safe(() => api('play')); if (pr && pr.note) toast(pr.note, false, 15000); else toast('Starting ...'); }
  if (page !== 'play') go(page);
}
$('#jobClose').onclick = () => $('#job').hidden = true;

// --- MODS ---------------------------------------------------------------------------------------
let mods = null, pending = {};
const tileColors = { 'Game build': ['var(--a1)', 'var(--a2)'], 'Mod loader': ['#9d7bff', '#5b7cff'], Trainer: ['#ff8a3d', '#ffc24b'], Audio: ['#ff3d8b', '#b14dff'], World: ['#3ee6a8', '#20b8e8'], Progress: ['#ffc24b', '#ff8a3d'], Multiplayer: ['#20d8e8', '#5b7cff'], Emotes: ['#ff5d9e', '#ff8a3d'], Phone: ['#3ee6a8', '#ffc24b'] };
async function loadMods() {
  await safe(async () => { mods = await api('mods'); pending = {}; renderMods(); });
}
function renderMods() {
  const list = $('#modList'); list.innerHTML = '';
  $('#checkedAt').textContent = S.checked ? 'Last checked ' + ago(S.checked) + '.' : 'Not checked yet: press "Check for updates" to list every version.';
  const updates = mods.rows.filter(r => r.update && r.enabled);
  const ua = $('#updAllBtn'); ua.hidden = !updates.length; ua.textContent = `Update all (${updates.length})`;
  if (!mods.installed) list.appendChild(h(`<div class="card empty"><h3>${esc(S.builds[mods.build].long)} isn't installed</h3><p>Install it from the Play page; its mods show here then.</p></div>`));
  for (const r of mods.rows) {
    const [c1, c2] = tileColors[r.kind] || ['#888', '#555'];
    const opts = [];
    if (!r.installed) opts.push(`<option value="">Not installed</option>`);
    else if (!r.versions.some(v => v.marks.includes('installed'))) opts.push(`<option value="">Keep ${esc(r.version || 'installed')}</option>`);
    for (const v of r.versions) {
      const inst = v.marks.includes('installed');
      const verb = !r.installed ? 'Install' : inst ? 'Keep' : v.marks.includes('newest') ? 'Update to' : 'Switch to';
      opts.push(`<option value="${inst ? '' : esc(v.tag)}" ${inst ? 'selected' : ''}>${verb} ${esc(v.tag)}${v.marks.filter(m => m !== 'installed' || !inst).length ? ' (' + v.marks.join(', ') + ')' : inst ? ' (installed)' : ''}</option>`);
    }
    if (!r.versions.length && r.installed) opts.length = 0, opts.push(`<option value="">${esc(r.version || 'Installed')}</option>`);
    const el = h(`<div class="mod ${r.core ? 'core' : ''} ${r.enabled ? '' : 'off'}" data-k="${r.key}">
      <div class="tile" style="background:linear-gradient(135deg,${c1},${c2})">${esc(r.title[0])}</div>
      <div>
        <div class="m-head"><span class="m-name">${esc(r.title)}</span><span class="tag ${r.custom ? 'added' : ''}">${r.custom ? 'Added from GitHub' : esc(r.kind)}</span>
          ${r.installed ? `<span class="tag">${esc(r.version || 'installed')}</span>` : '<span class="tag">not installed</span>'}
          ${r.update ? `<span class="tag upd">${esc(r.newest)} is out</span>` : ''}
          ${typeof r.experimental === 'string' && r.experimental ? `<span class="tag exp" title="An experimental (pre-release) version. It isn't counted as an update: pick it in the version list to try it.">experimental ${esc(r.experimental)} available</span>` : ''}
          ${r.hold ? `<span class="tag hold">held at ${esc(r.hold)}</span>` : ''}
          ${r.error ? `<span class="tag err" title="${esc(r.error)}">couldn't check</span>` : ''}</div>
        <p class="m-desc">${esc(r.desc)}</p>
        ${r.patches.length ? `<details class="m-patches"><summary>${r.patches.length} Q6 compatibility patch${r.patches.length > 1 ? 'es' : ''} applied</summary><ul>${r.patches.map(p => `<li>${esc(p)}</li>`).join('')}</ul></details>` : ''}
        ${r.key === 'emotes' && r.installed ? `<div class="m-extra"><button class="switch ${r.extra.poseOn ? 'on' : ''}" data-pose></button><span>${r.extra.poseOn ? 'Emote animations on (Kerosene body shape off)' : 'Kerosene body shape on (emotes are built-in dances)'}</span></div>` : ''}
      </div>
      <div class="m-side">
        <div class="m-ctrl"><select data-ver ${r.versions.length ? '' : 'disabled'}>${opts.join('')}</select>
          ${r.core || !r.installed ? '<span class="sw-slot"></span>' : `<button class="switch ${r.enabled ? 'on' : ''}" data-en title="${r.enabled ? 'On: loads with the game' : 'Off: left out of the game'}" ${r.installed ? '' : 'disabled'}></button>`}</div>
        <div class="m-opts">
          <label title="Stay on the installed version: no updates offered"><input type="checkbox" class="check" data-hold ${r.hold ? 'checked' : ''} ${r.installed ? '' : 'disabled'}> Hold</label>
          ${r.update || r.skip ? `<label title="Don't offer ${esc(r.newest)} again; a newer one still shows"><input type="checkbox" class="check" data-skip ${r.skip && r.skip === r.newest ? 'checked' : ''}> Skip ${esc(r.newest)}</label>` : ''}
          <a class="muted" href="#" data-repo style="font-size:12px">GitHub</a>
          ${!r.core && (r.installed || r.custom) ? '<a class="muted rm" href="#" data-rm style="font-size:12px">Remove</a>' : ''}
        </div>
      </div></div>`);
    $('[data-ver]', el).onchange = e => { const v = e.target.value; if (v) pending[r.key] = v; else delete pending[r.key]; renderPending(); };
    const en = $('[data-en]', el); if (en) en.onclick = () => safe(async () => { const m = await api('mod/enable', { part: r.key, on: !r.enabled }); mods.rows = m.rows; renderMods(); toast(`${r.title} ${!r.enabled ? 'on' : 'off'}`); });
    const po = $('[data-pose]', el); if (po) po.onclick = () => safe(async () => { const m = await api('mod/pose', { on: !r.extra.poseOn }); mods.rows = m.rows; renderMods(); });
    $('[data-hold]', el).onchange = e => safe(async () => {
      const inst = r.versions.find(v => v.marks.includes('installed')); const tag = e.target.checked ? (pending[r.key] || (inst && inst.tag) || r.version) : '';
      const m = await api('mod/hold', { part: r.key, tag }); mods.rows = m.rows; renderMods(); refresh();
    });
    const sk = $('[data-skip]', el); if (sk) sk.onchange = e => safe(async () => { const m = await api('mod/skip', { part: r.key, tag: e.target.checked ? r.newest : '' }); mods.rows = m.rows; renderMods(); refresh(); });
    $('[data-repo]', el).onclick = e => { e.preventDefault(); api('open', { what: 'url', url: 'https://github.com/' + r.repo + '/releases' }); };
    const rm = $('[data-rm]', el); if (rm) rm.onclick = e => { e.preventDefault(); removeMod(r); };
    if (pending[r.key]) $('[data-ver]', el).value = pending[r.key];
    list.appendChild(el);
  }
  renderPending();
}
function removeMod(r) {
  const inst = Object.keys(S.builds).filter(o => o !== S.build && S.builds[o].installed).map(o => S.builds[o].long);
  const other = inst.length ? inst.join(' and ') : 'any other build';
  const warn = r.key === 'vise' ? ' Most mods need VISE: Custom Radio, VI Emotes and Kerosene stop loading without it.' : '';
  confirmBox(`Remove ${r.title}?`, `Takes ${esc(r.title)} out of <b>${esc(S.builds[S.build].long)}</b> (${esc(other)} keep${inst.length === 1 ? 's' : ''} its copy). Its files, settings included, go to the Backups page, so you can bring it back.${warn}`, 'Remove', () => safe(() => startJob('mod/remove', { part: r.key })));
}
$('#addModBtn').onclick = () => safe(async () => {
  const t = (await api('mod/targets')).targets;
  modal(`<h3>Add a mod from GitHub</h3><p>Paste the mod's GitHub page. Q6 installs its newest release into <b>${esc(S.builds[S.build].long)}</b> and offers its updates like any other mod.</p>
    <label class="fl">GitHub link</label><input type="text" id="amUrl" placeholder="https://github.com/owner/mod-name" spellcheck="false">
    <label class="fl">Name <span class="muted">(optional)</span></label><input type="text" id="amName" placeholder="From the repo's name">
    <label class="fl">Where it goes</label><select id="amWhere">${Object.entries(t).map(([k, v]) => `<option value="${k}">${esc(v)}</option>`).join('')}</select>
    <details class="fl-adv"><summary>Which release file (advanced)</summary><input type="text" id="amAsset" placeholder="Picked for you: a .zip, else the .asi or .dll" spellcheck="false"><div class="muted" style="font-size:12px;margin-top:4px">A pattern for the file name, for example ^MyMod-[\d.]+\.zip$</div></details>
    <div class="foot"><button class="btn ghost" data-close>Cancel</button><button class="btn primary" data-ok>Add and install</button></div>`,
    async c => {
      const url = $('#amUrl', c).value.trim();
      if (!/github\.com\/[\w.-]+\/[\w.-]+|^[\w.-]+\/[\w.-]+$/.test(url)) { toast('Paste a GitHub link, like https://github.com/owner/mod-name', true); return false; }
      await safe(() => startJob('mod/add', { url, title: $('#amName', c).value.trim(), target: $('#amWhere', c).value, asset: $('#amAsset', c).value.trim() }));
    });
});
function renderPending() {
  const n = Object.keys(pending).length; const p = $('#pending'); p.hidden = !n;
  $('#pendingTxt').textContent = n ? `${n} version change${n > 1 ? 's' : ''} picked` : '';
}
$('#pendingReset').onclick = () => { pending = {}; renderMods(); };
$('#pendingApply').onclick = () => safe(async () => { const changes = Object.entries(pending).map(([part, tag]) => ({ part, tag })); pending = {}; renderPending(); await startJob('apply', { changes }); });
$('#checkBtn').onclick = () => safe(() => startJob('check'));
$('#updAllBtn').onclick = () => safe(() => startJob('autoupdate'));
$('#undoBtn').onclick = () => confirmBox('Undo the last update?', 'Puts back the files the last update or version switch replaced, and removes what it added.', 'Undo', () => safe(() => startJob('undo')));

// --- SETTINGS -----------------------------------------------------------------------------------
let setScope = 'launch', setData = null, setTab = null;
$$('#setScope button').forEach(b => b.onclick = () => { setScope = b.dataset.scope; $$('#setScope button').forEach(x => x.classList.toggle('on', x === b)); setTab = null; loadSettings(); });
$('#setSearch').oninput = () => renderSettings();
let nativeAt = 0;
$('#setNative').onclick = () => safe(async () => { await api('native/open', { build: S.build }); nativeAt = Date.now(); toast('Opening ' + S.builds[S.build].long + '\'s own launcher. Changes made there show here when you come back.', false, 6000); });
// back from a build's own launcher (or any other window): its changes are read again
window.addEventListener('focus', () => { const pg = $('#page-settings'); if (nativeAt && Date.now() - nativeAt < 7200000 && pg && pg.classList.contains('on')) loadSettings(); });
async function loadSettings() {
  await safe(async () => {
    setData = setScope === 'launch' ? await api('settings') : await api('game');
    if (setScope === 'game') setData.values = Object.fromEntries(setData.groups.flatMap(g => g.items.map(i => [i.key, i.value])));
    renderSettings();
  });
}
function renderSettings() {
  const d = setData; if (!d) return;
  const bl = S.builds[S.build].long;
  $('#setSub').innerHTML = setScope === 'launch'
    ? `How <b>${esc(bl)}</b> starts. ${d.missing ? '' : 'Saved as you change them, used at the next Play.'} Your keys, saves and in-game settings are the same in every build.`
    : `The game's own graphics settings (the F10 menu's), shared by every build.${d.exists ? '' : ' The game hasn\'t made its settings file yet: these are the defaults.'}`;
  const tabs = $('#setTabs'), list = $('#setList'); tabs.innerHTML = ''; list.innerHTML = '';
  $('#setNative').hidden = S.build === 'bogdy';
  // the two builds keep their shared settings in step on every change: no match button
  if (d.missing) { list.appendChild(h(`<div class="card empty"><h3>${esc(bl)} isn't installed</h3><p>Its settings are read from the build itself, so they show once it's installed.</p></div>`)); return; }
  if (d.notice) list.appendChild(h(`<div class="card empty"><h3>${S.build === 'bogdy' ? 'Something is missing' : 'Settings move to a new file'}</h3><p>${esc(d.notice)}</p></div>`));
  const pages = [...new Set(d.groups.map(g => g.page))];
  if (!setTab || !pages.includes(setTab)) setTab = pages[0];
  const q = $('#setSearch').value.trim().toLowerCase();
  if (!q) for (const p of pages) { const b = h(`<button class="${p === setTab ? 'on' : ''}">${esc(p)}</button>`); b.onclick = () => { setTab = p; renderSettings(); }; tabs.appendChild(b); }
  let shown = 0;
  for (const g of d.groups) {
    if (!q && g.page !== setTab) continue;
    const items = g.items.filter(i => (!q || (i.label + ' ' + i.hint + ' ' + i.key).toLowerCase().includes(q)) && shownNow(d, i));
    if (!items.length) continue;
    const grp = h(`<div class="setgroup"><h3>${esc(q ? g.page + ' · ' + g.title : g.title)}</h3><div class="card"></div></div>`);
    const card = $('.card', grp);
    for (const i of items) {
      shown++;
      const val = d.values[i.key] ?? i.default; const lock = d.locks && d.locks[i.key];
      const row = h(`<div class="srow ${i.type === 'text' || i.type === 'line' ? 'wide' : ''}"><div>
        <div class="s-label">${esc(i.label)} ${val !== i.default && i.type !== 'text' && i.type !== 'line' ? '<span class="changed" title="Changed from the default"></span>' : ''}
          ${i.effect ? `<span class="eff ${i.effect}">${i.effect === 'live' ? 'live' : 'next start'}</span>` : ''} ${(d.shared || []).includes(i.key) ? `<span class="eff shared" title="Changing it here changes it in the other builds too">shared with ${Object.keys(S.builds).filter(o => o !== S.build).map(o => S.builds[o].name).join(' and ')}</span>` : ''} ${lock ? `<span class="lock">${esc(lock)}</span>` : ''}</div>
        ${i.hint ? `<div class="s-hint">${esc(i.hint)}</div>` : ''}</div><div class="s-ctl"></div></div>`);
      row.title = i.key;   // the option's own name, for anyone who wants it, without cluttering the page
      const ctl = $('.s-ctl', row);
      if (i.type === 'line') {
        const inp = h(`<input type="text" spellcheck="false">`); inp.value = val || ''; if (i.default) inp.placeholder = i.default;
        inp.onchange = () => save(i.key, inp.value.trim() || i.default || ''); ctl.appendChild(inp);
      } else if (i.type === 'text') {
        const ta = h(`<textarea spellcheck="false" placeholder="LARP_EXAMPLE=1"></textarea>`); ta.value = val || '';
        ta.onchange = () => save(i.key, ta.value); ctl.appendChild(ta);
      } else {
        const sel = document.createElement('select');
        let ch = i.choices.slice(); if (!ch.some(c => c.value === val)) ch.push({ label: 'Custom: ' + val, value: val });
        if (i.scales) { const o = outputSize(d); if (o) ch = ch.map(c => { const f = i.scales[c.value]; if (!f) return c; const w = Math.round(o[0] * f / 16) * 16, hh = Math.round(o[1] * f / 16) * 16; return { ...c, label: `${c.label} · ${w} x ${hh} (${Math.round(f * 100)}%)` }; }); }
        for (const c of ch) { const o = document.createElement('option'); o.value = c.value; o.textContent = c.label + (c.value === i.default && !/default/i.test(c.label) ? '  (default)' : ''); sel.appendChild(o); }
        sel.value = val; if (lock) sel.disabled = true;
        sel.onchange = () => save(i.key, sel.value, row, i);
        ctl.appendChild(sel);
      }
      card.appendChild(row);
    }
    list.appendChild(grp);
  }
  if (!shown) list.appendChild(h(`<div class="card empty"><p>No setting matches "${esc(q)}".</p></div>`));
}
// an option shown only with another's value (the upscaler's quality only with an upscaler on)
function shownNow(d, i) { if (!i.showIf) return true; const v = d.values[i.showIf.key] ?? 'default'; return i.showIf.in.includes(v); }
// the output size the render sizes are worked out from: the chosen resolution, else the screen's
function outputSize(d) { const r = d.values['game:resolution'] ?? d.values.resolution; const m = /^(\d+)x(\d+)$/.exec(r || '') || /^(\d+)x(\d+)$/.exec(d.monitor || ''); return m ? [+m[1], +m[2]] : null; }
async function save(key, value, row, item) {
  await safe(async () => {
    const r = await api(setScope === 'launch' ? 'settings/set' : 'game/set', { key, value });
    setData.values[key] = value;
    if (r && r.note) { const st = $('#setList').parentElement.scrollTop; await loadSettings(); $('#setList').parentElement.scrollTop = st; toast(r.note); return; }
    if (key === 'game:resolution' || setData.groups.some(g => g.items.some(i => i.showIf && i.showIf.key === key))) { const y = window.scrollY, sc = $('#setList').parentElement.scrollTop; renderSettings(); $('#setList').parentElement.scrollTop = sc; window.scrollTo(0, y); }
    if (row && item) { const lab = $('.s-label', row); const dot = $('.changed', lab); if (value !== item.default && !dot) lab.insertAdjacentHTML('beforeend', '<span class="changed"></span>'); if (value === item.default && dot) dot.remove(); }
    toast('Saved');
  });
}

// --- SAVES --------------------------------------------------------------------------------------
let saves = null, selProf = null;
async function loadSaves() { await safe(async () => { saves = await api('saves'); if (!selProf || !saves.profiles.some(p => p.name === selProf)) selProf = saves.active; renderSaves(); }); }
const profLabel = p => p.nickname || p.name;
function renderSaves() {
  const pl = $('#profiles'); pl.innerHTML = '';
  for (const p of saves.profiles) {
    const story = p.slots.filter(s => s.kind === 'story'); const last = p.slots.filter(s => s.kind === 'story' || s.kind === 'sixm').map(s => s.when).sort().pop();
    const b = h(`<button class="prof ${p.name === selProf ? 'sel' : ''}"><div class="p-name">${esc(profLabel(p))} ${p.active ? '<span class="tag upd">in use</span>' : ''}</div>
      ${p.nickname ? `<div class="p-real">${esc(p.name)}</div>` : ''}
      <div class="p-meta">${story.length} story save${story.length === 1 ? '' : 's'}${p.slots.some(s => s.kind === 'sixm') ? ' · SixM' : ''} · ${last ? ago(last) : 'empty'}</div></button>`);
    b.onclick = () => { selProf = p.name; renderSaves(); };
    pl.appendChild(b);
  }
  const p = saves.profiles.find(x => x.name === selProf) || saves.profiles[0];
  const box = $('#slots'); box.innerHTML = '';
  if (!p) return;
  const grp = (title, sub, list) => {
    if (!list.length) return '';
    return `<h3>${title}</h3><div class="muted" style="font-size:13px">${sub}</div><div class="slotgrid">${list.map(s => `<div class="slot ${s.label === 'Autosave' ? 'auto' : ''} ${s.kind === 'sixm' ? 'sixm' : ''}">
      <div class="sl-name"><span class="ico">${s.label === 'Autosave' ? 'A' : s.kind === 'sixm' ? 'M' : s.kind === 'story' ? esc(s.label.replace(/\D/g, '')) : '·'}</span>${esc(s.label)}</div>
      <div class="sl-when">${ago(s.when)}${s.writes ? ' · saved ' + s.writes + '×' : ''}</div></div>`).join('')}</div>`;
  };
  box.innerHTML = `<div style="display:flex;justify-content:space-between;align-items:flex-start;gap:12px;margin-bottom:14px;flex-wrap:wrap">
      <div><h3 style="font-size:22px">${esc(profLabel(p))}</h3>
        <div class="muted" style="font-size:12.5px">${p.nickname ? 'Profile ' + esc(p.name) + ' · ' : ''}${p.active ? 'The saves the game uses now' : 'Waiting in ' + esc(p.path)}</div>
        ${p.note ? `<div class="p-note">${esc(p.note)}</div>` : ''}</div>
      <div class="actions"><button class="btn small ghost" id="profEdit">Name and notes</button>
        ${p.active ? '<button class="btn small ghost" id="profOpen">Open folder</button>' : '<button class="btn small ghost danger-t" id="profDel">Delete</button><button class="btn small primary" id="profUse">Use this profile</button>'}</div></div>
    ${grp('Story', 'Your save slots and the autosave.', p.slots.filter(s => s.kind === 'story'))}
    ${grp('SixM free roam', 'SixM keeps its own save, apart from story mode.', p.slots.filter(s => s.kind === 'sixm'))}
    ${grp('Profile', 'Your player profile and the game\'s own settings.', p.slots.filter(s => s.kind === 'profile' || s.kind === 'settings' || s.kind === 'other'))}
    ${p.slots.length ? '' : '<div class="empty">No saves in this profile yet.</div>'}`;
  const cur = saves.profiles.find(x => x.active);
  const use = $('#profUse'); if (use) use.onclick = () => confirmBox(`Use "${profLabel(p)}"?`, `The saves in use now ("${esc(cur ? profLabel(cur) : saves.active)}") are kept as their own profile, then "${esc(profLabel(p))}" becomes the game's saves in both builds.`, 'Switch', () => safe(async () => { saves.profiles = (await api('saves/switch', { name: p.name })).profiles; saves.active = p.name; selProf = p.name; renderSaves(); refresh(); toast('Now using ' + profLabel(p)); }));
  const op = $('#profOpen'); if (op) op.onclick = () => api('open', { what: 'saves' });
  const del = $('#profDel'); if (del) del.onclick = () => confirmBox(`Delete "${profLabel(p)}"?`, 'It goes to the Backups page first, so you can bring it back there.', 'Delete', () => safe(async () => { saves.profiles = (await api('saves/delete', { name: p.name })).profiles; selProf = saves.active; renderSaves(); toast('Moved to Backups'); }));
  $('#profEdit').onclick = () => modal(`<h3>Name and notes</h3>
      <label class="fl">Nickname <span class="muted">(what Q6 shows)</span></label><input type="text" id="peNick" value="${esc(p.nickname)}" placeholder="For example: Lucia 100% run">
      <label class="fl">Note</label><input type="text" id="peNote" value="${esc(p.note)}" placeholder="For example: before the bank job, all outfits">
      <label class="fl">Profile name <span class="muted">(its folder)</span></label><input type="text" id="peName" value="${esc(p.name)}">
      <div class="foot"><button class="btn ghost" data-close>Cancel</button><button class="btn primary" data-ok>Save</button></div>`,
    c => safe(async () => {
      const n = $('#peName', c).value.trim();
      if (n && n !== p.name) { await api('saves/rename', { old: p.name, name: n }); selProf = n; }
      await api('saves/meta', { name: n || p.name, nickname: $('#peNick', c).value.trim(), note: $('#peNote', c).value.trim() });
      await loadSaves(); refresh(); toast('Saved');
    }));
}
$('#saveNew').onclick = () => modal(`<h3>New save profile</h3><p>A copy of the saves in use now, under a new name. Switch to it to try something without touching your main saves.</p>
    <label class="fl">Profile name</label><input type="text" id="npName" placeholder="For example: run2">
    <label class="fl">Nickname <span class="muted">(optional)</span></label><input type="text" id="npNick" placeholder="For example: 100% run">
    <div class="foot"><button class="btn ghost" data-close>Cancel</button><button class="btn primary" data-ok>Create</button></div>`,
  c => safe(async () => { const n = $('#npName', c).value.trim(); await api('saves/new', { name: n }); const nk = $('#npNick', c).value.trim(); if (nk) await api('saves/meta', { name: n, nickname: nk }); selProf = n; await loadSaves(); toast('Profile created'); }));
$('#saveImport').onclick = () => safe(async () => {
  const src = (await api('saves/sources')).sources;
  modal(`<h3>Import saves</h3><p>From another install, a SAVES snapshot, a friend's folder or a zip. Pick a folder with a <b>saves</b> folder (or 7952987A) somewhere inside.</p>
    ${src.length ? `<label class="fl">Found on this PC</label><div class="srcs">${src.map((x, i) => `<button class="src" data-i="${i}"><b>${esc(x.label)}</b><span>${x.slots} save${x.slots === 1 ? '' : 's'} · ${ago(x.when)}</span></button>`).join('')}</div>` : ''}
    <label class="fl">Folder or zip</label><div class="pathrow" style="margin:0"><input type="text" id="imPath" spellcheck="false" placeholder="D:\\Q6\\SAVES\\..."><button class="btn" id="imDir">Folder</button><button class="btn" id="imZip">Zip</button></div>
    <label class="fl">Put it</label>
    <div class="ticks" style="margin:2px 0 0"><label><input type="radio" name="imMode" value="new" checked> In a new profile (nothing is replaced)</label><label><input type="radio" name="imMode" value="replace"> Into the profile in use (what's there is backed up first)</label></div>
    <div id="imNew"><label class="fl">New profile's name</label><input type="text" id="imName" placeholder="Imported ...">
    <label class="fl">Nickname <span class="muted">(optional)</span></label><input type="text" id="imNick"></div>
    <div class="foot"><button class="btn ghost" data-close>Cancel</button><button class="btn primary" data-ok>Import</button></div>`,
    async c => {
      const path = $('#imPath', c).value.trim(); if (!path) { toast('Pick a folder or zip first', true); return false; }
      const mode = $('input[name=imMode]:checked', c).value;
      const r = await safe(() => api('saves/import', { path, mode, name: $('#imName', c).value.trim(), nickname: $('#imNick', c).value.trim() }));
      if (!r) return false;
      saves.profiles = r.profiles; toast(r.message); await loadSaves();
    });
  const c = $('#modalCard');
  const setPath = (pth, label) => { $('#imPath', c).value = pth; if (!$('#imName', c).value) $('#imName', c).value = (label || pth.split(/[\\/]/).filter(Boolean).pop()).replace(/[^\w .()-]/g, ' ').trim().slice(0, 40); };
  $$('.src', c).forEach(b => b.onclick = () => { $$('.src', c).forEach(x => x.classList.toggle('sel', x === b)); const x = src[+b.dataset.i]; setPath(x.path, x.label); });
  $('#imDir', c).onclick = () => safe(async () => { const r = await api('pickfolder', { title: 'Pick a folder with saves' }); if (r.path) setPath(r.path); });
  $('#imZip', c).onclick = () => safe(async () => { const r = await api('pickfile', { title: 'Pick a zip of saves' }); if (r.path) setPath(r.path); });
  $$('input[name=imMode]', c).forEach(i => i.onchange = () => $('#imNew', c).hidden = $('input[name=imMode]:checked', c).value !== 'new');
});
$('#saveBackup').onclick = () => safe(async () => { await api('saves/backup'); toast('Saves backed up (see Backups)'); });

// --- BACKUPS ------------------------------------------------------------------------------------
let bk = null, bkFilter = 'all';
const fmtSize = b => b >= 1073741824 ? (b / 1073741824).toFixed(1) + ' GB' : b >= 1048576 ? Math.round(b / 1048576) + ' MB' : Math.max(1, Math.round(b / 1024)) + ' KB';
async function loadBackups() { await safe(async () => { bk = await api('backups'); renderBackups(); }); }
$$('#bkFilter button').forEach(b => b.onclick = () => { bkFilter = b.dataset.f; $$('#bkFilter button').forEach(x => x.classList.toggle('on', x === b)); renderBackups(); });
$('#bkOpen').onclick = () => api('open', { what: 'backups' });
$('#bkClean').onclick = () => confirmBox('Clean up backups now?', 'Deletes the oldest backups until the limits below hold. The newest of each kind and pinned ones stay. Deleted backups are gone for good.', 'Clean up', () => safe(async () => { const r = await api('backups/cleanup'); bk = r.data; renderBackups(); toast(r.removed ? `${r.removed} backup${r.removed > 1 ? 's' : ''} deleted` : 'Nothing to clean up'); }));
function renderBackups() {
  const L = bk.limits, tot = bk.totalBytes, cap = L.maxGB * 1073741824;
  $('#bkUse').innerHTML = `<div class="bk-n"><b>${fmtSize(tot || 0)}</b><span>${bk.backups.length} backup${bk.backups.length === 1 ? '' : 's'}${L.maxGB ? ' of ' + L.maxGB + ' GB' : ''}</span></div>
    <div class="bar"><i style="width:${cap ? Math.min(100, 100 * tot / cap) : 0}%"></i></div>
    <div class="muted" style="font-size:12.5px">${esc(bk.folder)}</div>`;
  $('#bkLim').innerHTML = `<h3>Cleanup</h3>
    <div class="lim-row"><span>Keep at most</span><input type="number" min="0" id="limKeep" value="${L.keep}"><span class="muted">backups (0 = no limit)</span></div>
    <div class="lim-row"><span>Use at most</span><input type="number" min="0" step="1" id="limGB" value="${L.maxGB}"><span class="muted">GB (0 = no limit)</span></div>
    <div class="lim-row sw"><button class="switch ${L.auto ? 'on' : ''}" id="limAuto"></button><span>Clean up by itself after each new backup</span></div>
    <div class="lim-row sw"><button class="switch ${L.switchSaves ? 'on' : ''}" id="limSwitch"></button><span>Back up the saves when switching between builds</span></div>
    <div class="lim-row sw"><button class="switch ${L.updateSaves ? 'on' : ''}" id="limUpd"></button><span>Back up the saves before every update or install</span></div>`;
  const setLim = o => safe(async () => { bk = await api('backups/limits', o); renderBackups(); toast('Saved'); });
  $('#limKeep').onchange = e => setLim({ keep: +e.target.value || 0 });
  $('#limGB').onchange = e => setLim({ maxGB: +e.target.value || 0 });
  $('#limAuto').onclick = () => setLim({ auto: !L.auto });
  $('#limSwitch').onclick = () => setLim({ switchSaves: !L.switchSaves });
  $('#limUpd').onclick = () => setLim({ updateSaves: !L.updateSaves });
  const list = $('#bkList'); list.innerHTML = '';
  const rows = bk.backups.filter(x => bkFilter === 'all' || x.kind === bkFilter);
  if (!rows.length) { list.appendChild(h(`<div class="card empty"><p>${bk.backups.length ? 'None of this kind.' : 'No backups yet. Q6 makes one at each update, mod removal and build switch.'}</p></div>`)); return; }
  const kindName = { update: 'Update', removed: 'Removed mod', saves: 'Saves' };
  const icoK = { update: ico.up, removed: ico.trash, saves: '<svg viewBox="0 0 24 24"><path d="M5 4h11l3 3v13H5z"/><path d="M8 4v5h7V4M8 20v-6h8v6"/></svg>' };
  for (const x of rows) {
    const restoreTxt = x.kind === 'saves' ? 'Restore as profile' : x.kind === 'removed' ? 'Put it back' : x.undone ? 'Put back again' : 'Undo this update';
    const el = h(`<div class="card bkrow ${x.kind}"><div class="bk-ico">${icoK[x.kind] || ico.folder}</div>
      <div class="bk-main"><div class="bk-title">${esc(x.title)} ${x.build ? `<span class="tag">${esc(S.builds[x.build] ? S.builds[x.build].long : x.build)}</span>` : ''} ${x.undone ? '<span class="tag">undone</span>' : ''}</div>
        <div class="bk-meta">${kindName[x.kind] || x.kind} · ${ago(x.created)} · ${fmtSize(x.bytes)}${x.detail ? ' · ' + esc(x.detail) : ''}</div></div>
      <div class="bk-act"><button class="pin ${x.pinned ? 'on' : ''}" title="${x.pinned ? 'Pinned: cleanup never deletes it' : 'Pin: cleanup never deletes it'}">${ico.star}</button>
        <button class="btn small ghost" data-o>Open</button><button class="btn small" data-r>${restoreTxt}</button><button class="btn small ghost danger-t" data-d>Delete</button></div></div>`);
    $('.pin', el).onclick = () => safe(async () => { bk = await api('backups/pin', { id: x.id, pinned: !x.pinned }); renderBackups(); });
    $('[data-o]', el).onclick = () => api('open', { what: 'backup', id: x.id });
    $('[data-d]', el).onclick = () => confirmBox('Delete this backup?', `${esc(x.title)} (${fmtSize(x.bytes)}) is deleted for good.`, 'Delete', () => safe(async () => { bk = await api('backups/delete', { ids: [x.id] }); renderBackups(); toast('Deleted'); }));
    const msg = x.kind === 'saves' ? 'Makes a new save profile from it. Your saves in use are not touched.' : x.kind === 'removed' ? 'Puts the mod\'s files back where they were, with its version.' : 'Puts back the files this update replaced and takes out what it added. Run Check for updates after to see the versions again.';
    $('[data-r]', el).onclick = () => confirmBox(restoreTxt + '?', msg, 'Restore', () => safe(async () => { const r = await api('backups/restore', { id: x.id }); bk = r.data; renderBackups(); refresh(); toast(r.message); }));
    list.appendChild(el);
  }
}

// --- TOOLS --------------------------------------------------------------------------------------
const ico = {
  fire: '<svg viewBox="0 0 24 24"><path d="M12 3c1 3 5 5 5 10a5 5 0 0 1-10 0c0-2 1-3.5 2-4.5 0 2 1 3 2 3 0-3-1-5 1-8.5z"/></svg>',
  box: '<svg viewBox="0 0 24 24"><path d="M4 7.5 12 3l8 4.5v9L12 21l-8-4.5zM4 7.5l8 4.5 8-4.5M12 12v9"/></svg>',
  chip: '<svg viewBox="0 0 24 24"><rect x="6" y="6" width="12" height="12" rx="2"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/></svg>',
  trash: '<svg viewBox="0 0 24 24"><path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3"/></svg>',
  check: '<svg viewBox="0 0 24 24"><path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/></svg>',
  folder: '<svg viewBox="0 0 24 24"><path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>',
  link: '<svg viewBox="0 0 24 24"><path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"/></svg>',
  up: '<svg viewBox="0 0 24 24"><path d="M12 19V5M5 12l7-7 7 7"/></svg>',
  chat: '<svg viewBox="0 0 24 24"><path d="M4 5h16v11H9l-5 4z"/><path d="M8 10h.01M12 10h.01M16 10h.01"/></svg>',
  star: '<svg viewBox="0 0 24 24"><path d="m12 3 2.6 5.6 6.1.7-4.5 4.2 1.2 6L12 16.6 6.6 19.5l1.2-6L3.3 9.3l6.1-.7z"/></svg>'
};
function tool(icon, title, body) { return h(`<div class="card tool"><div class="t-head"><div class="t-ico">${ico[icon]}</div><h3>${esc(title)}</h3></div>${body}</div>`); }
async function loadTools() {
  const g = $('#toolGrid'); g.innerHTML = '';
  const t = await safe(() => api('tools')); if (!t) return;
  const vodka = t.build === 'vodka';
  // shaders
  if (vodka) {
    const el = tool('fire', 'Warm up shaders', `<p>Builds the game's shaders before you play, so the first drive doesn't stutter. Do it after an update. What it builds: <b>${esc({ full: 'everything', balanced: 'what you have seen before', fast: 'shaders only' }[t.prepareMode] || t.prepareMode)}</b> (Settings > Performance).</p>
      <div class="row"><button class="btn primary" id="warmBtn">Warm up now</button><span class="muted" style="font-size:12.5px">Progress shows in the task panel.</span></div>`);
    g.appendChild(el); $('#warmBtn', el).onclick = () => safe(() => startJob('warmup'));
  } else if (t.build === 'bogdy') {
    const el = tool('fire', 'Prepare shaders', `<p>Translates the game's shaders and makes their pipelines before you play (what Bogdy's own launcher calls Prepare), so the first drive doesn't stutter. Do it after an update or a driver update. It takes a while once.</p>
      <div class="row"><button class="btn primary" id="warmBtn" ${t.installed ? '' : 'disabled'}>Prepare now</button><span class="muted" style="font-size:12.5px">Progress shows in the task panel.</span></div>`);
    g.appendChild(el); $('#warmBtn', el).onclick = () => safe(() => startJob('warmup'));
  } else {
    g.appendChild(tool('fire', 'Shader building', `<p>Larp More Better builds shaders as the game starts, with a progress bar on the Play page. "Precompile before start" in Settings > Setup builds every one first.</p>`));
  }
  // runtimes: Q6's own installer (the same files and fingerprints as vodka's launcher)
  if (t.build !== 'lmb') {
    const st = { verified: '<span class="ok">verified</span>', unverified: '<span class="bad">different file</span>', missing: '' };
    const rows = (t.runtimes || []).map(r => `<label title="${esc(r.detail || '')}"><input type="checkbox" class="check" value="${r.key}" ${r.status !== 'verified' && r.need ? 'checked' : ''}> ${esc(r.name)} ${st[r.status] || ''}${r.need && r.status !== 'verified' ? ' <span class="need">needed</span>' : ''}</label>`).join('');
    const miss = (t.runtimes || []).filter(r => r.need && r.status !== 'verified').length;
    const intro = t.build === 'bogdy' ? 'NVIDIA\'s DLSS, Ray Reconstruction and Streamline (Bogdy\'s package leaves them out), plus optional extras. Downloaded from their makers and checked against their known fingerprints and signatures.' : 'DLSS, Streamline, FSR, XeSS and friends, downloaded from their makers and checked against their known fingerprints and signatures (the same set as vodka\'s own launcher).';
    const el = tool('box', 'Graphics runtimes', `<p>${intro}</p>${miss ? `<p class="muted"><b>${miss}</b> needed runtime${miss > 1 ? 's are' : ' is'} missing.</p>` : ''}<div class="rtlist">${rows}</div>
      <div class="row"><button class="btn primary" id="rtNeed" ${t.runtimesScript && miss ? '' : 'disabled'}>Install what's needed</button><button class="btn" id="rtBtn" ${t.runtimesScript ? '' : 'disabled'}>Install ticked</button>${t.runtimesScript ? '' : `<span class="muted">Install ${esc(S.builds[t.build].name)} first.</span>`}</div>`);
    g.appendChild(el);
    $('#rtNeed', el).onclick = () => safe(() => startJob('runtimes', { components: [] }));
    $('#rtBtn', el).onclick = () => safe(() => { const c = $$('.rtlist input:checked', el).map(i => i.value); if (!c.length) return toast('Tick at least one'); return startJob('runtimes', { components: c }); });
  } else {
    g.appendChild(tool('box', 'Graphics runtimes', `<p>Larp More Better ships DLSS, FSR and Streamline in its package: an update brings the newest ones.</p>`));
  }
  // NVIDIA heap
  const nv = tool('chip', 'NVIDIA shader heap', `<p>NVIDIA's driver gives games 512 MB for shaders, which can crash right after the loading screen (0x887A0005). Raise it once for ${esc(t.exe)}. Windows asks for permission.</p>
    <div class="row">${t.build === 'bogdy' ? '<button class="btn" data-mb="0">Set it for Bogdy</button>' : '<button class="btn" data-mb="2048">2048 MB (12 GB+ cards)</button><button class="btn" data-mb="1024">1024 MB (8-10 GB)</button>'}</div>`);
  g.appendChild(nv); $$('[data-mb]', nv).forEach(b => b.onclick = () => safe(async () => { await api('nvheap', { mb: +b.dataset.mb }); toast('Asked Windows for permission ...'); }));
  // cache
  const cc = tool('trash', 'Shader cache', `<p>${(t.cacheMb / 1024).toFixed(1)} GB in <span class="mono">${esc(t.cacheDir)}</span>. Clear it if the picture glitches after an update. The next start rebuilds it (slow once). Saves and settings are never touched.</p>
    <div class="ticks"><label><input type="checkbox" class="check" id="ccDrv"> Also the graphics driver's caches (NVIDIA / AMD / Windows, shared by every game)</label></div>
    <div class="row"><button class="btn danger" id="ccBtn">Clear shader cache</button></div>`);
  g.appendChild(cc); $('#ccBtn', cc).onclick = () => confirmBox('Clear the shader cache?', 'The next start builds every shader again, which takes a while once.', 'Clear', () => safe(() => startJob('clearcache', { driver: $('#ccDrv').checked })));
  // checks
  const sr = t.shaderReplace;
  const srTxt = !sr ? (t.build !== 'lmb' ? 'Checked after the next install or update.' : 'This build translates every shader itself (no replacements).') : (sr.Bad || sr.Extra || sr.Missing) ? `${sr.Bad} changed, ${sr.Extra} extra, ${sr.Missing} missing: reinstall this version on the Mods page to fix it.` : 'Exactly the release\'s pack.';
  const ck = tool('check', 'Checks', `<div class="checks">
      <div><span class="k">Shader pack</span><span class="status ${sr && (sr.Bad || sr.Extra || sr.Missing) ? 'bad' : ''}"><span class="dot"></span>${esc(srTxt)}</span></div>
      <div><span class="k">Weather</span><span class="status"><span class="dot"></span>${t.weatherMod ? 'VarIable Weather is on, so the build\'s weather fix stays off' : 'The build\'s own weather fix'}</span></div>
      <div><span class="k">Game folder</span><span class="row"><span class="mono">${esc(S.gameDir || 'not set')}</span><button class="btn small ghost" data-open="game">Open</button></span></div></div>`);
  g.appendChild(ck);
  const fo = tool('folder', 'Folders and logs', `<div class="row"><button class="btn small" data-open="build">${esc(S.builds[S.build].name)} folder</button><button class="btn small" data-open="logs">Logs</button><button class="btn small" data-open="saves">Saves</button><button class="btn small" data-open="backups">Backups</button><button class="btn small" data-open="root">Q6 folder</button></div>`);
  g.appendChild(fo);
  $$('[data-open]', g).forEach(b => b.onclick = () => api('open', { what: b.dataset.open }));
}

// --- Q6 -----------------------------------------------------------------------------------------
function hrs(sec) { const m = Math.floor((sec || 0) / 60), hh = Math.floor(m / 60); return hh ? `${hh.toLocaleString()} h ${m % 60} m` : `${m} m`; }
function renderQ6() {
  const g = $('#q6Grid'); g.innerHTML = '';
  const gd = tool('folder', 'Game folder', `<p>The folder with game_scarlett_master.exe. Both builds run this copy of the game.</p><div class="pathrow"><input type="text" id="gdPath" value="${esc(S.gameDir || S.suggestedGameDir || '')}" spellcheck="false"><button class="btn" id="gdPick">Browse</button><button class="btn" id="gdExe">Find the exe</button></div><div class="row"><button class="btn primary" id="gdSave">Use this folder</button></div>`);
  g.appendChild(gd);
  $('#gdPick').onclick = () => safe(async () => { const r = await api('pickfolder', { title: 'Pick the game folder (with game_scarlett_master.exe)', start: $('#gdPath').value }); if (r.path) $('#gdPath').value = r.path; });
  $('#gdExe').onclick = () => safe(async () => { const r = await api('pickexe', { start: $('#gdPath').value }); if (r.path) $('#gdPath').value = r.path; });
  $('#gdSave').onclick = () => safe(async () => { await api('gamedir', { path: $('#gdPath').value.trim() }); await refresh(); toast('Game folder set'); });

  const keys = [['builds', 'Builds', 'vodka, LMB and Bogdy with their mods'], ['data', 'Saves and game settings', ''], ['cache', 'Shader cache', ''], ['saves', 'Save profiles', ''], ['backups', 'Backups', 'files updates replaced'], ['temp', 'Downloads', 'emptied after each install']];
  const pk = { builds: 'Builds', data: 'Data', cache: 'Cache', saves: 'Saves', backups: 'Backups', temp: 'Temp' };
  const rows = keys.map(([k, l, d]) => `<div class="pl-row"><span class="k">${l}${d ? ` <i>(${d})</i>` : ''}</span><div class="pl-in"><input type="text" data-path="${k}" value="${esc((S.pathOverrides || {})[k] || '')}" placeholder="${esc(S.paths[pk[k]])}" spellcheck="false"><button class="btn small ghost" data-pick="${k}">Browse</button></div></div>`).join('');
  const pf = tool('folder', 'Where Q6 keeps things', `<p>Everything lives in the install folder <b>${esc(S.root)}</b>. Point any part somewhere else here (blank = the default). Q6 doesn't move what's already there: move it yourself first, then set the new place.</p><div class="pathlist">${rows}</div><div class="row"><button class="btn primary" id="pathSave">Save folders</button></div>`);
  g.appendChild(pf);
  $$('[data-pick]', pf).forEach(b => b.onclick = () => safe(async () => { const r = await api('pickfolder', { title: 'Pick a folder' }); if (r.path) $(`[data-path="${b.dataset.pick}"]`).value = r.path; }));
  $('#pathSave').onclick = () => safe(async () => { const o = {}; $$('[data-path]', pf).forEach(i => o[i.dataset.path] = i.value); await api('paths', o); await refresh(); renderQ6(); toast('Saved'); });

  const up = tool('up', 'Updates', `<div class="row" style="justify-content:space-between"><div><b>Check and offer updates when Q6 opens</b><div class="muted" style="font-size:13px">The builds and every mod. Play offers to install them first. Hold and Skip on the Mods page still apply.</div></div><button class="switch ${S.autoUpdate ? 'on' : ''}" id="auSw"></button></div>
    <div class="row" style="justify-content:space-between;margin-top:6px"><div><b>Q6 itself</b> <span class="muted">v${esc(S.version)}</span><div class="muted" style="font-size:12.5px">From the releases of ${esc(S.updateRepo)}</div></div><button class="btn" id="q6Up">Update Q6</button></div>`);
  g.appendChild(up);
  $('#auSw').onclick = () => safe(async () => { await api('prefs', { autoUpdate: !S.autoUpdate }); await refresh(); renderQ6(); });
  $('#q6Up').onclick = () => safe(() => startJob('q6update'));

  const D = S.discord || {};
  const dc = tool('chat', 'Discord status', `<div class="row" style="justify-content:space-between"><div><b>Show what you're doing in Discord</b><div class="muted" style="font-size:13px">Your Discord status shows "Playing Q6 Launcher" with a timer. The Discord app must be open on this PC.</div></div><button class="switch ${D.on ? 'on' : ''}" id="dcSw"></button></div>
    <div class="row" style="margin-top:6px;gap:8px"><input type="text" id="dcId" value="${esc(D.appId || '')}" placeholder="Blank = Q6 Launcher's own ID" title="Q6 Launcher: ${esc(D.defaultId || '')}" spellcheck="false" style="flex:1"><button class="btn" id="dcSave">Save</button></div>
    <div class="muted" style="font-size:12.5px;margin-top:4px">${D.connected ? 'Connected to Discord.' : (D.on ? 'Not connected yet: Q6 looks for Discord every 30 seconds.' : 'Off.')}</div>`);
  g.appendChild(dc);
  $('#dcSw').onclick = () => safe(async () => { await api('prefs', { discord: !D.on }); await refresh(); renderQ6(); });
  $('#dcSave').onclick = () => safe(async () => { await api('prefs', { discordAppId: $('#dcId').value.trim() }); await refresh(); renderQ6(); toast('Saved'); });

  const sc = tool('link', 'Shortcuts', `<p>Start Q6 from the desktop or the Start menu.</p><div class="row"><button class="btn" data-sc="desktop">${S.shortcut.desktop ? 'Desktop shortcut made: make again' : 'Add a desktop shortcut'}</button><button class="btn" data-sc="start">${S.shortcut.start ? 'In the Start menu: make again' : 'Add to the Start menu'}</button></div>`);
  g.appendChild(sc);
  $$('[data-sc]', sc).forEach(b => b.onclick = () => safe(async () => { await api('shortcut', { where: b.dataset.sc }); await refresh(); renderQ6(); toast('Shortcut made'); }));

  const ab = tool('star', 'About Q6', `<p>Q6 replaces Ignition: one launcher for vodka, Larp More Better and Bogdy (VIctory Suspect), their settings, your mods with our compatibility patches, saves and updates. Mods and builds come from their makers' GitHub releases, checked against their SHA-256 lists where they publish one.</p>
    <div class="row"><button class="btn small ghost" data-open="logs">Open logs</button><button class="btn small ghost" id="q6Quit">Close Q6</button></div>`);
  g.appendChild(ab);
  $$('[data-open]', ab).forEach(b => b.onclick = () => api('open', { what: b.dataset.open }));
  $('#q6Quit').onclick = async () => { await api('quit'); window.close(); };
}

// --- first start --------------------------------------------------------------------------------
let setupStep = 0, setupMode = null, setupBuild = null;
function showSetup() {
  const s = $('#setup'); if (!s.hidden) return;   // already open: a refresh mustn't redraw it (that undid your choices)
  s.hidden = false; setupMode = S.ignition ? 'import' : 'fresh'; renderSetup();
}
function renderSetup() {
  const b = $('#setupBody');
  if (S.job && S.job.state === 'running') { setupStep = 1; setupProgress(b); return; }
  if (setupStep === 0) {
    b.innerHTML = `<h1>Welcome to Q6</h1><p>One launcher for your game on PC: vodka, Larp More Better or Bogdy, your mods with our compatibility patches, settings, saves and updates. Everything goes in <b>${esc(S.root)}</b>.</p>
      <label class="muted" style="font-size:12.5px">Game folder (with game_scarlett_master.exe)</label>
      ${S.gameDir || S.suggestedGameDir ? '' : '<div class="toast bad" style="position:static;transform:none;margin:6px 0 4px;animation:none">Q6 couldn\'t find the game by itself. Pick its folder, or find game_scarlett_master.exe.</div>'}
      <div class="pathrow"><input type="text" id="suGame" value="${esc(S.gameDir || S.suggestedGameDir || '')}" spellcheck="false" placeholder="For example D:\\Games\\MyGame"><button class="btn" id="suPick">Browse</button><button class="btn" id="suExe">Find the exe</button></div>
      <button class="opt ${setupMode === 'import' ? 'sel' : ''}" data-m="import" ${S.ignition ? '' : 'disabled style="opacity:.45"'}><span class="radio"></span><div><b>Bring over my Ignition setup</b><span>${S.ignition ? `Copies vodka, every mod and its settings, your saves and the shader cache from ${esc(S.ignition)}. Ignition itself isn't changed, so it keeps working.` : 'No Ignition install found next to Q6.'}</span></div></button>
      <button class="opt ${setupMode === 'fresh' ? 'sel' : ''}" data-m="fresh"><span class="radio"></span><div><b>Fresh install</b><span>Downloads the newest release of the build you pick, with the graphics runtimes it needs. Add mods afterwards on the Mods page.</span></div></button>
      <div id="suBuild" class="ticks ${setupMode === 'fresh' ? '' : 'hide'}"><label>Build <select id="suBuildSel">${Object.keys(S.builds).map(k => `<option value="${k}" ${k === (setupBuild || 'vodka') ? 'selected' : ''}>${esc(S.builds[k].long)}${S.builds[k].nvidiaOnly ? ' (NVIDIA cards only)' : ''}</option>`).join('')}</select></label></div>
      <div id="suTicks" class="ticks ${setupMode === 'import' ? '' : 'hide'}"><label><input type="checkbox" class="check" id="suData" checked> Copy my saves and achievements</label><label><input type="checkbox" class="check" id="suCache" checked> Copy the shader cache (a few GB, saves a long first start)</label></div>
      <div class="foot"><span class="muted" style="font-size:12.5px">Folders can be changed later in Q6 settings.</span><button class="btn primary" id="suGo">Set up Q6</button></div>`;
    $$('.opt', b).forEach(o => o.onclick = () => { if (o.disabled) return; setupMode = o.dataset.m; renderSetup(); });
    $('#suBuildSel').onchange = e => { setupBuild = e.target.value; };
    $('#suPick').onclick = () => safe(async () => { const r = await api('pickfolder', { title: 'Pick the game folder', start: $('#suGame').value }); if (r.path) $('#suGame').value = r.path; });
    $('#suExe').onclick = () => safe(async () => { const r = await api('pickexe', { start: $('#suGame').value }); if (r.path) $('#suGame').value = r.path; });
    $('#suGo').onclick = () => safe(async () => {
      const gd = $('#suGame').value.trim();
      if (!gd) { toast('Pick the game folder first (or find game_scarlett_master.exe).', true); return; }
      await api('gamedir', { path: gd });
      setupStep = 1;
      if (setupMode === 'import') await startJob('import', { ignition: S.ignition, gameDir: gd, copyData: $('#suData').checked, copyCache: $('#suCache').checked }, { then: 'desktop' });
      else await startJob('setup/fresh', { gameDir: gd, build: $('#suBuildSel').value }, { then: 'desktop' });
      setupProgress(b);
    });
  }
}
function setupProgress(b) {
  // the setup card's own progress bar, following the running job until Q6 is set up
  if (setupProgress.iv) clearInterval(setupProgress.iv);
  b.innerHTML = `<h1>Setting up ...</h1><p>This takes a few minutes. The panel at the bottom right shows the details.</p>
    <div class="su-prog"><div class="su-bar"><i></i></div><div class="su-row"><span class="su-step">Starting ...</span><b class="su-pct"></b></div></div>`;
  const showProg = () => {
    const j = S.job; if (!j) return;
    const pct = j.state === 'done' ? 100 : (j.pct ?? null);
    $('.su-bar i', b).style.width = (pct ?? 3) + '%';
    $('.su-bar', b).classList.toggle('busy', pct === null);
    $('.su-pct', b).textContent = pct === null ? '' : Math.round(pct) + '%';
    $('.su-step', b).textContent = j.state === 'failed' ? ('Stopped: ' + (j.error || 'see the panel')) : (j.step || '');
    if (j.state === 'failed' && !$('#suBack', b)) {
      clearInterval(setupProgress.iv);
      const back = h('<div class="foot" style="margin-top:16px"><button class="btn primary" id="suBack">Back to setup</button></div>');
      b.appendChild(back); $('#suBack', b).onclick = () => { setupStep = 0; renderSetup(); };
    }
  };
  showProg();
  const iv = setupProgress.iv = setInterval(async () => { try { await refresh(); } catch { return; } showProg(); if (S.setupDone && !(S.job && S.job.state === 'running')) { clearInterval(iv); setupStep = 2; askShortcut(); } }, 1000);
}
function askShortcut() {
  $('#setup').hidden = true;
  if (S.shortcut.desktop || S.shortcutAsked) return;
  api('prefs', { shortcutAsked: true }).catch(() => {});
  modal(`<h3>Add Q6 to your desktop?</h3><p>A shortcut with the Q6 icon. You can add one later in Q6 settings, too.</p><div class="ticks"><label><input type="checkbox" class="check" id="scStart" checked> Also add it to the Start menu</label></div>
    <div class="foot"><button class="btn ghost" data-close>No thanks</button><button class="btn primary" data-ok>Add shortcut</button></div>`,
    async c => { await safe(async () => { await api('shortcut', { where: 'desktop' }); if ($('#scStart', c).checked) await api('shortcut', { where: 'start' }); toast('Shortcut added'); refresh(); }); });
}

// --- start --------------------------------------------------------------------------------------
setInterval(() => api('heartbeat').catch(() => { }), 3000);
setInterval(() => { if (page === 'play' && !jobTimer) refresh().catch(() => { }); }, 6000);
// anything that goes wrong in the window is written to LOGS\q6.log too
function report(msg) { api('log', { msg: String(msg).slice(0, 2000) }).catch(() => { }); }
window.addEventListener('error', e => report('window: ' + e.message + ' at ' + (e.filename || '').split('/').pop() + ':' + e.lineno));
window.addEventListener('unhandledrejection', e => report('window: ' + ((e.reason && e.reason.message) || e.reason)));
(async () => {
  // the first answer can take a few seconds (Q6 looks for the game): say so, and keep trying for a minute
  const wait = h('<div class="booting"><img src="q6.png" alt=""><p>Starting Q6 ...</p><div class="bootbar"><i></i></div></div>');
  document.body.appendChild(wait);
  // the bar creeps toward 90 % while Q6 answers, then fills
  const bar = $('.bootbar i', wait); let pct = 4; bar.style.width = pct + '%';
  const creep = setInterval(() => { pct += (90 - pct) * 0.06; bar.style.width = pct.toFixed(1) + '%'; }, 120);
  let err = null;
  for (let i = 0; i < 30; i++) {
    try { await refresh(); err = null; clearInterval(creep); bar.style.width = '100%'; await new Promise(r => setTimeout(r, 250)); break; }
    catch (e) { err = e; report('state failed: ' + e.message); $('p', wait).textContent = 'Still starting ... (' + e.message + ')'; await new Promise(r => setTimeout(r, 2000)); }
  }
  clearInterval(creep); wait.remove();
  if (err) { document.body.innerHTML = '<div class="empty" style="margin:auto"><h3>Q6 lost its connection</h3><p>' + esc(err.message) + '</p><p>Close this window and start Q6 again. The details are in LOGS\\q6.log.</p></div>'; return; }
  go('play');
  // an update check at start (quietly; Q6 checks again every 15 minutes while it is open)
  if (S.setupDone && S.autoUpdate && (!S.checked || Date.now() - new Date(S.checked) > 15 * 60e3) && !(S.job && S.job.state === 'running')) {
    try { await api('check'); jobShown = null; watchJob(); } catch { }
  }
})();
