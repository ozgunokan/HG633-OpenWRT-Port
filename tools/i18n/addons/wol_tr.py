# Turkish dictionary of the hg633-addon-wol page (Services > Wake on LAN).
T={
"Sends a magic packet to a device on the home network. Wake on LAN must be enabled in the device's BIOS or operating system; it usually works only over an Ethernet cable.":"Ev ağındaki bir cihaza uyandırma paketi (magic packet) gönderir. Cihazın BIOS'unda veya işletim sisteminde Wake on LAN açık olmalıdır; genellikle yalnız Ethernet kablosuyla çalışır.",
"MAC address":"MAC adresi","Name (optional)":"Ad (isteğe bağlı)","Name":"Ad","IP address":"IP adresi","Status":"Durum","Devices":"Cihazlar",
"Save device":"Cihazı kaydet","Wake":"Uyandır","Remove":"Kaldır",
"Seen recently: the router has talked to the device in the last minutes. Saved devices stay in this list while they are off.":"Yeni görüldü: yönlendirici son dakikalarda cihazla haberleşti. Kaydedilen cihazlar kapalıyken de bu listede kalır.",
"Seen recently":"Yeni görüldü","Not seen":"Görülmedi","No devices found.":"Cihaz bulunamadı.",
"Sending...":"Gönderiliyor...","Saved.":"Kaydedildi.","Removed.":"Kaldırıldı.",
"Invalid MAC address.":"Geçersiz MAC adresi.","Could not send the packet.":"Paket gönderilemedi.","Could not save.":"Kaydedilemedi.",
"At most 32 devices can be saved.":"En fazla 32 cihaz kaydedilebilir.",
"Unexpected answer from the router.":"Yönlendiriciden beklenmeyen yanıt.","The router did not answer.":"Yönlendirici yanıt vermedi.",
"Request refused (session expired?).":"İstek reddedildi (oturum süresi doldu mu?).","Unknown action.":"Bilinmeyen işlem.",
}
P=[
(r"Magic packet sent to (.+)","Uyandırma paketi gönderildi: $1"),
]
