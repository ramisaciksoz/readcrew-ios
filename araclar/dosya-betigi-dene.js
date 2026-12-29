// "Readcrew'da aç" yardımcısını (GelenDosya.swift) sahte bir WebKit ortamında dener: node araclar/dosya-betigi-dene.js
const fs = require('fs');
const path = require('path');
const assert = require('assert');

class Olay { constructor(tur, s = {}) { this.type = tur; this.detail = s.detail; this.cancelable = !!s.cancelable; this.defaultPrevented = false; } preventDefault() { if (this.cancelable) this.defaultPrevented = true; } }
class Hedef {
  constructor() { this._d = {}; }
  addEventListener(t, f) { (this._d[t] = this._d[t] || []).push(f); }
  removeEventListener(t, f) { this._d[t] = (this._d[t] || []).filter(x => x !== f); }
  dispatchEvent(o) { (this._d[o.type] || []).slice().forEach(f => f.call(this, o)); return !o.defaultPrevented; }
}
class FileList_ { constructor(l) { l.forEach((x, i) => { this[i] = x; }); this.length = l.length; } }
class DataTransfer { constructor() { const l = []; this.items = { add: f => l.push(f) }; Object.defineProperty(this, 'files', { get: () => new FileList_(l) }); } }
class File { constructor(parcalar, ad, s) { this.name = ad; this.type = s.type; this.size = parcalar.reduce((t, p) => t + p.length, 0); this.bayt = Buffer.concat(parcalar.map(p => Buffer.from(p))); } }
class Girdi extends Hedef { constructor(id) { super(); this.id = id; this.files = null; } }
const girdiler = { kitap_dosya: new Girdi('kitap_dosya'), pdf_dosya: new Girdi('pdf_dosya'), metin_dosya: new Girdi('metin_dosya') };
const pencere = new Hedef();
global.window = pencere;
global.document = { readyState: 'loading', getElementById: id => girdiler[id] || null };
Object.assign(global, { CustomEvent: Olay, Event: Olay, DataTransfer, File, atob: b => Buffer.from(b, 'base64').toString('binary') });

const swift = fs.readFileSync(path.join(__dirname, '..', 'Readcrew', 'Kaynak', 'GelenDosya.swift'), 'utf8');
const betik = swift.split('static let betik = """\n')[1].split('\n"""')[0];
new Function(betik)();
const D = window.__readcrewDosya;
assert.ok(Object.isFrozen(D));

// Parça parça gelen dosya bir File olur; sayfa hazır değilse parçalar bekler.
const veri = Buffer.from('PK\u0003\u0004 Readcrew deneme EPUB içeriği '.repeat(50), 'binary');
const parca = n => [veri.subarray(0, n), veri.subarray(n)].map(b => b.toString('base64'));
assert.strictEqual(D.bas('a'), true);
parca(100).forEach(b => assert.strictEqual(D.ekle('a', b), true));
assert.strictEqual(D.bitir('a', 'Kitap.epub', 'application/epub+zip', 'epub', 'kitap_dosya'), 'hazir-degil');
document.readyState = 'complete';

// Sayfa olayı üstlenmezse: sitenin gizli girdisine konur, "change" gider.
let degisti = null;
girdiler.kitap_dosya.addEventListener('change', o => { degisti = girdiler.kitap_dosya.files[0]; });
assert.strictEqual(D.bitir('a', 'Kitap.epub', 'application/epub+zip', 'epub', 'kitap_dosya'), 'girdi');
assert.ok(degisti && degisti.name === 'Kitap.epub' && degisti.type === 'application/epub+zip');
assert.ok(degisti.bayt.equals(veri), 'dosyanın baytları aynı olmalı');
assert.strictEqual(D.bitir('a', 'Kitap.epub', 'application/epub+zip', 'epub', 'kitap_dosya'), 'yok');

// Sayfa üstlenirse (preventDefault): girdiye dokunulmaz.
let gelen = null;
const ustlen = o => { gelen = o.detail; o.preventDefault(); };
pencere.addEventListener('readcrew-dosya', ustlen);
D.bas('b'); D.ekle('b', Buffer.from('%PDF-1.7 deneme').toString('base64'));
assert.strictEqual(D.bitir('b', 'Ders.pdf', 'application/pdf', 'pdf', 'pdf_dosya'), 'sayfa');
assert.strictEqual(gelen.cesit, 'pdf'); assert.strictEqual(gelen.dosya.name, 'Ders.pdf');
assert.strictEqual(girdiler.pdf_dosya.files, null);
pencere.removeEventListener('readcrew-dosya', ustlen);

// Girdisi olmayan sayfa: hazır değil (kabuk yeniden dener); bırakınca parçalar gider.
D.bas('c'); D.ekle('c', Buffer.from('merhaba').toString('base64'));
assert.strictEqual(D.bitir('c', 'Not.txt', 'text/plain', 'metin', 'yok_boyle_girdi'), 'hazir-degil');
assert.strictEqual(D.birak('c'), true);
assert.strictEqual(D.bitir('c', 'Not.txt', 'text/plain', 'metin', 'metin_dosya'), 'yok');
assert.strictEqual(D.ekle('yok', 'AAAA'), false);
console.log('dosya yardımcısı: 4 durum tamam');
