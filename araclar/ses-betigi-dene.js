// Kabuğun ses betiğini (SesUyarisi.swift) sahte bir WebKit ortamında dener: node araclar/ses-betigi-dene.js
const fs = require('fs');
const assert = require('assert');

const mesajlar = [];
class Olay { constructor(tur, s = {}) { this.type = tur; this.detail = s.detail; this.cancelable = !!s.cancelable; this.defaultPrevented = false; } preventDefault() { if (this.cancelable) this.defaultPrevented = true; } }
class Hedef {
  constructor() { this._d = {}; }
  addEventListener(t, f, s) { (this._d[t] = this._d[t] || []).push({ f, once: s && s.once }); }
  removeEventListener(t, f) { this._d[t] = (this._d[t] || []).filter(x => x.f !== f); }
  dispatchEvent(o) { (this._d[o.type] || []).slice().forEach(x => { x.f.call(this, o); if (x.once) this.removeEventListener(o.type, x.f); }); return !o.defaultPrevented; }
}
let sifirKabul = true; // WebKit hız 0'ı kabul ediyor mu (yedek yolu denemek için false)
class HTMLMediaElement extends Hedef {
  constructor(src) { super(); this.src = src || ''; this.currentSrc = ''; this.muted = false; this.volume = 1; this.paused = true; this.ended = false; this.currentTime = 0; this._hiz = 1; }
  get playbackRate() { return this._hiz; }
  set playbackRate(v) { if (v === 0 && !sifirKabul) return; const eski = this._hiz; this._hiz = v; if (eski !== v) this.dispatchEvent(new Olay('ratechange')); }
  play() { this.paused = false; this.currentSrc = this.src; return Promise.resolve(); }
  pause() { this.paused = true; if (this.onpause) this.onpause(); }
}
class SpeechSynthesis { constructor() { this.speaking = false; this.paused = false; } speak(u) { this.speaking = true; this.son = u; } pause() { this.paused = true; } resume() { this.paused = false; } cancel() { this.speaking = false; } }
const pencere = new Hedef();
Object.assign(pencere, { HTMLMediaElement, speechSynthesis: new SpeechSynthesis(), webkit: { messageHandlers: { readcrewSes: { postMessage: m => mesajlar.push(m) } } } });
global.window = pencere;
// Yer sorusu için sayfadaki öğeler (13. durum): kimlik → { hidden, stil, kutu }.
const ogeler = {};
global.document = {
  querySelectorAll: () => [],
  getElementById: k => ogeler[k] ? Object.assign({ hidden: false, getBoundingClientRect: () => ogeler[k].kutu }, ogeler[k]) : null,
};
pencere.getComputedStyle = o => o.stil || { display: 'block', visibility: 'visible', opacity: '1' };
pencere.innerWidth = 402; pencere.innerHeight = 874;
global.CustomEvent = Olay;
// Betik SesUyarisi.swift'teki dizgiden çıkarılır (tek kaynak): Swift kaçışları geri çevrilir.
const swift = fs.readFileSync(require('path').join(__dirname, '..', 'Readcrew', 'Kaynak', 'SesUyarisi.swift'), 'utf8');
const betik = swift.split('static let betik = """\n')[1].split('\n"""')[0].replace(/\\\(ad\)/g, 'readcrewSes').replace(/\\\\/g, '\\');
new Function(betik)();
const bekle = ms => new Promise(r => setTimeout(r, ms));
const sesOlaylari = [];
pencere.addEventListener('readcrew-ses', o => sesOlaylari.push(o.detail.tur));

(async () => {
  // 1) Ses açıkken çalma: haber gider, beklenmez.
  const a = new HTMLMediaElement('https://readcrew.app/ses/1.mp3');
  await a.play(); await bekle(1);
  assert.deepStrictEqual(mesajlar, ['caliyor|ses']);   // <audio>: kabuk oturumu karışan yapar (SesOturumu)
  assert.strictEqual(a.playbackRate, 1);

  // 2) Çalarken ses 0: hız 0, 'tutuldu', olay 'kapandi'.
  window.__readcrewSes(true);
  assert.strictEqual(a.playbackRate, 0); assert.strictEqual(a.paused, false);
  assert.deepStrictEqual(sesOlaylari, ['kapandi']);
  assert.ok(mesajlar.includes('tutuldu'));

  // 3) Aynı durum yeniden söylenince yeni haber yok (yoklama).
  const n = mesajlar.length; window.__readcrewSes(true); assert.strictEqual(mesajlar.length, n);

  // 4) Sayfa beklerken hızı geri verirse (ratechange) yeniden 0, saklanan hız yeni değer.
  a.playbackRate = 1.25; assert.strictEqual(a.playbackRate, 0);

  // 5) Ses kapalıyken başka ses: söz sonuçlanınca hız 0, her basışta 'tutuldu'.
  await bekle(1600);
  const b = new HTMLMediaElement('https://readcrew.app/ses/kelime.mp3');
  await b.play(); await bekle(1);
  assert.strictEqual(b.playbackRate, 0);
  assert.strictEqual(mesajlar.filter(m => m === 'tutuldu').length, 2);

  // 6) Sessiz kilit açma sesi ve muted çalar sayılmaz.
  const sessiz = new HTMLMediaElement('data:audio/wav;base64,UklGRiQAAABXQVZF'); await sessiz.play(); await bekle(1);
  assert.strictEqual(sessiz.playbackRate, 1);

  // 7) Ses açılınca: hızlar geri (a: 1.25), 'birakildi', olay 'acildi'.
  window.__readcrewSes(false);
  assert.strictEqual(a.playbackRate, 1.25); assert.strictEqual(b.playbackRate, 1);
  assert.deepStrictEqual(sesOlaylari, ['kapandi', 'acildi']);
  assert.ok(mesajlar.includes('birakildi'));

  // 8) Beklerken sayfa kendisi durdurduysa açılınca kendiliğinden başlamaz (onpause sayfanın; hız yolu pause demez).
  let sayfaPause = 0; a.onpause = () => sayfaPause++;
  window.__readcrewSes(true); assert.strictEqual(sayfaPause, 0, 'bekletmek pause olayı çıkarmamalı');
  a.pause(); assert.strictEqual(sayfaPause, 1);
  window.__readcrewSes(false); assert.strictEqual(a.paused, true);

  // 9) Sayfa olayı engellerse (preventDefault) dokunulmaz, kapalıyken çalınca 'uyar'.
  const engel = o => o.preventDefault(); pencere.addEventListener('readcrew-ses', engel);
  const c = new HTMLMediaElement('https://readcrew.app/ses/2.mp3'); await c.play();
  window.__readcrewSes(true); assert.strictEqual(c.playbackRate, 1);
  await bekle(1600); const d = new HTMLMediaElement('https://readcrew.app/ses/3.mp3'); await d.play(); await bekle(1);
  assert.strictEqual(d.playbackRate, 1); assert.strictEqual(mesajlar[mesajlar.length - 1], 'uyar');
  window.__readcrewSes(false); pencere.removeEventListener('readcrew-ses', engel);

  // 10) WebKit hız 0'ı almazsa yedek yol: pause, açılınca aynı kaynak ve yer ise yeniden play.
  sifirKabul = false;
  const e = new HTMLMediaElement('https://readcrew.app/ses/4.mp3'); await e.play(); e.currentTime = 3.2;
  window.__readcrewSes(true); assert.strictEqual(e.paused, true);
  window.__readcrewSes(false); assert.strictEqual(e.paused, false);
  sifirKabul = true;

  // 11) Cihazın okuması: kapanınca pause, açılınca resume.
  const s = window.speechSynthesis; s.speak({ volume: 1 }); s.speaking = true;
  window.__readcrewSes(true); assert.strictEqual(s.paused, true);
  window.__readcrewSes(false); assert.strictEqual(s.paused, false);

  // 12) Kaçan olay: kabuk 'açık' derken tutulan kaldıysa bırakılır.
  const f = new HTMLMediaElement('https://readcrew.app/ses/5.mp3'); await f.play();
  window.__readcrewSes(true); assert.strictEqual(f.playbackRate, 0);
  window.__readcrewSes(false); window.__readcrewSes(false); assert.strictEqual(f.playbackRate, 1);

  // 13) Bandın yeri: kelime penceresi açıksa o, yoksa görünen oynatıcı, ikisi de yoksa null.
  const yeri = () => JSON.parse(window.__readcrewSesYeri());
  assert.deepStrictEqual(yeri(), { yer: null, gen: 402, yuk: 874 });
  ogeler.dinleme_hap = { kutu: { left: 43, top: 768, width: 346, height: 54, bottom: 822 } };
  assert.deepStrictEqual(yeri().yer, { x: 43, y: 768, g: 346, h: 54, tur: 'oynatici' });
  ogeler.panel = { kutu: { left: 0, top: 575, width: 402, height: 299, bottom: 874 } };
  assert.deepStrictEqual(yeri().yer, { x: 0, y: 575, g: 402, h: 299, tur: 'pencere' });
  ogeler.panel.kutu = { left: 0, top: 874, width: 402, height: 299, bottom: 1173 };  // kapalı çekmece: ekranın altında
  assert.strictEqual(yeri().yer.tur, 'oynatici');
  ogeler.dinleme_hap.hidden = true;  // dinlemiyor: oynatıcı gizli
  assert.strictEqual(yeri().yer, null);
  ogeler.dinleme_hap.hidden = false; ogeler.dinleme_hap.stil = { display: 'none', visibility: 'visible', opacity: '1' };
  assert.strictEqual(yeri().yer, null);

  console.log('ses betiği: 13 durum tamam;', mesajlar.length, 'haber');
})().catch(h => { console.error('HATA', h); process.exit(1); });
