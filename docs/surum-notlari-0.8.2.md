## BlessedLine 0.8.2

**Çoğu kişi için: [Kurulum programını indir](https://github.com/ugrqn/Blessed-Line-Net/releases/download/v0.8.2-preview/BlessedLine-0.8.2-Setup-x64.exe)** (64 bit Windows 10 ve 11)

- **Yedekle ve geri yükle.** **Ayarlar → Yedekle…** sayaçları, ayarları ve kullanım geçmişini tek dosyaya kaydeder, **Geri yükle…** onları geri getirir. Yedekte ağ adları, uygulama adları ve dosya yolları bulunur.
- **Olağandışı kullanım uyarısı.** Bir uygulama son bir saatte normalinden çok fazla veri kullanırsa bildirir. En az üç günlük geçmiş gerekir. **Ayarlar → Görünüm ve bildirimler** bölümünden kapatılabilir.
- **Sayaç kaybı düzeltildi.** Ayar dosyası bozulursa üzerine yazılmıyor, yanında `state.json.unreadable` adıyla saklanıyor.
- **Kota Wi-Fi’yi kapattıktan sonra** Wi-Fi’yi Windows’tan açarsan sayaç yeniden saymaya başlıyor. Bildirim alanından çıkınca da Wi-Fi geri açılıyor.

### Güncelleme
- **0.8.0 veya 0.8.1 kullanıyorsan:** **Ayarlar → Güncellemeleri denetle** yeterli, yeniden kurman gerekmez.
- **0.7.1 veya öncesini kullanıyorsan:** Kurulum programını çalıştır. Sayaçların korunur, eski klasörü sonra silebilirsin.

### Diğer dosyalar
- [Taşınabilir 64 bit (.7z)](https://github.com/ugrqn/Blessed-Line-Net/releases/download/v0.8.2-preview/BlessedLine-0.8.2-win-x64.7z) ve [taşınabilir 32 bit (.7z)](https://github.com/ugrqn/Blessed-Line-Net/releases/download/v0.8.2-preview/BlessedLine-0.8.2-win-x86.7z) kurulumsuz çalışır.
- `update-*` ve `-app.zip` dosyalarını uygulama kullanır, elle indirmen gerekmez.
- Linux için [0.6.1 önizlemesi](https://github.com/ugrqn/Blessed-Line-Net/releases/tag/v0.6.1-preview) geçerlidir.

Windows “Bilinmeyen yayımcı” uyarısı gösterebilir, çünkü program henüz kod imzalama sertifikasıyla imzalanmıyor.

## English

**Most people need the [setup program](https://github.com/ugrqn/Blessed-Line-Net/releases/download/v0.8.2-preview/BlessedLine-0.8.2-Setup-x64.exe)** (64-bit Windows 10 and 11). It does not ask for administrator permission.

This release adds backup and restore for counters, settings and usage history, and a notification when an application uses far more data than usual. A damaged settings file is now kept instead of being overwritten. Counting continues when you turn Wi-Fi on in Windows after a quota cut, and leaving BlessedLine from the notification area turns Wi-Fi back on. From 0.8.0 or 0.8.1, use **Settings → Check for updates**. From older versions, run the setup program; your counters are kept.
