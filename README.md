<p align="center">
  <img src="docs/hero.png" alt="Tetik Display" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-27+-black" alt="macOS 27+">
  <img src="https://img.shields.io/badge/iPadOS-17+-black" alt="iPadOS 17+">
  <img src="https://img.shields.io/badge/Swift-orange?logo=swift" alt="Swift">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT">
</p>

<p align="center">
  <b>🇹🇷 iPad'ini USB-C kabloyla Mac'e ikinci ekran yap. Ücretsiz ve açık kaynak.</b><br>
  🇬🇧 Turn your iPad into a wired second display for your Mac. Free and open source.
</p>

<p align="center">
  <img src="docs/menu.png" width="49%" alt="Menü paneli / Menu bar panel">
  <img src="docs/gestures.png" width="49%" alt="Dokunmatik / Touch">
</p>

## ✨ Özellikler · Features

- 🖥️ **İkinci ekran / ayna** · Extended or mirrored display
- 👆 **Dokunmatik** · Touch: tap, hold, drag, two-finger scroll
- ✏️ **Apple Pencil**: baskı + eğim · pressure + tilt
- ⌨️ **Klavye**: iPad'e bağlı klavye Mac'e yazar · Keyboard attached to the iPad types on the Mac
- 🔌 **Tak, çalışsın** · Plug in and it just works, no Wi-Fi needed

## 🆚 Karşılaştırma · Comparison

| | **Tetik Display** | Duet Display | Sidecar |
|---|:---:|:---:|:---:|
| Ücretsiz · Free | ✅ | ❌ (ücretli · paid) | ✅ |
| Açık kaynak · Open source | ✅ | ❌ | ❌ |
| USB-C kablo · Wired | ✅ | ✅ | ✅ |
| Aynı Apple ID gerekmez · No shared Apple ID needed | ✅ | ✅ | ❌ |
| Apple Pencil baskı · pressure | ✅ | ✅ | ✅ |

## 🚀 Kurulum · Setup

> Gerekenler / Requirements: Mac (Apple Silicon, macOS 27+), iPad (iPadOS 17+), veri destekli USB-C kablo / data USB-C cable

### ⚡ Hızlı kurulum (Xcode gerekmez) · Quick install (no Xcode)

**Mac**
1. [Releases](https://github.com/defat12/tetik-display/releases/latest) sayfasından `TetikDisplay-macOS.zip` indir, aç, `TetikDisplay`'i **Uygulamalar / Applications**'a sürükle
2. İlk açılışta macOS uyarı verir (uygulama Apple tarafından imzalı değil) · macOS will warn on first launch (app isn't notarized):
   *Sistem Ayarları / System Settings → Gizlilik ve Güvenlik / Privacy & Security → yine de aç / Open Anyway*
   <br>ya da Terminal / or Terminal: `xattr -dr com.apple.quarantine /Applications/TetikDisplay.app`
3. **İzinler** · Permissions: *Ekran Kaydı / Screen Recording* + *Erişilebilirlik / Accessibility*

**iPad**
1. Aynı sayfadan `TetikDisplayPad.ipa` indir · Download `TetikDisplayPad.ipa`
2. [Sideloadly](https://sideloadly.io) veya [AltStore](https://altstore.io) ile kendi Apple ID'nle iPad'e yükle · Install with your own Apple ID
3. iPad'de *Ayarlar → Genel → VPN ve Aygıt Yönetimi* → geliştiriciye güven / trust the developer; *Geliştirici Modu / Developer Mode* açık olmalı
4. Uygulamayı aç, kabloyu tak 🎉 · Open the app and plug in

> ⚠️ Her yeni sürümde Mac izinlerini (Ekran Kaydı, Erişilebilirlik) yeniden vermen gerekebilir · You may need to re-grant permissions after each update.

<details>
<summary><b>🛠 Kaynaktan derle (Xcode 27.2+) · Build from source</b></summary>

1. **Code → Download ZIP**
2. **Mac:** `TetikDisplay.xcodeproj` aç / open → **Signing & Capabilities → Team** = Apple ID'n / your Apple ID → **▶️ Run**
3. **iPad:** *Geliştirici Modu / Developer Mode* aç → `TetikDisplayPad/TetikDisplayPad.xcodeproj` → Team seç → iPad'ini seç / pick your iPad → **▶️ Run**
4. İzinleri ver, iPad'de uygulamayı aç, kabloyu tak 🎉 · Grant permissions, open the app on the iPad, plug in
5. **Kalıcı kurulum** · Permanent install: *Product → Show Build Folder in Finder → Products/Debug* → `TetikDisplay`'i **Uygulamalar / Applications**'a kopyala
</details>

<details>
<summary><b>💡 İpuçları · Tips</b></summary>

- **Ana ekran yap** · Make it the main display: menü çubuğu simgesi → *iPad'i ana ekran yap*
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

`CGVirtualDisplay` (sanal monitör) → `ScreenCaptureKit` → `VideoToolbox` H.264 → `usbmuxd` (USB-C) → iPad `AVSampleBufferDisplayLayer`.
Dokunuşlar geri `CGEvent` olarak gelir · Touches come back as `CGEvent`s.
Mac ve iPad'in paylaştığı paket biçimi `TetikProtocol/` yerel Swift paketinde · The shared packet format lives in the local `TetikProtocol/` Swift package (`cd TetikProtocol && swift test`).
</details>

## ⚠️ Bilinmesi gerekenler · Good to know

- Ücretsiz Apple ID'de iPad uygulaması **7 günde bir** yeniden yüklenmeli · With a free Apple ID, reinstall the iPad app every 7 days
- ⌘Tab, ⌘Boşluk, ⌘H ve 🌐 tuşunu iPadOS kendisi alır, Mac'e gitmez · iPadOS keeps ⌘Tab, ⌘Space, ⌘H and the 🌐 key for itself
- Sanal ekran için Apple'ın belgelenmemiş API'si kullanılır, App Store'da yok · Uses an undocumented Apple API, so it's not on the App Store

<sub>Görseller temsilidir · Images are illustrations. Bu proje Apple Inc. ile bağlantılı değildir; iPad, Mac, Apple Pencil ve Sidecar Apple Inc.'in ticari markalarıdır. · Not affiliated with Apple Inc.; iPad, Mac, Apple Pencil and Sidecar are trademarks of Apple Inc.</sub>

**Lisans · License:** [MIT](LICENSE)
