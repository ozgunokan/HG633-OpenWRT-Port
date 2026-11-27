# Bakım ve sürüm akışı

1. Üretim kaynak değişikliğini bu depodaki karşılığına taşıyın; yalnız router üzerinde bırakmayın.
2. Python/Lua/shell/CSS kaynaklarını kontrol edin. Gerçek test bulgusunu, statik testi ve henüz sınanmayanı ayırın.
3. İlgili `main/*-dependencies.json` hashlerini gerçek derleme girdileri üzerinden güncelleyin. Hataları susturmak için kontrolü kaldırmayın.
4. `python3 tools/check-source.py` ve tam girdilerle `python3 tools/check-inputs.py` çalıştırın.
5. Kernel/native değişikliklerini önce RAM'de, ardından geri dönüş yolu korunarak kalıcı sürümde sınayın. UI değişikliği için tüm firmware'i gereksiz yere yeniden yazmayın.
6. Paket/eklenti eklerken veya dosya kümesini değiştirirken [docs/PACKAGE-CHECKLIST.md](docs/PACKAGE-CHECKLIST.md) listesindeki her yeri güncelleyin; `tools/check-addons.py` (check-source içinden) eklenti listelerinin uyumunu denetler.
7. `docs/STATUS.md` ve aşağıdaki değişiklik kaydını güncelleyin. Commit ve normal push kullanın; mevcut geçmişin üzerine force push yapmayın.

Özel dosyalar gitignore'a rağmen ayrıca denetlenir. NAND yedeği, root seed, özel anahtar, PPP/Wi-Fi hesabı, öğrenilmiş domain listesi, kullanıcı capture/logları veya kişisel imaj bir commit'e yanlışlıkla girerse sadece sonraki commit'te silmek yeterli değildir; yayınlamadan geçmiş temizlenmelidir.

Yerel üretim ağacı `outputs/hg633-main-current`, Ubuntu üretim ağacı `~/hg633-main-current` olarak kullanılmıştır. Bu depo gözden geçirilmiş kaynak karşılığıdır; bu eski dizinlere bağlı `publish.py/capture.py` veya yerel SSH kimlikleri paylaşılmaz. GitHub'a push bir cihaz flash işlemi değildir.
