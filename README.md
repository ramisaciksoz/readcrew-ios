# Readcrew: iPhone / iPad uygulaması

Readcrew'un canlı sitesini (https://readcrew.app/oku) tam ekran açan WebView kabuğu: Swift + WKWebView, LiveInk'in yolu.
Tek ek paket Google'ın iOS giriş kitaplığı (GoogleSignIn-iOS, Swift Package Manager).

- **Tek yer:** alan adı, uygulama kimliği ve Google'ın iOS istemcisi yalnız `project.yml`'de (`READCREW_*`).
- **Köprü** (`window.ReadcrewUygulama`, Android'le ortak ad ve biçim): `platform: "ios"`, `surum`, `simgeler`
  (Apple ve Google logoları, data: adresi), `googleGiris({ istemci })` → `{ id_token }`,
  `appleGiris()` → `{ id_token, nonce, ad?, code? }`, `disAc(adres)`, `bildirimJetonu()` (şimdilik `{ hata: "yok" }`).
  Hatada Promise reddedilmez: `{ hata: "iptal" | "yok" | "basarisiz", ayrinti? }`. Kullanıcı aracısının sonuna
  ` ReadcrewUygulama/<sürüm> (ios)` eklenir.
- **App-Bound Domains:** readcrew.app, www.readcrew.app, readfluent.duckdns.org (hizmet çalışanı, yani çevrimdışı
  okuma bunu ister). Öbür sitelere giden bağlantılar Safari'de açılır.
- **Site bağı:** `applinks:readcrew.app` (davet `/oku?davet=KOD`, grup `/oku?grup=KOD` uygulamada açılır).
- **İndirme:** `<a download>` ve blob: adresleri iner, paylaşma penceresi açılır (Dosyalar, Kitaplar, Fotoğraflar).
- **Arka plan sesi:** `UIBackgroundModes › audio`; sesli dinleme ekran kilitliyken ve başka uygulamaya geçince de sürer.

## Derleme

- Proje dosyası `project.yml`'den üretilir (XcodeGen): `brew install xcodegen && xcodegen generate`.
- Her `main` gönderiminde GitHub Actions (`xcode-27`) birim testlerini çalıştırır, uygulamayı iPhone ve iPad
  simülatöründe açar; ekran görüntüleri ve ölçümler `ci-sonuc` dalına yazılır (son 3 çalışma).
- TestFlight: Actions › TestFlight › Run workflow. Tek gizli bilgi GitHub › Settings › Secrets › Actions'taki
  `ASC_KEY_P8`: App Store Connect API anahtarının (LiveInk'le ortak, Key ID 3PPZUPZCW7) dosyasının içi.
  Team ID, Key ID ve Issuer ID gizli değil, `testflight.yml`'de. Gizli bilgiler depoya yazılmaz.
