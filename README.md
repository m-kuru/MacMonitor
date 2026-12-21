# MacMonitor

Apple silicon (M serisi) Mac'ler için menü çubuğunda çalışan, Liquid Glass tasarımlı küçük bir sistem monitörü.

Menü çubuğundaki nabız ikonu CPU sıcaklığına göre yeşilden kırmızıya renk değiştirir. İkona tıklayınca açılan panelde şunlar var:

- Anlık işlemci kullanımı ve son 60 saniyenin grafiği
- En çok CPU ve en çok bellek kullanan 3 uygulama
- CPU sıcaklığı ve sistemin termal durumu
- Bellek ve disk doluluğu
- Ağ indirme ve yükleme hızı
- Açık kalma süresi

Sağ üstteki **⋯** menüsünden:

- **Girişte aç:** Mac'e giriş yapınca uygulama otomatik başlar.
- **Bildirim gönder:** Sıcaklık bildirimlerini açar veya kapatır.
- **Uyarı sınırı:** 60–90 °C arasında seçilir (varsayılan 80 °C). Sıcaklık bu sınıra ulaşınca bir bildirim, sınırın 10 °C üstüne çıkınca ikinci bir bildirim gelir. Sıcaklık 30 saniye boyunca sınırın 3 °C altında kaldıktan sonra uyarılar yeniden kurulur.

## Gereksinimler

- Apple silicon Mac (M1, M2, M3, M4 ve sonrası)
- macOS 13 Ventura veya sonrası (Liquid Glass görünümü macOS 26 ve sonrasında; önceki sürümlerde aynı düzen yarı saydam kartlarla gelir)

## Kurulum

### Hazır paketi indirerek (önerilen)

1. [Releases](../../releases/latest) sayfasından en son `MacMonitor-x.y.dmg` dosyasını indirin.
2. DMG'yi açın ve açılan pencerede **MacMonitor** simgesini yanındaki **Applications** klasörüne sürükleyin.
3. Uygulamayı açın. macOS ilk açılışta "doğrulanamadı" uyarısı verip uygulamayı engeller.
4. **Sistem Ayarları › Gizlilik ve Güvenlik** sayfasının en altına inin ve MacMonitor için **Yine de Aç**'a tıklayın, ardından onaylayın.

Bu uyarı yalnızca ilk açılışta çıkar. Sebebi, uygulamanın ücretli bir Apple Developer sertifikası yerine yerel (ad-hoc) imzayla imzalanmış olması. Terminal kullanıyorsanız 3. ve 4. adımlar yerine şu komutu çalıştırabilirsiniz:

```bash
xattr -dr com.apple.quarantine "/Applications/MacMonitor.app"
```

Uygulama Dock'ta görünmez, yalnızca menü çubuğunda çalışır.

### Kaynaktan derleyerek

Xcode ya da Xcode Command Line Tools (`xcode-select --install`) gerekir.

```bash
git clone <depo-adresi>
cd MacMonitor
./Scripts/build-app.sh
```

Script, proje klasöründe `MacMonitor.app` paketini oluşturur. Paketi `/Applications` klasörüne taşıyıp açın. Kendi derlediğiniz kopyada güvenlik uyarısı çıkmaz.

### Girişte açılma

**⋯ › Girişte aç** seçeneğini, uygulamayı `/Applications` klasörüne taşıdıktan sonra açın. macOS izin isterse Sistem Ayarları › Genel › Giriş Öğeleri'nden onaylayın.

## Sıcaklık ölçümü hakkında

Menü çubuğunda ve panelde CPU çekirdek sensörlerinin en yükseği gösterilir. Sensör anahtarları her çip neslinde farklı olduğu için uygulama çipi tanır ve ona ait listeyi okur:

- **M1, M2, M4, M5** (Pro/Max/Ultra dahil) ve **M3 Pro/Max/Ultra:** [Stats](https://github.com/exelban/stats) projesindeki listeler
- **M3 (temel model):** [iSMC](https://github.com/dkorunic/iSMC) projesindeki liste

Çip tanınmazsa ya da beklenen sensörler bulunamazsa uygulama, her Apple silicon çipte bulunan `PMU tdie` sensörlerini okur. Bu sensörler çekirdek sıcaklığından birkaç derece düşük ölçebilir.

Bu değerler macOS'in belgelenmemiş arayüzleriyle okunur. İleride bir macOS sürümünde bu arayüzler değişirse uygulama çalışmaya devam eder, yalnızca sıcaklık "Veri yok" olarak görünür.

## Gizlilik

Uygulama hiçbir veriyi bir yere göndermez, internete bağlanmaz ve analiz verisi toplamaz. Bütün ölçümler yerel olarak yapılır. Uygulama sıralaması yalnızca panel açıkken hesaplanır.

## Geliştirme

```bash
swift build          # derle
./Scripts/test.sh    # testleri çalıştır
./Scripts/build-app.sh  # .app paketini oluştur
./Scripts/release.sh    # GitHub sürümü için dist/ altına DMG oluştur
```

## Lisans

[MIT](LICENSE)
