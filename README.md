# Tetik Display

**🇹🇷 Türkçe** · [🇬🇧 English](#-english)

Mac ekranını **USB-C kablo** ile iPad'e aktaran, Duet Display / Sidecar benzeri, ücretsiz ve açık kaynak bir uygulama.

- 🖥️ **İkinci ekran:** iPad, Mac'e takılmış ikinci bir monitör gibi çalışır (istersen ana ekran da yapılabilir)
- 🪞 **Ayna modu:** Mac ekranının aynısını iPad'de gösterir
- 👆 **Dokunmatik:** dokun = tık, basılı tut = sağ tık, sürükle, iki parmakla kaydır
- ✏️ **Apple Pencil:** baskı ve eğim desteği (Photoshop, Krita, Affinity gibi tablet destekli programlarda)
- 🔌 **Otomatik:** Mac açılınca başlar, iPad takılınca görüntü kendiliğinden gelir
- ⚡ Donanımsal H.264, düşük gecikme, Wi-Fi gerekmez

---

## Gereksinimler

| | |
|---|---|
| Mac | Apple Silicon (M1 ve sonrası), **macOS 27** veya üstü |
| Xcode | **27.2** veya üstü (Xcode → Settings → Components → **iOS** platformu yüklü olmalı) |
| iPad | iPadOS 17 veya üstü |
| Kablo | Veri aktarımı yapabilen bir USB-C kablo (sadece şarj kablosu olmaz) |
| Hesap | Ücretsiz bir Apple ID yeterli |

---

## Kurulum (yaklaşık 5 dakika)

### 1. İndir
Bu sayfanın üstündeki yeşil **Code** düğmesi → **Download ZIP** → indirilen zip'e çift tıklayıp aç.

### 2. Mac uygulamasını kur
1. Klasördeki **`TetikDisplay.xcodeproj`** dosyasına çift tıkla, Xcode'da açılır.
2. Sol üstte **TetikDisplay** projesine tıkla → **Signing & Capabilities** sekmesi → **Team** kısmından kendi Apple ID'ni seç.
   *(Listede yoksa "Add Account" ile Apple ID'nle giriş yap.)*
3. Üstteki hedef **My Mac** olsun → **▶️ (Run)** düğmesine bas.
4. İlk açılışta macOS iki izin ister, **ikisini de ver**:
   - **Ekran ve Sistem Ses Kaydı** (ekranı yakalamak için)
   - **Erişilebilirlik** (dokunmatik ve kalem için)

   İzinleri verdikten sonra uygulamayı kapatıp tekrar aç.
5. Uygulama sağ üstteki **menü çubuğunda bir iPad simgesi** olarak çalışır (Dock'ta görünmez).

**Kalıcı kurulum (önerilir):** Xcode'da *Product → Show Build Folder in Finder → Products → Debug* klasöründeki **TetikDisplay** uygulamasını **Uygulamalar** klasörüne kopyala ve oradan aç. Menüden *"Mac açılınca otomatik başlat"* açık olsun. Artık Xcode'a gerek yok.

### 3. iPad uygulamasını kur
1. iPad'i kabloyla Mac'e tak, iPad'de **"Bu bilgisayara güven"** de.
2. iPad'de **Ayarlar → Gizlilik ve Güvenlik → Geliştirici Modu**'nu aç (iPad yeniden başlar, açılınca onayla).
3. **`TetikDisplayPad/TetikDisplayPad.xcodeproj`** dosyasını Xcode'da aç.
4. **Signing & Capabilities → Team** kısmından yine kendi Apple ID'ni seç.
5. Üstteki cihaz listesinden **iPad'ini** seç → **▶️ (Run)**.
6. İlk seferde iPad "güvenilmeyen geliştirici" der: **Ayarlar → Genel → VPN ve Cihaz Yönetimi** → kendi Apple ID'n → **Güven**.

### 4. Kullan
iPad'de **Tetik Display** uygulamasını aç. Kablo takılıyken birkaç saniye içinde görüntü gelir. 🎉

---

## Kullanım

**Menü çubuğundaki iPad simgesi:**
- **İkinci ekran / Ayna:** mod seçimi
- **iPad'i ana ekran yap:** menü çubuğu ve Dock iPad'e geçer
- **Mac açılınca otomatik başlat**

**Parmakla:**
| Hareket | Mac'te |
|---|---|
| Dokun | Sol tık |
| Hızlı iki dokunuş | Çift tık |
| Dokun ve sürükle | Tutup sürükleme / yazı seçme |
| Basılı tut (yarım saniye) | Sağ tık |
| İki parmakla kaydır | Sayfa kaydırma |

**Apple Pencil ile:** Kalem değince çizer / tıklar; baskı ve eğim Mac'e gider. Kalemi havada gezdirince (destekleyen iPad'lerde) imleç takip eder.

---

## İpuçları

- **iPad uygulaması kablo takılınca kendiliğinden açılsın:** iPad'de *Kestirmeler → Otomasyon → + → Şarj Aleti → Bağlandığında → Hemen Çalıştır → Uygulamayı Aç → Tetik Display*.
- **Mac'e monitör bağlı değilse** iPad otomatik olarak ana ekran olur.
- **Ekranların yerleşimi:** *Sistem Ayarları → Ekranlar*'da "Tetik Display (iPad)" ekranını sürükleyerek sağa / sola alabilirsin.

---

## Bilinen sınırlamalar

- **7 gün kuralı:** Ücretsiz Apple ID ile yüklenen iPad uygulaması 7 gün sonra açılmaz. iPad'i takıp Xcode'dan tekrar **▶️ Run** demen yeterli. (Ücretli Apple Developer hesabıyla süre 1 yıl.)
- **Gizli API:** İkinci ekran özelliği macOS'un belgelenmemiş `CGVirtualDisplay` API'sini kullanır (BetterDisplay, DeskPad gibi). Bu yüzden App Store'a giremez ve ileride bir macOS güncellemesi bozabilir.
- **App Sandbox kapalı:** USB üzerinden iPad'e bağlanmak (`usbmuxd`) için gerekli.
- **Ekransız Mac mini:** Hiç monitör takılı değilse oturum açılmadan uygulama başlayamaz. *Otomatik giriş* gerekir (FileVault kapalı olmalı, güvenliği düşürür).
- İki parmakla yakınlaştırma (pinch) henüz yok.

## Sorun giderme

| Sorun | Çözüm |
|---|---|
| iPad'de görüntü gelmiyor | Mac'te menü çubuğunda iPad simgesi var mı? iPad'de uygulama açık mı? Kabloyu çıkarıp tak. |
| Siyah ekran / "izin gerekli" | *Sistem Ayarları → Gizlilik ve Güvenlik → Ekran ve Sistem Ses Kaydı* → TetikDisplay açık olsun, uygulamayı yeniden başlat. |
| Dokunuşlar çalışmıyor | *Gizlilik ve Güvenlik → Erişilebilirlik* → TetikDisplay açık olsun. |
| Xcode "Signing requires a development team" diyor | *Signing & Capabilities → Team* kısmından Apple ID'ni seç. |
| Xcode "iOS 27.x is not installed" diyor | *Xcode → Settings → Components* → iOS → **Get**. |
| iPad uygulaması açılmıyor | 7 gün dolmuştur, Xcode'dan tekrar yükle. |

---

## Nasıl çalışıyor?

```
MAC                                              iPAD
CGVirtualDisplay (sanal monitör)
  → ScreenCaptureKit (ekran yakalama)
  → VideoToolbox H.264 (donanım kodlama)
  → usbmuxd ──── USB-C kablo, TCP port 7777 ────► NWListener
                                                   → AVSampleBufferDisplayLayer
CGEvent (fare / tablet olayları) ◄─── dokunuş & kalem ─── UITouch
```

| Dosya | Görevi |
|---|---|
| `TetikDisplay/StreamController.swift` | Tüm akışı ve menü ayarlarını yönetir |
| `TetikDisplay/VirtualDisplay.swift` | Sanal ekranı oluşturur, ana ekran yapar |
| `TetikDisplay/ScreenCapturer.swift` | Ekran yakalama |
| `TetikDisplay/VideoEncoder.swift` | H.264 kodlama |
| `TetikDisplay/USBMux.swift` | iPad'e USB üzerinden bağlanma |
| `TetikDisplay/DeviceLink.swift` | Bağlantı, yeniden deneme, paket gönderme |
| `TetikDisplay/InputInjector.swift` | Dokunuş ve kalemi fare / tablet olayına çevirir |
| `TetikDisplayPad/…/StreamReceiver.swift` | iPad'de bağlantıyı dinler |
| `TetikDisplayPad/…/H264Renderer.swift` | Görüntüyü çözer ve gösterir |
| `TetikDisplayPad/…/ContentView.swift` | Ekran, dokunmatik ve kalem algılama |

Katkılar memnuniyetle karşılanır. Hata bulursan ya da önerin varsa **Issues** kısmından yazabilirsin.

---
---

## 🇬🇧 English

[🇹🇷 Türkçe](#tetik-display) · **🇬🇧 English**

A free, open-source app that turns your iPad into a **wired (USB-C) display** for your Mac, similar to Duet Display or Sidecar.

- 🖥️ **Extended display:** the iPad acts like a second monitor plugged into your Mac (it can also be made the main display)
- 🪞 **Mirror mode:** shows the same screen as your Mac
- 👆 **Touch:** tap = click, press and hold = right-click, drag, two-finger scroll
- ✏️ **Apple Pencil:** pressure and tilt (in tablet-aware apps like Photoshop, Krita, Affinity)
- 🔌 **Automatic:** starts when your Mac starts, video begins as soon as the iPad is plugged in
- ⚡ Hardware H.264, low latency, no Wi-Fi needed

---

## Requirements

| | |
|---|---|
| Mac | Apple Silicon (M1 or later), **macOS 27** or later |
| Xcode | **27.2** or later (Xcode → Settings → Components → **iOS** platform installed) |
| iPad | iPadOS 17 or later |
| Cable | A USB-C cable that supports data (charge-only cables won't work) |
| Account | A free Apple ID is enough |

---

## Setup (about 5 minutes)

### 1. Download
Click the green **Code** button at the top of this page → **Download ZIP** → double-click the zip to extract it.

### 2. Install the Mac app
1. Double-click **`TetikDisplay.xcodeproj`** to open it in Xcode.
2. Click the **TetikDisplay** project at the top left → **Signing & Capabilities** → under **Team**, choose your own Apple ID.
   *(If it isn't listed, use "Add Account" to sign in.)*
3. Make sure the run destination is **My Mac** → press **▶️ (Run)**.
4. On first launch macOS asks for two permissions. **Grant both:**
   - **Screen & System Audio Recording** (to capture the screen)
   - **Accessibility** (for touch and Pencil input)

   Then quit and reopen the app.
5. The app lives in the **menu bar as an iPad icon** (it doesn't appear in the Dock).

**Permanent install (recommended):** in Xcode choose *Product → Show Build Folder in Finder → Products → Debug*, copy **TetikDisplay** to your **Applications** folder and open it from there. Make sure *"Launch at login"* is on in the menu. You won't need Xcode after that.

### 3. Install the iPad app
1. Connect the iPad to the Mac with the cable and tap **"Trust This Computer"** on the iPad.
2. On the iPad, turn on **Settings → Privacy & Security → Developer Mode** (the iPad restarts; confirm when it comes back).
3. Open **`TetikDisplayPad/TetikDisplayPad.xcodeproj`** in Xcode.
4. Under **Signing & Capabilities → Team**, choose your Apple ID again.
5. Pick **your iPad** from the device list at the top → **▶️ (Run)**.
6. The first time, the iPad will say "Untrusted Developer": go to **Settings → General → VPN & Device Management** → your Apple ID → **Trust**.

### 4. Use it
Open **Tetik Display** on the iPad. With the cable plugged in, the picture appears within a few seconds. 🎉

---

## Usage

**iPad icon in the menu bar:**
- **Extend / Mirror:** pick the mode (the menu labels are in Turkish: *İkinci ekran* = Extend, *Ayna* = Mirror)
- **Use iPad as main display** (*iPad'i ana ekran yap*): moves the menu bar and Dock to the iPad
- **Launch at login** (*Mac açılınca otomatik başlat*)

**With your finger:**
| Gesture | On the Mac |
|---|---|
| Tap | Left click |
| Quick double tap | Double click |
| Tap and drag | Click-drag / select text |
| Press and hold (half a second) | Right click |
| Two-finger swipe | Scroll |

**With Apple Pencil:** touching draws or clicks; pressure and tilt are sent to the Mac. Hovering (on supported iPads) moves the cursor.

---

## Tips

- **Open the iPad app automatically when plugged in:** on the iPad, *Shortcuts → Automation → + → Charger → Is Connected → Run Immediately → Open App → Tetik Display*.
- **If no monitor is connected to the Mac,** the iPad automatically becomes the main display.
- **Display arrangement:** in *System Settings → Displays*, drag the "Tetik Display (iPad)" display left or right.

---

## Known limitations

- **7-day rule:** iPad apps installed with a free Apple ID stop opening after 7 days. Just plug in the iPad and press **▶️ Run** in Xcode again. (With a paid Apple Developer account it lasts 1 year.)
- **Private API:** the extended-display feature uses macOS's undocumented `CGVirtualDisplay` API (like BetterDisplay and DeskPad). That's why it can't be on the App Store, and a future macOS update could break it.
- **App Sandbox is off:** required to talk to the iPad over USB (`usbmuxd`).
- **Headless Mac mini:** with no monitor attached, the app can't start before you log in. You'd need *automatic login* (FileVault must be off, which lowers security).
- Pinch-to-zoom isn't supported yet.

## Troubleshooting

| Problem | Fix |
|---|---|
| No picture on the iPad | Is the iPad icon in the Mac's menu bar? Is the iPad app open? Unplug and replug the cable. |
| Black screen / "permission needed" | *System Settings → Privacy & Security → Screen & System Audio Recording* → enable TetikDisplay, then restart the app. |
| Touch doesn't work | *Privacy & Security → Accessibility* → enable TetikDisplay. |
| Xcode says "Signing requires a development team" | Choose your Apple ID under *Signing & Capabilities → Team*. |
| Xcode says "iOS 27.x is not installed" | *Xcode → Settings → Components* → iOS → **Get**. |
| The iPad app won't open | The 7 days have passed; reinstall from Xcode. |

---

## How it works

```
MAC                                              iPAD
CGVirtualDisplay (virtual monitor)
  → ScreenCaptureKit (screen capture)
  → VideoToolbox H.264 (hardware encoding)
  → usbmuxd ──── USB-C cable, TCP port 7777 ────► NWListener
                                                   → AVSampleBufferDisplayLayer
CGEvent (mouse / tablet events) ◄─── touch & Pencil ─── UITouch
```

| File | What it does |
|---|---|
| `TetikDisplay/StreamController.swift` | Runs the whole pipeline and the menu settings |
| `TetikDisplay/VirtualDisplay.swift` | Creates the virtual display, makes it the main display |
| `TetikDisplay/ScreenCapturer.swift` | Screen capture |
| `TetikDisplay/VideoEncoder.swift` | H.264 encoding |
| `TetikDisplay/USBMux.swift` | Connects to the iPad over USB |
| `TetikDisplay/DeviceLink.swift` | Connection, reconnects, sending packets |
| `TetikDisplay/InputInjector.swift` | Turns touch and Pencil into mouse / tablet events |
| `TetikDisplayPad/…/StreamReceiver.swift` | Listens for the Mac on the iPad |
| `TetikDisplayPad/…/H264Renderer.swift` | Decodes and shows the video |
| `TetikDisplayPad/…/ContentView.swift` | The screen, plus touch and Pencil handling |

Contributions are welcome. If you find a bug or have an idea, please open an **Issue**.

---

## Yasal not / Disclaimer

Bu proje Apple Inc. ile bağlantılı değildir ve Apple tarafından onaylanmamıştır. iPad, Mac, macOS, iPadOS, Apple Pencil ve Sidecar, Apple Inc.'in ticari markalarıdır. Duet Display, Duet Inc.'in ticari markasıdır.

This project is not affiliated with or endorsed by Apple Inc. iPad, Mac, macOS, iPadOS, Apple Pencil and Sidecar are trademarks of Apple Inc. Duet Display is a trademark of Duet, Inc.

---

## Lisans / License

[MIT](LICENSE). Dilediğin gibi kullanabilir, değiştirebilir ve paylaşabilirsin. / Free to use, modify and share.
