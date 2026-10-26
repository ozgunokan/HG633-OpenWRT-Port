# DSL saha testi

Evde DSL hattı bulunmadığından çalışma çevrimdışı USB kayıtlarıyla değerlendirildi. Son gerçek hat testinde VDSL2 Annex B ShowTime ve PPP/PAP/IPCP başarılıydı. Ping cevap vermedi; internet erişimi sonuçlanmış sayılmadı. Test sonu `XTM netdev removal did not finish` hatası ayrıca açık.

`tools/dsl-field` ve `components/dsl-field-kit` **kaynak dosyalarıdır**, doğrudan USB'ye atılacak tamamlanmış kit değildir. Eşleşen #49 sürücüleri, DSL firmware'i, native araçları ve hashleri yerel kitte tamamlanmadan çalıştırılmaz. PPPoE hesap bilgileri yalnız testte girilir, repo veya paylaşılan loga eklenmez.

USB `cat /proc/partitions` içinde `sda1` olarak görünse bile `/proc/mounts` içinde yoksa henüz bağlı değildir. Boş `/mnt/hg633-usb` dizini USB'nin bağlandığını kanıtlamaz. FAT32 olduğu doğrulanan bölüm için önce mevcut mount durumu kontrol edilir; doğru aygıtla `mount -t vfat /dev/sda1 /mnt/hg633-usb` kullanılır. Dosya sistemi farklıysa zorlayarak biçimlendirilmez.

Tamamlanmış kit USB kökünde `HG633-DSL` dizini olarak bulunmalıdır. Bu kitte `start.sh` giriş noktasıdır; `prepare.sh` tam dosya/hash denetimi yapar. Sonuçlar USB'deki `HG633-DSL-RESULTS` altında korunur. Kayıtlar PPP adresi, cihaz bilgisi veya hesap izi içerebileceği için depoya yüklenmez.

Sonraki saha turu: senkron → PPP kimlik doğrulama → IPCP → hedef arayüzden TCP/HTTP → geri dönüş/temizlik → LED fiziksel gözlem. Firmware/modül yükleme, sıcak XTM/IPC sürücüsü kaldırma ve günlük Ethernet WAN ayarlarını değiştirme bu kaynak incelemesinin parçası değildir.
