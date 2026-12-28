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
- **Ses kapalı uyarısı** (1.1): telefonun sesi tamamen kısıkken sayfa bir şey çalmaya başlarsa (dinleme, kelime sesi,
  sesli mesaj, cihazın konuşması) üstte "Sesin kapalı" bandı çıkar; ses açılınca, dokununca ya da 4,5 sn sonra kaybolur,
  ses hâlâ kapalıysa en çok 15 sn'de bir. Sitede değişiklik yok: kabuğun kendi betiği `HTMLMediaElement.play` ve
  `speechSynthesis.speak` çağrılarını haber verir (`SesUyarisi.swift`).
- **Arka plan sesi:** `UIBackgroundModes › audio`; sesli dinleme ekran kilitliyken ve başka uygulamaya geçince de sürer.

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
