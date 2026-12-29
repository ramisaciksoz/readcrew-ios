# Readcrew: iPhone / iPad uygulaması

Readcrew'un canlı sitesini (https://readcrew.app/oku) tam ekran açan WebView kabuğu: Swift + WKWebView, LiveInk'in yolu.
Ek paketler (Swift Package Manager): Google'ın iOS giriş kitaplığı (GoogleSignIn-iOS) ve bildirimler için
Firebase'den yalnız FirebaseMessaging.

- **Tek yer:** alan adı, uygulama kimliği ve Google'ın iOS istemcisi yalnız `project.yml`'de (`READCREW_*`).
- **Köprü** (`window.ReadcrewUygulama`, Android'le ortak ad ve biçim): `platform: "ios"`, `surum`, `simgeler`
  (Apple ve Google logoları, data: adresi), `googleGiris({ istemci })` → `{ id_token }`,
  `appleGiris()` → `{ id_token, nonce, ad?, code? }`, `disAc(adres)`, `bildirim` (aşağıda).
  Hatada Promise reddedilmez: `{ hata: "iptal" | "yok" | "basarisiz", ayrinti? }`. Kullanıcı aracısının sonuna
  ` ReadcrewUygulama/<sürüm> (ios)` eklenir.
- **App-Bound Domains:** readcrew.app, www.readcrew.app, readfluent.duckdns.org (hizmet çalışanı, yani çevrimdışı
  okuma bunu ister). Öbür sitelere giden bağlantılar Safari'de açılır.
- **Site bağı:** `applinks:readcrew.app` (davet `/oku?davet=KOD`, grup `/oku?grup=KOD` uygulamada açılır).
- **İndirme:** `<a download>` ve blob: adresleri iner, paylaşma penceresi açılır (Dosyalar, Kitaplar, Fotoğraflar).
- **Bildirimler** (1.1; Android'le aynı köprü): `bildirim.durum()` → `{ izin: "verildi" | "reddedildi" | "sorulmadi",
  acik, fid?, kalici? }`, `bildirim.iste()` (yalnız dokununca; izin + FCM kaydı, FID 20 sn'de gelmezse
  `hata: "kayıt gecikti"`), `bildirim.kapat()` → true/false, `bildirim.ayarlar()`; olay `readcrew-bildirim`
  (`tur: "fid"` ya da `"mesaj"`). Cihazın adresi FID (FCM'in eski "registration token"ı değil). Kayıt yalnız kullanıcı
  açınca (Info.plist › `FirebaseMessagingAutoInitEnabled = NO`); öndeyken yalnız deneme bildirimi görünür; dokununca
  yalnız `/oku` ve `/` açılır. Firebase'in ayar dosyası yoksa köprüde `bildirim` olmaz.
- **Ses kapalıyken uyarı ve bekleme** (1.1, Android'le aynı): sayfa sesli bir şey çalınca (dinleme, konuşma, kelime
  sesi, önizleme, sesli mesaj, cihazın okuması) kabuğun betiği haber verir. Ses tamamen kapanınca (0) çalan sesler
  olduğu yerde bekler (hız 0, pause değil), cihazın okuması duraklar; açılınca kaldığı yerden sürer. Bant: "Ses kapalı ·
  Ses açılınca devam eder" (ses açılana kadar), açılıp hâlâ çok kısıksa (≤ 0,1) "Ses çok kısık" (8 sn). Bandın yeri
  (Android'in D'si): oynatıcının (`#dinleme_hap`) tam yerinde; kelime penceresi (`#panel`) açıksa onun hemen üstünde;
  ikisi de yoksa altta (`window.__readcrewSesYeri()`). "Sesi aç" düğmesi: iOS'ta uygulama sesi kendisi açamaz, düğmenin
  yerinde sistemin ses çubuğu (MPVolumeView, yalnız gerçek cihazda görünür) açılır. Sayfaya
  iptal edilebilir `readcrew-ses` olayı gider (`detail.tur`: `kapandi` | `acildi`; preventDefault: dokunulmaz, yalnız
  uyarı). `SesUyarisi.swift`; betiğin denemesi `node araclar/ses-betigi-dene.js` (bulutta da çalışır).
- **"Readcrew'da aç"** (1.1): EPUB, PDF ve metin dosyaları (.txt, .md, .html, .xhtml, .rtf, .docx, .odt) başka
  uygulamalarda (WhatsApp, Dosyalar, Mail…) "aç / paylaş" seçeneklerinde Readcrew'u gösterir (Info.plist ›
  CFBundleDocumentTypes, LSHandlerRank Alternate). Gelen dosya parça parça sayfaya verilir, File olur ve iptal
  edilebilir `readcrew-dosya` olayı gider (`detail: { dosya, cesit: "epub" | "pdf" | "metin" }`); sayfa üstlenmezse
  sitenin gizli girdisine (#kitap_dosya, #pdf_dosya, #metin_dosya) konur (`GelenDosya.swift`; deneme:
  `node araclar/dosya-betigi-dene.js`).
- **Arka plan sesi:** `UIBackgroundModes › audio`; sesli dinleme ekran kilitliyken ve başka uygulamaya geçince de sürer.
- **Kilit ekranı kartı** (1.1, Android'le aynı köprü): sayfa `medya(json)` ile `{durum: caliyor | duraklatildi | kapandi,
  kitap, bolum, kapak}` söyler; kartta kitap, bölüm, kapak (yoksa amblem), ⏮ ⏯ ⏭; süre çubuğu ve sarma yok. Düğmeler
  sayfaya `readcrew-medya` olayı `{komut: oynat | duraklat | onceki | sonraki}` olarak gider (kulaklık da: tek, iki, üç
  basış). Telefon, başka ses ya da kulaklık çıkınca "duraklat"; kendiliğinden sürmez. WebKit'in `<audio>` için kurduğu
  kendi kartına aynı bilgi `navigator.mediaSession`'dan yazılır; aynı komut iki yoldan gelirse sayfaya bir kez gider.

## Derleme

- Proje dosyası `project.yml`'den üretilir (XcodeGen): `brew install xcodegen && xcodegen generate`.
- Her `main` gönderiminde GitHub Actions (`xcode-27`) birim testlerini çalıştırır, uygulamayı iPhone ve iPad
  simülatöründe açar; ekran görüntüleri ve ölçümler `ci-sonuc` dalına yazılır (son 3 çalışma).
- TestFlight: Actions › TestFlight › Run workflow. Tek gizli bilgi GitHub › Settings › Secrets › Actions'taki
  `ASC_KEY_P8`: App Store Connect API anahtarının (LiveInk'le ortak, Key ID 3PPZUPZCW7) dosyasının içi.
  Team ID, Key ID ve Issuer ID gizli değil, `testflight.yml`'de. Gizli bilgiler depoya yazılmaz.
- Bildirimler için ikinci gizli bilgi `FIREBASE_IOS_PLIST`: Firebase › Readcrew › iOS uygulamasının
  `GoogleService-Info.plist`'i (dosyanın kendisi ya da base64'ü). Depo herkese açık olduğu için dosya depoda durmaz;
  `araclar/firebase-ayari.sh` derlemede yazar ve denetler (içerik çıktıya yazılmaz).
- Uygulama kimliğinin yetenekleri: Actions › Mağaza › `yetenek` (bildirim kapalıysa açar).
