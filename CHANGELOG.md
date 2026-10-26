# Değişiklikler

## 2026-10-26 — İlk kaynak aktarımı

- #49 kernel kaynak farkları ve yapılandırma; RPS/SQM/ABI referansları.
- Mevcut LuCI light/dark/auto tema, ağ/Wi-Fi/firewall/SQM/Zapret/DoH sayfaları.
- System/Administration/NTP, uygulama ve firmware güncelleme, ayar yönetimi kaynakları.
- RAM system/kernel log görünümü ve servis başlatıcıları.
- Internet/WLAN LED'lerinin gerçek ağ/radyo durumuna bağlanması.
- DSL saha bulguları ve açık hata/kısıtlar.
- Özel yerel girdilerin hash manifestleri; kaynak denetim ve overlay uygulama araçları.


## 2026-10-26 — Ortak Save / Save & Apply

- Save canlı servislere dokunmadan bekleyen değişiklikleri kaydeder.
- Sağ üstte Unsaved changes sayacı ve alan/bölüm listesi; Save & Apply ve Discard.
- Sayfadaki Save & Apply tüm bekleyen bölümleri uygular; manuel Keep düğmesi gerekmez.
- Ağ işlemlerinde sahiplik/işlem kimliği kontrolüyle otomatik onay ve başarısızlık geri alması korunur.
- 12 bölümde Save-only API testleri, mobil/masaüstü gerçek tarayıcı akışları ve iki korumalı firewall uygulama/geri yükleme testi geçti.
- Windows/Ubuntu üretim manifestleri eşleşti; WAN/LAN/Wi-Fi fiziksel koparma veya reboot testi yapılmadı.
