T={
"Cloudflare Tunnel":"Cloudflare Tunnel",
"Remote access without opening ports.":"Port açmadan uzaktan erişim.","Token":"Token",
"mode uses a tunnel created in the Cloudflare Zero Trust dashboard; add its addresses there (Routes / Public hostname), e.g.":"modu Cloudflare Zero Trust panelinde oluşturulan tüneli kullanır; adreslerini oradan ekleyin (Routes / Public hostname), örn.",
"Quick":"Quick","mode needs no account and gives a temporary":"modu hesap gerektirmez ve her başlatmada değişen geçici bir","address that changes on every start.":"adresi verir.",
"No root password is set.":"Root parolası belirlenmemiş.","The tunnel publishes LuCI to the Internet, so it does not start without a password.":"Tünel LuCI'yi internete açtığı için parola olmadan başlamaz.","Set a password":"Parola belirleyin","; consider Cloudflare Access as a second check.":"; ek doğrulama olarak Cloudflare Access'i de düşünün.",
"Service":"Servis","Connections":"Bağlantılar","Address":"Adres","Memory":"Bellek","cloudflared (RSS)":"cloudflared (RSS)","Settings":"Ayarlar","Enable tunnel":"Tüneli etkinleştir","Mode":"Mod",
"Token (your own domain, fixed address)":"Token (kendi alan adınız, sabit adres)","Quick (no account, temporary trycloudflare.com address)":"Quick (hesapsız, geçici trycloudflare.com adresi)","Tunnel token":"Tünel token'ı",
"eyJ... (the install command from the Cloudflare dashboard also works)":"eyJ... (Cloudflare panelindeki kurulum komutu da olur)","The saved token is never shown. Enter a new one to replace it; leave empty to keep it.":"Kayıtlı token gösterilmez. Değiştirmek için yenisini girin; boş bırakırsanız korunur.",
"Local target":"Yerel hedef","Local address published in Quick mode.":"Quick modunda dışarıya açılan yerel adres.","Save & Apply":"Kaydet ve Uygula","Restart":"Yeniden başlat",
"This kernel has no QUIC support, so the tunnel uses HTTP/2. It needs about 9 MB of RAM (about 20 MB including program pages).":"Bu çekirdekte QUIC olmadığı için tünel HTTP/2 kullanır. Yaklaşık 9 MB RAM kullanır (program sayfalarıyla yaklaşık 20 MB).",
"Recent warnings and errors":"Son uyarılar ve hatalar","Off":"Kapalı","Waiting":"Bekliyor","Connected":"Bağlı","Connecting":"Bağlanıyor","Stopped":"Durdu","Cloudflare data centres":"Cloudflare veri merkezleri","Routes in the Cloudflare dashboard":"Cloudflare panelindeki Routes",
"Changes on every start":"Her başlatmada değişir","Token saved":"Token kayıtlı","No token":"Token yok","(none)":"(yok)","A token is saved (not shown). Enter a new one to replace it; leave empty to keep it.":"Kayıtlı bir token var (gösterilmez). Değiştirmek için yenisini girin; boş bırakırsanız korunur.","No token saved yet.":"Henüz token kaydedilmedi.",
"Saved.":"Kaydedildi.","Error.":"Hata.","Request failed.":"İstek başarısız.","Done":"Tamam",
"Session check failed. Reload the page.":"Oturum doğrulanamadı. Sayfayı yenileyin.","Invalid target address (e.g. http://192.168.50.1:80).":"Geçersiz hedef adres (örn. http://192.168.50.1:80).","Invalid tunnel token.":"Geçersiz tünel token'ı.","Token mode needs a tunnel token.":"Token modu bir tünel token'ı gerektirir.",
"Saved; starting the tunnel.":"Kaydedildi; tünel başlatılıyor.","Saved; tunnel is off.":"Kaydedildi; tünel kapalı.","Saved, but the tunnel does not start while root has no password.":"Kaydedildi, ama root parolası yokken tünel başlamaz.","Restarted.":"Yeniden başlatıldı.","Unknown action.":"Bilinmeyen işlem.",
}
P=[(r"Mode: (.*)","Mod: $1")]
