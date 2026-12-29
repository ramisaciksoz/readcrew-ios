// Köprü betiğinin (Kopru.swift → betik) medya kısmı, sahte WebKit ortamında: ReadcrewUygulama.medya, navigator.mediaSession
// aynası ve readcrew-medya komutlarının bir kez gitmesi. Çalıştırma: node araclar/kopru-betigi-dene.js
'use strict';
const fs = require('fs');
const path = require('path');
const assert = require('assert');

const kaynak = fs.readFileSync(path.join(__dirname, '..', 'Readcrew', 'Kaynak', 'Kopru.swift'), 'utf8');
const bas = kaynak.indexOf('return """', kaynak.indexOf('static func betik('));
const son = kaynak.indexOf('"""', bas + 10);
let betik = kaynak.slice(bas + 'return """'.length, son)
  .replace('\\(ad)', 'readcrew')
  .replace('\\(json(Ayarlar.surum))', '"1.1"')
  .replace('\\(json(simgeler))', '{}')
  .replace('\\(bildirimNesnesi)', '')
  .replace('\\(dene)', '');
assert.ok(!/\\\(/.test(betik), 'doldurulmamış Swift yeri kaldı');
betik = betik.replace(/\\\\/g, '\\');

const iletiler = [];
const olaylar = [];
let saat = 1000;
const isleyiciler = {};
const pencere = {
  webkit: { messageHandlers: { readcrew: { postMessage: m => { iletiler.push(m); return Promise.resolve(m.yontem === 'medya'); } } } },
  dispatchEvent: e => { olaylar.push(e); return true; },
};
global.window = pencere;
global.CustomEvent = class { constructor(tur, ayar) { this.type = tur; this.detail = ayar && ayar.detail; } };
global.Date = class extends Date { static now() { return saat; } };
pencere.MediaMetadata = class { constructor(o) { Object.assign(this, o); } };
global.MediaMetadata = pencere.MediaMetadata;
// Node 21+'te navigator salt okunur bir genel: yerine sahtesi konur.
Object.defineProperty(global, 'navigator', {
  configurable: true,
  value: {
    mediaSession: {
      metadata: null,
      playbackState: 'none',
      setActionHandler: (ad, f) => { isleyiciler[ad] = f; },
    },
  },
});

// eslint-disable-next-line no-eval
eval(betik);
const K = pencere.ReadcrewUygulama;
assert.ok(K && Object.isFrozen(K), 'köprü donmuş olmalı');
assert.strictEqual(typeof K.medya, 'function');

(async () => {
  // 1) Nesneyle: metne çevrilip gider; ayna kurulur.
  const durum = { durum: 'caliyor', kitap: 'Walden', bolum: 'Economy', kapak: '' };
  assert.strictEqual(await K.medya(durum), true);
  assert.deepStrictEqual(iletiler.pop(), { yontem: 'medya', json: JSON.stringify(durum) });
  const ms = navigator.mediaSession;
  assert.strictEqual(ms.metadata.title, 'Walden');
  assert.strictEqual(ms.metadata.artist, 'Economy');
  assert.deepStrictEqual(ms.metadata.artwork, []);
  assert.strictEqual(ms.playbackState, 'playing');
  for (const ad of ['play', 'pause', 'previoustrack', 'nexttrack']) assert.strictEqual(typeof isleyiciler[ad], 'function', ad);
  for (const ad of ['seekbackward', 'seekforward', 'seekto']) assert.strictEqual(isleyiciler[ad], null, ad);

  // 2) Metinle: olduğu gibi gider; duraklayınca kart ▶ ile kalır.
  const metin = '{"durum":"duraklatildi","kitap":"Walden","bolum":"Economy","kapak":"data:image/png;base64,AAAA"}';
  await K.medya(metin);
  assert.deepStrictEqual(iletiler.pop(), { yontem: 'medya', json: metin });
  assert.strictEqual(ms.playbackState, 'paused');
  assert.deepStrictEqual(ms.metadata.artwork, [{ src: 'data:image/png;base64,AAAA', sizes: '512x512' }]);

  // 3) WebKit'in düğmesi sayfaya komut olarak gider; aynı komut 400 ms içinde ikinci kez gitmez (kabuk + WebKit).
  isleyiciler.nexttrack();
  const ilk = olaylar.pop();
  assert.deepStrictEqual({ type: ilk.type, detail: ilk.detail }, { type: 'readcrew-medya', detail: { komut: 'sonraki' } });
  assert.strictEqual(pencere.__readcrewMedyaKomutu('sonraki'), false);
  assert.strictEqual(olaylar.length, 0);
  saat += 500;
  assert.strictEqual(pencere.__readcrewMedyaKomutu('sonraki'), true);
  assert.strictEqual(pencere.__readcrewMedyaKomutu('onceki'), true);  // başka komut hemen gider
  assert.deepStrictEqual(olaylar.map(o => o.detail.komut), ['sonraki', 'onceki']);
  olaylar.length = 0;
  isleyiciler.play();
  isleyiciler.pause();
  assert.deepStrictEqual(olaylar.map(o => o.detail.komut), ['oynat', 'duraklat']);

  // 4) Kapanınca kart ve düğmeler kalkar.
  await K.medya({ durum: 'kapandi' });
  assert.strictEqual(ms.metadata, null);
  assert.strictEqual(ms.playbackState, 'none');
  for (const ad of ['play', 'pause', 'previoustrack', 'nexttrack']) assert.strictEqual(isleyiciler[ad], null, ad);

  // 5) Bozuk girdi sayfayı bozmaz (kabuk false döner); komut işlevi değiştirilemez.
  await K.medya('bozuk {');
  assert.deepStrictEqual(iletiler.pop(), { yontem: 'medya', json: 'bozuk {' });
  await K.medya(null);
  assert.deepStrictEqual(iletiler.pop(), { yontem: 'medya', json: '{}' });
  try { pencere.__readcrewMedyaKomutu = () => 'degisti'; } catch (h) { /* sıkı kipte hata, sayfada sessizce yok sayılır */ }
  assert.notStrictEqual(pencere.__readcrewMedyaKomutu('oynat'), 'degisti');

  console.log('köprü betiği (medya): 5 durum tamam');
})().catch(e => { console.error(e); process.exit(1); });
