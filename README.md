<p align="center">
  <img src="docs/logo/tetik-display-icon.png" alt="Tetik Display logosu" width="128">
</p>

<p align="center">
  <img src="docs/hero.png" alt="Tetik Display" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-27+-black" alt="macOS 27+">
  <img src="https://img.shields.io/badge/iPadOS-17+-black" alt="iPadOS 17+">
  <img src="https://img.shields.io/badge/iOS-17+-black" alt="iOS 17+">
  <img src="https://img.shields.io/badge/Swift-orange?logo=swift" alt="Swift">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT">
</p>

<p align="center">
  <b>🇹🇷 iPad'ini ya da iPhone'unu kabloyla veya Wi‑Fi ile Mac'e ikinci ekran yap. Ücretsiz ve açık kaynak.</b><br>
  🇬🇧 Turn your iPad or iPhone into a wired or wireless second display for your Mac. Free and open source.
</p>

<p align="center">
  <img src="docs/menu.png" width="49%" alt="Menü paneli / Menu bar panel">
  <img src="docs/gestures.png" width="49%" alt="Dokunmatik / Touch">
</p>

## ✨ Özellikler · Features

- 🖥️ **İkinci ekran / ayna** · Extended or mirrored display
- 📱 **iPad ve iPhone** · Works on iPad and iPhone (yatay ve dikey · landscape and portrait)
- 🔌 **Kablo ya da 📶 Wi‑Fi** · Wired (USB-C / Lightning) or wireless; kablo takılıysa kablo seçilir · cable wins when plugged in
- 🧩 **Birden fazla cihaz** · Several iPads/iPhones at once, each a separate display
- 🎚️ **Kalite ayarları** · Quality: Retina / daha fazla alan · more space, 30/60/120 FPS (ProMotion), H.264 / HEVC, bit hızı · bitrate
- 🧠 **Uyarlanabilir kalite** · Adaptive bitrate when the link can't keep up
- 📍 **Ekran konumu** · Place the display left / right / above / below
- 👆 **Dokunmatik, trackpad, sadece kalem** · Touch, trackpad and pencil-only modes
- ✏️ **Apple Pencil**: baskı + eğim, çift dokunma / sıkma = kısayol · pressure + tilt, double-tap / squeeze shortcuts
- ⌨️ **Klavye + kısayol çubuğu** · Keyboard and a shortcut bar (⌘ ⌥ ⌃ ⇧, geri al · undo, kopyala · copy, Mission Control…)
- 📊 **Bilgi rozeti** · Stats overlay: fps, Mbit/s, gecikme · latency, pil · battery on the Mac menu
- 🔊 **Ses** · Audio: Ses ayarlarında **"Tetik Display"** çıkışı; Mac'in sesi iPad/iPhone'dan çalar · a "Tetik Display" output device plays your Mac's sound on the iPad/iPhone
- 🔋 **Düşük güç modu** · Low Power Mode on the device drops to 30 FPS automatically

## 🆚 Karşılaştırma · Comparison

| | **Tetik Display** | Duet Display | Sidecar |
|---|:---:|:---:|:---:|
| Ücretsiz · Free | ✅ | ❌ (ücretli · paid) | ✅ |
| Açık kaynak · Open source | ✅ | ❌ | ❌ |
| USB-C kablo · Wired | ✅ | ✅ | ✅ |
| Wi‑Fi · Wireless | ✅ | ✅ | ✅ |
| iPhone | ✅ | ✅ | ❌ |
| Birden fazla cihaz · Multiple devices | ✅ | ✅ | ❌ |
| Aynı Apple ID gerekmez · No shared Apple ID needed | ✅ | ✅ | ❌ |
| Apple Pencil baskı · pressure | ✅ | ✅ | ✅ |

## 🚀 Kurulum · Setup

> Gerekenler / Requirements: Mac (Apple Silicon, macOS 27+), iPad (iPadOS 17+) ya da / or iPhone (iOS 17+), veri destekli kablo ya da aynı Wi‑Fi ağı / a data cable or the same Wi‑Fi network

### ⚡ Hızlı kurulum (Xcode gerekmez) · Quick install (no Xcode)

**Mac**
1. [Releases](https://github.com/defat12/tetik-display/releases/latest) sayfasından `TetikDisplay-macOS.zip` indir, aç, `TetikDisplay`'i **Uygulamalar / Applications**'a sürükle
2. İlk açılışta macOS uyarı verir (uygulama Apple tarafından imzalı değil) · macOS will warn on first launch (app isn't notarized):
   *Sistem Ayarları / System Settings → Gizlilik ve Güvenlik / Privacy & Security → yine de aç / Open Anyway*
   <br>ya da Terminal / or Terminal: `xattr -dr com.apple.quarantine /Applications/TetikDisplay.app`
3. **İzinler** · Permissions: *Ekran Kaydı / Screen Recording* + *Erişilebilirlik / Accessibility*

**iPad / iPhone**
1. Aynı sayfadan `TetikDisplayPad.ipa` indir · Download `TetikDisplayPad.ipa`
2. [Sideloadly](https://sideloadly.io) veya [AltStore](https://altstore.io) ile kendi Apple ID'nle iPad'e yükle · Install with your own Apple ID
3. iPad'de *Ayarlar → Genel → VPN ve Aygıt Yönetimi* → geliştiriciye güven / trust the developer; *Geliştirici Modu / Developer Mode* açık olmalı
4. Uygulamayı aç, kabloyu tak 🎉 · Open the app and plug in
5. **Ses için** · For audio: Mac menüsünde *Sesi iPad/iPhone'dan çal* → **Kur** (bir kez yönetici şifresi · admin password once). Kaynaktan derlediysen / from source: `AudioDriver/install.sh`
6. **Wi‑Fi için** · For Wi‑Fi: iki cihaz aynı ağda olsun, Mac'teki menüde cihazın yanındaki **Bağlan**'a bir kez bas · same network, press **Connect** once in the Mac menu

> ⚠️ Her yeni sürümde Mac izinlerini (Ekran Kaydı, Erişilebilirlik) yeniden vermen gerekebilir · You may need to re-grant permissions after each update.

<details>
<summary><b>🛠 Kaynaktan derle (Xcode 27.2+) · Build from source</b></summary>

**Tek komut · One command:** Xcode'a Apple ID'ni ekle, iPad'i kabloyla tak, sonra · add your Apple ID in Xcode, plug in the iPad, then:

```bash
scripts/kur.sh
```

Mac uygulamasını ses sürücüsüyle birlikte derleyip **Uygulamalar**'a koyar ve açar, iPad/iPhone uygulamasını da cihaza kurup açar · Builds the Mac app (with the audio driver) into Applications and opens it, and installs + opens the app on the cabled iPad/iPhone.

**Ücretsiz Apple hesabı · Free Apple ID:** iPad uygulamasının imzası 7 günde dolar. Kendiliğinden yenilensin diye bir kez · The iPad app's signature runs out after 7 days. To renew it automatically, run once:

```bash
scripts/otomatik-yenile.sh
```

Her gün 04:00'te bakar, 5 günden eskiyse yeniden kurar · Checks daily at 04:00 and reinstalls when older than 5 days. Kaldırmak için / remove: `scripts/otomatik-yenile.sh --kaldir`

Ya da Xcode ile elle · Or by hand in Xcode:

1. **Code → Download ZIP**
2. **Mac:** `TetikDisplay.xcodeproj` aç / open → **Signing & Capabilities → Team** = Apple ID'n / your Apple ID → **▶️ Run**
3. **iPad:** *Geliştirici Modu / Developer Mode* aç → `TetikDisplayPad/TetikDisplayPad.xcodeproj` → Team seç → iPad'ini seç / pick your iPad → **▶️ Run**
4. İzinleri ver, iPad'de uygulamayı aç, kabloyu tak 🎉 · Grant permissions, open the app on the iPad, plug in
5. **Kalıcı kurulum** · Permanent install: menü çubuğu simgesi → **Uygulamalar'a taşı** (ya da *Product → Show Build Folder in Finder → Products/Debug* → `TetikDisplay`'i **Uygulamalar / Applications**'a kopyala). Böylece Mac her açıldığında Tetik Display de kendiliğinden açılır · Menu bar icon → *Move to Applications*, so Tetik Display opens every time the Mac starts
</details>

<details>
<summary><b>💡 İpuçları · Tips</b></summary>

- **Ana ekran yap** · Make it the main display: menü çubuğu simgesi → *iPad/iPhone'u ana ekran yap*
- **Menü** · Menu on the device: **üç parmakla dokun** · three-finger tap (dokunma modu, kısayol çubuğu, Pencil, yön · touch mode, shortcut bar, Pencil, orientation)
- **iPhone'da** · On iPhone: *Trackpad* modu en rahatı · trackpad mode is the most comfortable
- **Çizim** · Drawing: *Sadece kalem* modu avuç içi dokunuşlarını yok sayar · pencil-only mode ignores your palm
- **Otomatik açılsın** · Auto-open on plug-in: *Kestirmeler / Shortcuts → Otomasyon / Automation → Şarj Aleti / Charger → Uygulamayı Aç / Open App*
</details>

<details>
<summary><b>🛠 Sorun giderme · Troubleshooting</b></summary>

| Sorun · Problem | Çözüm · Fix |
|---|---|
| Görüntü yok · No picture | iPad uygulaması açık mı, kabloyu çıkar-tak · Is the iPad app open? Replug |
| Siyah ekran · Black screen | *Ekran Kaydı / Screen Recording* izni → uygulamayı yeniden aç · grant, reopen |
| Dokunma çalışmıyor · Touch not working | *Erişilebilirlik / Accessibility* izni · grant |
| "Signing requires a team" | *Signing & Capabilities → Team* |
| iPad uygulaması açılmıyor · Won't open | Ücretsiz hesapta 7 gün dolmuş, tekrar ▶️ · Free account 7-day limit, run again |
</details>

<details>
<summary><b>⚙️ Nasıl çalışıyor · How it works</b></summary>

`CGVirtualDisplay` (sanal monitör) → `ScreenCaptureKit` → `VideoToolbox` H.264/HEVC → `usbmuxd` (kablo) ya da Bonjour + TCP (Wi‑Fi) → iPad/iPhone `AVSampleBufferDisplayLayer`.
Dokunuşlar geri `CGEvent` olarak gelir · Touches come back as `CGEvent`s.
Mac ve iPad'in paylaştığı paket biçimi `TetikProtocol/` yerel Swift paketinde · The shared packet format lives in the local `TetikProtocol/` Swift package (`cd TetikProtocol && swift test`).
</details>

## ⚠️ Bilinmesi gerekenler · Good to know

- Ücretsiz Apple ID'de iPad uygulaması **7 günde bir** yeniden yüklenmeli · With a free Apple ID, reinstall the iPad app every 7 days
- ⌘Tab, ⌘Boşluk, ⌘H ve 🌐 tuşunu iPadOS kendisi alır, Mac'e gitmez · iPadOS keeps ⌘Tab, ⌘Space, ⌘H and the 🌐 key for itself
- Sanal ekran için Apple'ın belgelenmemiş API'si kullanılır, App Store'da yok · Uses an undocumented Apple API, so it's not on the App Store
- Ses çıkışının Mac'te ses düzeyi yok; sesi iPad/iPhone'un düğmeleriyle ayarla · The audio output has no volume control on the Mac; use the device's buttons
- Ses sürücüsünü kaldırmak için · To remove the audio driver: `AudioDriver/install.sh --uninstall`
- Wi‑Fi'de görüntü şifrelenmeden gider; sadece güvendiğin ağlarda kullan · Wi‑Fi video is not encrypted; use it on networks you trust
- Mac ve iPad/iPhone uygulamaları aynı sürüm olmalı (2.0) · Keep the Mac and device apps on the same version

<sub>Görseller temsilidir · Images are illustrations. Bu proje Apple Inc. ile bağlantılı değildir; iPad, iPhone, Mac, Apple Pencil ve Sidecar Apple Inc.'in ticari markalarıdır; Duet Display kendi sahibinin markasıdır. · Not affiliated with Apple Inc.; iPad, iPhone, Mac, Apple Pencil and Sidecar are trademarks of Apple Inc.; Duet Display is a trademark of its owner.</sub>

**Lisans · License:** [MIT](LICENSE)
