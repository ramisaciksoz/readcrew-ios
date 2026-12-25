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

## Derleme

- Proje dosyası `project.yml`'den üretilir (XcodeGen): `brew install xcodegen && xcodegen generate`.
- Her `main` gönderiminde GitHub Actions (`xcode-27`) birim testlerini çalıştırır, uygulamayı iPhone ve iPad
  simülatöründe açar; ekran görüntüleri ve ölçümler `ci-sonuc` dalına yazılır (son 3 çalışma).
- TestFlight: Actions › TestFlight › Run workflow. GitHub › Settings › Secrets › Actions'ta `APPLE_TEAM_ID`,
  `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` olmalı. Gizli bilgiler depoya yazılmaz.
