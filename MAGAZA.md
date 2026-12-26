# Mağaza bilgileri (App Store Connect)

LiveInk'teki yolun aynısı: bilgiler `magaza/bilgiler.json`'da, yükleme GitHub Actions'tan (Linux makinesi, ucuz).

| Alan | Değer |
|---|---|
| App Store adı | Readcrew (TR ve EN) |
| Alt başlık | TR `Oku, anla, dinle; birlikte oku` · EN `Read and understand, together` |
| Kategori | Kitaplar (birincil), Eğitim (ikincil) |
| Fiyat / ülkeler | Ücretsiz · Çin anakarası hariç (AIGC beyanı ve güvenlik değerlendirmesi istiyor) |
| Paket kimliği | `app.readcrew.ios` (`project.yml` › `READCREW_KIMLIK`) · Apple ID 6852259565 |
| Gizlilik politikası | https://readcrew.app/gizlilik · EN https://readcrew.app/privacy (destek adresi de bu sayfalar) |
| Yayın | Onaylanınca kendiliğinden (`AFTER_APPROVAL`) |

## Nasıl güncellenir
- Metinler, kategori, yaş, fiyat, ülkeler, inceleme notu: `magaza/bilgiler.json` → Actions › **Mağaza** › `islem=yaz`
  (ekran görüntüleri de gidecekse `ekran=<ci-sonuc klasörü>`). Durumu okumak: `islem=oku`. Göndermek: `islem=gonder`,
  `derleme=<no>`.
- Mağaza derlemesi: Actions › **TestFlight** › `incelenebilir=NO`. Deneme derlemesi `YES`.
- Web'den (Ramis ile): uygulama gizliliği (App Privacy), deneme hesabının kullanıcı adı ve şifresi (yalnız App Store
  Connect'te, depoya yazılmaz). AB satıcı (DSA) durumu hesap düzeyinde: LiveInk için "Tacirim" verildi.

## Notlar
- iOS'ta yerel bildirim yok: açıklamadan "günlük hatırlatma bildirimi" çıkarıldı; bildirim gelince geri eklenir.
- Açıklamaya "ekran kilitliyken de dinle" eklendi (arka plan sesi).
