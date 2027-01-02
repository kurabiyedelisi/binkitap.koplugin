-- 1000Kitap eklentisi: sürüm notları ("Bu sürümde neler var").
-- En yeni sürüm en üstte. Yalnızca veri: güncelleme penceresi bu dosyayı GitHub'dan
-- indirip boş bir ortamda okur, bu yüzden burada kod çalıştırılmaz.
return {
    {
        surum = "1.3.39",
        maddeler = {
            "Görsel kartına kitap kapağı eklenebilir. Varsayılan kapak 1000Kitap'tan alınır.",
            "Kapak kaynağı Paylaşım › Görsel kartı menüsünden seçilir: 1000Kitap kapağı, cihazdaki dosyanın kapağı ya da kapaksız.",
            "Cihazda kapak için kitabın dosyası bulunamazsa hangi kitap olduğu sorulur; yaptığın seçim bir sonraki seferde hatırlanır.",
            "Kapak bir kez indirilince cihazda saklanır. İnternet yoksa kart kapaksız hazırlanır ve bunu belirten bir not çıkar.",
        },
    },
    {
        surum = "1.3.38",
        maddeler = {
            "Alıntı ayarları iki gruba ayrıldı: Gösterim (alıntının okuma ekranındaki görünümü) ve Paylaşım (QR, görsel ve görsel kartı seçenekleri).",
            "Görsel kartında yazar adı artık isteğe bağlı; varsayılan açık. Paylaşım › Görsel kartı menüsünden kapatabilirsin.",
            "Görsel kartına isteğe bağlı üç seçenek eklendi, hepsi varsayılan kapalı: yazıyı ortalama, küçük 1000Kitap filigranı ve en altta eklentinin GitHub adresi.",
            "Çok uzun alıntılarda yazı küçülür. En küçük boyda da sığmazsa metnin sonuna … konur ve kart bunu belirtir.",
            "Telefona gönderdiğin alıntılar artık çevrimdışı kayda da eklenir; kitap yazarları da kaydedilir. Bir sonraki kayıtta tekrar çekilmez.",
            "Yeni: Okuma kartı paylaş. Şu kitabı okuyorum ya da mevcut seri kartı, ilerleme çubuğuyla birlikte görsel olarak telefona gönderilir. Seri bilgisi kitabın meta verisinden okunur.",
        },
    },
    {
        surum = "1.3.37",
        maddeler = {
            "Alıntılar PDF olarak paylaşılabilir: kitabın ⋮ menüsündeki \"Tüm alıntılar · PDF\" ya da kayıtlı alıntılardaki en üst satır, alıntıları kitap kitap ve sayfa sırasıyla tek dosyada verir.",
            "PDF'in metni seçilebilir ve aranabilir; Türkçe karakterler KOReader'ın yazı tipiyle gömülü gelir. QR okutulunca telefon dosyayı indirir.",
            "Paylaşım bitince ya da bağlantı kapanınca geçici PDF silinir ve sunucu durur. Wi-Fi kapalıysa paylaşım için geçici açılır.",
        },
    },
    {
        surum = "1.3.36",
        maddeler = {
            "Alıntı ekranında \"Paylaş ›\": metin (QR) ya da görsel. Ayarlardan seçilir ya da her seferinde sorulur.",
            "Görsel: alıntıdan estetik bir PNG kartı üretilir (açık ya da koyu arka plan). Ekrandaki QR telefonda açılır ve görseli indirir; görsel QR'ın içinde değil, cihazın geçici bağlantısındadır.",
            "Paylaşım bitince ya da bağlantı kapanınca geçici dosya silinir ve sunucu durur. Wi-Fi kapalıysa paylaşım için geçici açılır.",
        },
    },
    {
        surum = "1.3.35",
        maddeler = {
            "Kayıtlı alıntılar: kitaba dokununca doğrudan alıntılar açılır. Kitap seçenekleri (Tüm alıntılar · QR) listenin başındaki ⋮ satırında.",
            "QR ekranı e-kağıtta tam yenilenir: açılınca, parçalar arasında geçerken ve kapanınca eski görüntü kalmaz; uyku/uyandırma gerekmez.",
            "QR kapanınca görüntüsü bellekten bırakılır.",
        },
    },
    {
        surum = "1.3.34",
        maddeler = {
            "Kayıtlı alıntılarım: bir kitaba dokununca \"Alıntıları listele\" ya da \"Tüm alıntılar · QR\" seçilir. Tüm alıntılar sayfa sırasıyla QR parçalarına bölünür.",
            "Tek alıntı QR'ı: alıntı ekranının en altındaki \"QR kodu (bu alıntı)\" düğmesiyle açılır.",
        },
    },
    {
        surum = "1.3.33",
        maddeler = {
            "QR kodu daha hızlı üretilir; üretim sırasında \"QR hazırlanıyor…\" gösterilir, ekran donmuş görünmez.",
        },
    },
    {
        surum = "1.3.32",
        maddeler = {
            "1000Kitap ekranı sadeleştirildi: okuma kartında en sık kullanılanlar üstte, ikincil işler \"Daha fazla ›\" menüsünde.",
            "Kütüphane bölümünde üç Kobo düğmesi tek \"Kobo ›\" menüsünde toplandı; işlevler aynı.",
        },
    },
    {
        surum = "1.3.31",
        maddeler = {
            "Alıntı ekranında QR kodu: metin telefonun kamerasıyla okunduğunda telefonda görünür. Sunucu ya da ağ gerekmez.",
            "Uzun alıntılar birkaç QR'a bölünür; parçalar Önceki ve Sonraki düğmeleriyle sırayla gösterilir.",
        },
    },
    {
        surum = "1.3.30",
        maddeler = {
            "Alıntıları dışa aktar: kayıtlı alıntılar kitap kitap, her kitap için bir metin dosyası olarak ana klasördeki binkitap-alintilar klasörüne yazılır.",
        },
    },
    {
        surum = "1.3.29",
        maddeler = {
            "Alıntı ekranı yeniden düzenlendi: bilgi satırında kitap, sayfa ve tarih seçilebilir; bilgi satırı metnin üstünde ya da altında olabilir.",
            "Alıntı ekranında önceki/sonraki düğmeleriyle liste sayfa sayfa gezilir. Uzun alıntı tam metin ya da sadece başı olarak gösterilir.",
        },
    },
    {
        surum = "1.3.28",
        maddeler = {
            "Alıntılarımı kaydet: profilindeki alıntılar ve kitap adları cihaza kaydedilir. Kayıtlı alıntılara kitap kitap, internet olmadan bakılır.",
            "Alıntılar favoriye eklenir ve her biri ayrı bir ekranda açılır. Favoriler yalnızca bu cihazda tutulur.",
        },
    },
    {
        surum = "1.3.27",
        maddeler = {
            "Alıntı silme artık yalnızca kutuya \"sil\" yazıp Sil'e basınca başlar; sayfa tuşuyla ya da yanlışlıkla silinmez. Silme penceresindeki tanı satırları kaldırıldı.",
        },
    },
    {
        surum = "1.3.26",
        maddeler = {
            "Alıntı okurken ilerleme kutusu açık kalır. Okumayı durdurmak için \"Durdur\" düğmesine dokun; bu bir hata sayılmaz, hiçbir şey silinmez.",
        },
    },
    {
        surum = "1.3.25",
        maddeler = {
            "Alıntı okurken ilerleme kutusuna yanlışlıkla dokunmak okumayı durdurmaz artık; kutu kendiliğinden kapanır.",
        },
    },
    {
        surum = "1.3.24",
        maddeler = {
            "Alıntılarda sayfalama düzeltildi: sayfa bilgisi sunucuya bilimsel gösterimle (4.05e+15) gönderiliyordu, sonraki sayfa boş dönüyordu. Büyük sayılar artık tam olarak gönderilir.",
        },
    },
    {
        surum = "1.3.23",
        maddeler = {
            "Tanı: Yinelenen alıntı temizleme ve alıntı arama, sunucunun her sayfa için ne döndürdüğünü sonuçta gösterir. Alıntılar neden 10 civarında kaldığını bulmak için.",
        },
    },
    {
        surum = "1.3.22",
        maddeler = {
            "Yinelenen alıntı temizleme ve alıntı arama 10–11 alıntıda durmaz: sunucu \"devam yok\" dese de yeni alıntı geldikçe bir sonraki sayfa denenir. Yeni alıntı gelmeyince okuma biter.",
        },
    },
    {
        surum = "1.3.21",
        maddeler = {
            "Gönder ve uyku moduna geç, 1000Kitap menüsünün en üstüne taşındı. Wi-Fi kapalıysa geçici açılır, bekleyen işleri gönderir, kapatır ve cihazı uyutur.",
            "1000Kitap'tan gelen \"daha sayfa var\" bilgisi farklı biçimlerde gelse de tanınır. Yinelenen alıntı temizleme ve alıntı arama sayfaların devamını bu kurala göre okur. Tanınmayan bir biçim gelirse Hata günlüğüne yazılır.",
        },
    },
    {
        surum = "1.3.20",
        maddeler = {
            "Menü gruplandı: Bu kitap, Kütüphane, Keşif, Alıntılar ve Gönderim başlıkları altında toplandı. Ayarlar da Mod ve bağlantı, Okuma, Gönderim, Alıntılar, Kitaplık ve Uyku başlıklarına ayrıldı.",
            "Çoğu ekranda bir şeye dokununca menü artık tamamen kapanmaz; açık kalır ve işaretler hemen güncellenir. Kapatmak için menü dışına dokun ya da Kapat'ı kullan.",
            "Alıntılarımda ara: profilindeki bütün alıntılarında ya da açık kitabın alıntılarında kelime arar. Çekilen liste 10 dakika saklanır; bu sürede tekrar aramak beklemez.",
            "Okuma ilerlemesi birden çok seçilebilir: kitabı kapatınca / uykuya geçince, her %10'da bir, ve her N sayfada bir (N'i sen seçersin). \"Hepsini seç\" üçünü birden açar; \"Gönderme\" hepsini kapatır.",
            "Uyku ayarları ayrıldı: Güç düğmesiyle elle uyku, Otomatik uyku (zaman aşımı) ve Eklentinin uyku düğmesiyle uyuyunca ayrı ayrı açılıp kapanır. \"Gönder ve uyku moduna geç\" bekleyenleri gönderip cihazı uyutur. Eklenti güç düğmesi ile zaman aşımını birbirinden ayıramaz; ikisinden biri açıksa iki uykuda da gönderir.",
        },
    },
    {
        surum = "1.3.19",
        maddeler = {
            "Toplu çekme hızı (Ayarlar → Toplu çekme hızlı): kütüphane sayfaları çekilirken ve kitap eşleştirilirken işlemler arası bekleme kısalır. Mod ayarlarından ayrıdır. Kapalıyken (varsayılan) eskisi gibi, aralar açık kalır.",
        },
    },
    {
        surum = "1.3.18",
        maddeler = {
            "Okuma seansı, \"Okudum\" ya da \"Okuyorum\" işaretinden önce gönderilir. Bitirdiğin kitapta seans artık atlanmaz.",
            "Performans modu (Ayarlar → Mod): sıradaki işler birbirinin ardından yaklaşık yarım saniyeyle gider ve vurgu gönderimi 3 saniye beklemez. Hız modu ayrı bir ayar olarak kalır; hız modundayken performans modu etkisizdir.",
        },
    },
    {
        surum = "1.3.17",
        maddeler = {
            "Gönderilmiş bir vurguyu silince, 1000Kitap'taki alıntısını da silmek isteyip istemediğin sorulur. Varsayılan Hayır; yalnızca Sil dersen 1000Kitap'tan silinir.",
            "Yanlış kitap seçilip doğrusu seçilince eski kitaba giden alıntılar menüde \"Yanlış kitaba giden alıntılar\" altında durur. Kapanıp kaybolmaz; istediğinde silebilirsin. Doğru kitaba gönderimi etkilemez.",
        },
    },
    {
        surum = "1.3.16",
        maddeler = {
            "Elle silinen vurgular \"Bu kitabın vurgularını gönder\" listesinde görünür. Otomatik gönderim onları kendiliğinden yeniden sıraya almaz; geri almak için \"Silinen gönderiler\"e de gerek yok.",
            "Dosya listesinden yapılan eşleşme düzeltmesi de artık doğru çalışır: kitap açık olmasa bile gönderim kayıtları ve kitap bilgisi yeni kitaba göre ayrılır.",
        },
    },
    {
        surum = "1.3.15",
        maddeler = {
            "Otomatik vurgu gönderimi: Ayarlar → Mod altında. Açıkken renk seçmeden yaptığın her vurgu kendiliğinden gider; renk kullanmıyorsan bunu açman yeter. Açtığın andan önceki vurgular gönderilmez. Görünürlük varsayılan olarak gizli, istersen herkese açık.",
            "Renkle otomatik gönderimde iki yeni seçenek: \"Otomatik moda uy\" (mod açıkken bu renk de gider) ve \"Hiçbir zaman gönderme\" (moda rağmen göndermez).",
        },
    },
    {
        surum = "1.3.14",
        maddeler = {
            "Yanlış eşleşmeyi düzeltince vurgular doğru kitaba gider. Önce yanlış kitaba giden vurgular, sonra doğru kitapta \"gönderilmemiş\" kalıyordu; artık doğru kitap için yeniden gönderilebilir. Kitabın durumları da yeni kitaba göre sıfırlanır.",
        },
    },
    {
        surum = "1.3.13",
        maddeler = {
            "Bekleyenleri yönet: sıradaki gönderileri tek tek silebilirsin. Silinenler “Silinen gönderiler”de durur; dokunarak yeniden sıraya alır, basılı tutarak kalıcı silersin. En son 100 silinen gönderi tutulur.",
        },
    },
    {
        surum = "1.3.12",
        maddeler = {
            "Bekleyen gönderiler elle gönderilirken ekranda her işte ne gittiği yazar (ör. alıntı, durum, puan). Dokunarak durdurabilirsin; kalanlar sırada bekler.",
        },
    },
    {
        surum = "1.3.11",
        maddeler = {
            "Hayalet modu: 1000Kitap'a kendiliğinden hiçbir şey gitmez. Okuma durumu (Okuyorum, Okudum…), sayfa ilerlemesi, okuma seansları, renkle otomatik alıntılar, kitaplığa ekleme ve bitiş ekranı durur. Elle yaptıkların (alıntı gönder, durumu ayarla, sayfamı gönder, puan…) yine gider.",
            "Kitap başına: okurken menüde \"Bu kitap için hayalet modu\" ya da dosya tarayıcısında kitaba basılı tutunca. Bu kitaplar toplu işlerde de (Okuduklarımı aktar, Kobo vurgularını gönder) atlanır.",
            "Tüm kitaplar için: Ayarlar > Mod > Hayalet modu (tüm kitaplar). Hareketlere \"1000Kitap: hayalet modu aç/kapat\" de eklenebilir.",
            "Açınca sırada bekleyen kendiliğinden işler silinir; hayalet modundayken yaptığın renkli vurgular kapattıktan sonra da kendiliğinden gönderilmez.",
        },
    },
    {
        surum = "1.3.10",
        maddeler = {
            "Hız modu (Ayarlar > Mod): okurken eklentinin kendiliğinden yaptığı işler durur, eşitlemeyi sen yaparsın. Arka planda ve uyurken gönderim, Wi-Fi açma, kitap açılınca Kobo notlarını alma ve Kobo taraması, açılışta 1000Kitap durumuna bakma, ISBN ile kendiliğinden eşleştirme, hedef/alıntı tazeleme ve güncelleme denetimi yapılmaz; sayfa her %10 yerine kapanışta sıraya alınır.",
            "Hız modunda alıntılar, durumlar ve ilerleme sırada bekler: Bekleyen gönderiler'e dokununca (ya da \"1000Kitap: bekleyenleri gönder\" hareketiyle) gider. Kobo notları için Kobo Senkron > Şimdi tara.",
            "Normal mod senin ayarlarınla çalışır; hız modu hiçbir ayarını değiştirmez. Hareketlere \"1000Kitap: hız modu aç/kapat\" de eklenebilir.",
        },
    },
    {
        surum = "1.3.9",
        maddeler = {
            "Kitap artık açılır açılmaz değil, %2'sini ya da 20 basılı sayfasını okuyunca (hangisi önce gelirse) 1000Kitap'ta \"Okuyorum\" oluyor. Yalnızca ileri çevrilen sayfalar sayılır; bir göz atmak, içindekilerden atlamak ya da geri gitmek sayılmaz. Okuduğun sayfalar kapanışta kaydedilir, sonraki açılışta sürer.",
            "Okudum olan kitapta \"Yeniden mi okuyorsun?\" sorusu da artık okumaya başlayınca geliyor, kitabı açınca değil.",
            "Ayarlar > \"Okuyorum\" yap: %2 ya da 20 sayfa okuyunca (önerilen), Eşleşince / açılınca (eski davranış) ya da Hiçbir zaman.",
        },
    },
    {
        surum = "1.3.8",
        maddeler = {
            "3., 4. … okuma: her yeniden okuma 1000Kitap'ta bir okuma daha ekler; önceki okumaların durur. Her yeni okumanın sonunda bitiş ekranı yine çıkar.",
            "Zaten \"Okudum\" olan bir kitabı yeniden okuyup bitirdiysen (bitiş ekranından ya da menüden Okudum), bu okumayı yeni okuma olarak eklemeyi sorar. Toplu aktarımda ve kitabı az önce Okudum yaptıysan sormaz.",
            "Bir okumayı bitirdikten sonraki gün yeniden okumaya başlarsan da \"Yeniden mi okuyorsun?\" sorusu gelir (önceden 7 gün bekliyordu).",
        },
    },
    {
        surum = "1.3.7",
        maddeler = {
            "Yeniden okuma artık 1000Kitap'ın kendi \"+ → 2. okumayı ekle → Okuyorum\" isteğiyle birebir aynı şekilde başlıyor (sitede izlenip doğrulandı). Eski okuman olduğu gibi kalır, kitabın sayfasında yeni okuma ayrı görünür.",
        },
    },
    {
        surum = "1.3.6",
        maddeler = {
            "Yeniden okuma: 1000Kitap'ta \"Okudum\" olan bir kitabı yeniden okumaya başlayınca eski okuman artık bozulmuyor; 1000Kitap'ta yeni bir okuma (2. okuma gibi) başlıyor. Kitabı açınca ya da sayfan gönderilirken bir kez \"Yeniden mi okuyorsun?\" diye sorar. \"Hayır, sadece bakıyorum\" dersen o kitap için 30 gün sormaz.",
            "Menüden elle \"Okuyorum\" seçersen de eski okuma Okuyorum'a çevrilmiyor, yeni okuma açılıyor. Yeni okumanın sonunda bitiş ekranı yine çıkar.",
            "KOReader'daki durum değişince (Beklemede, Okunacak) \"Okudum\" olan kitaba kendiliğinden dokunulmuyor.",
            "Ayarlar > \"Okunmuş kitabı yeniden açınca\": Sor (önerilen), Sormadan yeni okuma başlat ya da Dokunma.",
        },
    },
    {
        surum = "1.3.5",
        maddeler = {
            "Yinelenen alıntıları temizle (1000Kitap menüsünde): profilindeki Alıntılar bölümünü okur, aynı kitapta aynı metne sahip alıntılardan ilk gönderileni bırakıp sonrakileri, sayısını ve listesini gösterip onaylarsan siler. Yavaş çalışır; 1000Kitap yoğunsa ya da bir hata olursa durur. İlk silmeden sonra doğru alıntının gittiğini kontrol eder, tutmazsa başka hiçbir şeyi silmez.",
        },
    },
    {
        surum = "1.3.4",
        maddeler = {
            "Gönderilenleri 1000Kitap'la karşılaştır artık 1000Kitap'ın kitaba göre süzmesine güvenmiyor (bazen süzemiyor): profilindeki bütün alıntıları bir kez okuyup karşılaştırıyor. Tırnak, noktalama ve büyük/küçük harf farkları yok sayılıyor. Okuma yarıda kalırsa hiçbir şey değişmiyor.",
        },
    },
    {
        surum = "1.3.3",
        maddeler = {
            "1000Kitap'ın günlük alıntı sınırına (\"1 günde en fazla 500 alıntı\") takılan alıntılar artık silinmez: sırada bekler ve ertesi gün kendiliğinden gönderilir. O gün başka alıntı denenmez, diğer işler sürer. Bekleyen gönderiler menüsünde \"günlük sınır, yarın\" yazar.",
            "Gönderilenleri 1000Kitap'la karşılaştır (Kobo Senkron menüsünde, ayrıca Kobo vurgularını gönder penceresinde): gönderildi görünen ama 1000Kitap'ta olmayan Kobo vurgularını bulur, sayısını gösterir, onaylarsan yeniden gönderilebilir yapar. Yalnızca okur, hesabına bir şey yazmaz.",
            "Bir vurgunun herkese açık mı gizli mi gönderildiği artık kaydediliyor.",
        },
    },
    {
        surum = "1.3.2",
        maddeler = {
            "Kobo notları arka planda aktarılıyor: ekran kilitlenmiyor, okumaya devam edebilirsin. Ne kadarının bittiği Kobo menüsünde ve 1000Kitap ekranında yüzde olarak görünür; bitince kısa bir özet çıkar. İstersen durdurursun; bitenler kaydedilir, kalanlar bir sonraki taramada sürer.",
            "Çok daha hızlı: her not artık bütün kitapta değil, Kobo'nun kaydettiği bölümde, bulunduğu yerin biraz öncesinden aranır. Orada bulunamazsa eskisi gibi bütün kitapta aranır.",
            "Açtığın kitabın yeni Kobo notları da arka planda eklenir; kitap açılırken beklemezsin. Arka plan işi düşük öncelikle çalışır, sayfa çevirmek yavaşlamaz.",
            "Aktarım sırasında arkada kalan \"Kobo veritabanı okunuyor\" kutusu düzeltildi.",
        },
    },
    {
        surum = "1.3.1",
        maddeler = {
            "Kobo vurgularını tek tuşla 1000Kitap'a gönder: 1000Kitap ekranında, Kobo Senkron menüsünde ve Kobo hızlı menüsünde. Okurken o kitabınkileri, dosya tarayıcısında bütün kitaplarınkileri gönderir; herkese açık mı gizli mi diye bir kez sorar. Daha önce aktarılmış Kobo vurguları da tanınır.",
            "Dosya tarayıcısından gönderilen Kobo vurgularına sayfa numarası yazılır (yeni aktarılanlarda).",
            "Aktarırken yüzde görünüyor: Kobo notları aktarılırken hangi kitapta olduğun, kaç not arandığı ve yüzde; büyük kitaplar açılırken beklemenin normal olduğu yazıyor. Okuduklarını aktar, durumları al, eşleştirme ve gönderimde de yüzde var.",
        },
    },
    {
        surum = "1.3.0",
        maddeler = {
            "Kobo Senkron artık 1000Kitap'ın içinde: Kobo'nun kendi okuyucusunda yaptığın vurgular, notlar ve yer imleri KOReader'a gelir; okuma ilerlemesi eşleşir, Kobo listelerin KOReader koleksiyonu olur. Menüde 1000Kitap → Kobo Senkron; 1000Kitap ekranında Kobo'dan aktar ve Kobo notları.",
            "Ayrı Kobo Senkron eklentisini kullanıyorduysan ayarların, aktarılmış notların, hareketlerin ve SimpleUI'deki Kobo düğmen aynen çalışır; notlar tekrar eklenmez. Eski eklenti açıksa 1000Kitap onu kapatmayı önerir.",
            "Kobo'dan gelen vurgular renk kuralıyla 1000Kitap'a kendiliğinden gönderilmez. Göndermek istediklerini Vurgular'dan seçebilirsin.",
        },
    },
    {
        surum = "1.2.3",
        maddeler = {
            "Güncelleme düzeltmesi: yeni bir sürüm yayınlandıktan hemen sonra güncellemeye basınca GitHub'ın önbelleği eski dosyaları verebiliyordu ve kurulum \"eksik indi\" diye yarıda kalıyordu. Artık dosyalar her zaman yayınlanan sürümün kendisinden indiriliyor.",
            "Bir dosya tam inmezse ne yapman gerektiği yazıyor; eski ve yeni dosyalar hiçbir zaman karışık kurulmuyor.",
        },
    },
    {
        surum = "1.2.2",
        maddeler = {
            "Sayfamı şimdi gönder artık 1000Kitap'ta Okudum olan kitapta da çalışıyor: \"Yeniden okuyorum\" dersen eski okuman durur, bugünden başlayan yeni bir okuma açılır; \"Okudum yanlış\" dersen durum Okuyorum'a çevrilir. Sonra sayfan gönderilir.",
        },
    },
    {
        surum = "1.2.1",
        maddeler = {
            "Yeni: Sayfamı şimdi gönder (okurken menüde ve 1000Kitap ekranında Durum'da). Kaçıncı sayfada olduğunu hemen 1000Kitap'a yazar ve sonucu söyler; kitap orada Okuyorum değilse önce Okuyorum yapmayı önerir.",
            "Sayfa ilerlemesi ayarı hiç seçilmediyse, kitap açınca bir kez sorulur (kitabı kapatınca / her %10'da / gönderme).",
            "Okuman 1000Kitap'ta başka bir baskıdaysa sayfa artık o okumaya yazılıyor; önceden sessizce atlanıyordu.",
            "Otomatik (henüz onaylanmamış) eşleşmelerde de sayfa gidiyor; yanlış kitaba yazılmasın diye kitabın 1000Kitap'ta Okuyorum olması şart.",
            "Sayfa gönderilmediğinde sebebi hata günlüğüne yazılıyor (ör. kitap 1000Kitap'ta Okuyorum değil).",
        },
    },
    {
        surum = "1.2.0",
        maddeler = {
            "SimpleUI kullanıyorsan: 1000Kitap, Ne okusam?, Okuyacaklara ekle ve Kitap listeleri artık SimpleUI'nin Hızlı İşlemleri arasında. Gezinme çubuğuna sekme olarak, Ana ekrandaki Hızlı İşlemler modülüne ya da Hızlı Ayarlar çubuğuna ekleyebilirsin.",
            "KOReader menüsünün ana sekmesinde (☰) doğrudan \"1000Kitap ekranı\" var.",
        },
    },
    {
        surum = "1.1.0",
        maddeler = {
            "1000Kitap ekranından artık her şey yapılabiliyor: alttaki \"Menü\" eklentinin bütün özelliklerini ve ayarlarını açar. Alt menüden \"‹ Geri\" ile dönülür, açık/kapalı ayarlar ☑/☐ ile görünür.",
            "Okurken yeni kısayollar: Kitap bilgisi, Alıntılar, İncelemeler, Durum (okuma durumu ve baskı).",
            "Dosya tarayıcısında Kütüphane bölümüne Durumları al ve İleti yaz eklendi.",
            "Hedef satırına dokununca okuma hedefi menüsü açılır.",
        },
    },
    {
        surum = "1.0.2",
        maddeler = {
            "Düzeltme: Okuyacaklarıma ekle → Kobo'dan seç listesinde uzun klasör adı olan kitaba gelince KOReader çöküyordu. Listelerde sağdaki yazı artık kısaltılıyor.",
        },
    },
    {
        surum = "1.0.1",
        maddeler = {
            "Düzeltme: 1000Kitap ekranı açılırken KOReader'ın çökmesi giderildi.",
            "Ekran çizilirken bir sorun çıkarsa artık KOReader çökmüyor: ekran kapanıyor, sebebi hata günlüğüne yazılıyor.",
        },
    },
    {
        surum = "1.0.0",
        maddeler = {
            "1.0: eklentinin ilk tam sürümü. 0.4.2'deki her şey burada; bu sürümde yeni özellik yok, yalnızca sürüm numarası 1.0 oldu.",
        },
    },
    {
        surum = "0.4.2",
        maddeler = {
            "Kitap listelerine Romanlar ve Konulara göre eklendi: Edebiyat, Tarih, İslam, Siyaset, Aşk, Eğitim, Fantastik, Felsefe, Toplum, Kültür, Kişisel Gelişim, Bilim–Teknoloji, Sanat, Psikoloji, Macera–Aksiyon, Ekonomi, Sosyoloji, Bilimkurgu, Polisiye, Tasavvuf.",
        },
    },
    {
        surum = "0.4.1",
        maddeler = {
            "Yeni: Kitap listeleri (Keşif menüsünde ve 1000Kitap ekranında \"Listeler\"). Sitenin Kitaplar sekmesindeki listeler: sana özel öneriler, son 7 günün en çok okunanları, son 6 ayda ve son 5 yılda çıkan en çok okunanlar, yeni çıkanlar, en çok okunanlar, en iyiler.",
            "Listelerde her kitabın puanı, 1000Kitap'taki durumun ve Kobo'nda olup olmadığı (✓) görünür. Dokununca Kobo'da açabilir ya da Okuyacaklarına ekleyebilirsin.",
        },
    },
    {
        surum = "0.4.0",
        maddeler = {
            "Yeni: 1000Kitap ekranı (menünün en üstünde; hareket ayarlarında \"1000Kitap: ekranı aç\"). Okuduğun kitap, yıllık hedefin, Okuyacaklarım rafı, son alıntın ve bekleyen işler tek ekranda. Dosya tarayıcısında Devam et ve kütüphane kısayolları da var.",
            "Popüler incelemeler: okurken menüde, kitabın en beğenilen incelemeleri, yazanın verdiği puanla.",
            "1000Kitap puanı listelerde görünüyor: arama sonuçları, baskılar, Okuyacaklarım, Ne okusam?, kitaplığım.",
            "Okuduklarımı aktar artık okuma tarihlerini de gönderiyor (KOReader istatistiklerinden; yoksa Bitti işaretlediğin gün). Eski kitaplar bu yılın hedefine sayılmıyor.",
        },
    },
    {
        surum = "0.3.0",
        maddeler = {
            "Bu ekran: güncellemeden sonra yenilikler bir kez gösterilir; Ayarlar → Bu sürümde neler var.",
            "Hata günlüğü: gönderilemeyen işler ve bağlantı sorunları tarihiyle saklanır (Ayarlar → Hata günlüğü).",
            "Okuyacaklar listesi sayfa sayfa geliyor: uzun listede cihaz donmuyor, dokununca duruyor.",
            "Cihaz uykuya geçerken Wi-Fi açıksa bekleyen birkaç iş hemen gönderiliyor; kalanlar uyanınca ya da Wi-Fi bağlanınca sürüyor.",
            "1000Kitap'ta (site ya da telefon) değiştirdiğin durum KOReader'a da yansıyabiliyor: kitabı açınca soruyor.",
            "Yeni: Durumları 1000Kitap'tan al. Eşleşmiş kitapların durumlarına bakıp farkları listeler; seçtiklerini KOReader'da Bitti / Beklemede / Okunuyor yapar.",
            "Bir kitap \"Okudum\" olunca yıllık okuma hedefinde nerede olduğun kısa bir bildirimle gösteriliyor.",
            "Uyku ekranında okuma hedefi ilerlemesi (Ayarlar → Uyku ekranı); alıntıyla birlikte de açılabilir.",
        },
    },
    {
        surum = "0.2.9",
        maddeler = {
            "Gizli alıntı: alıntıyı herkese açık paylaşmak yerine 1000Kitap'ta yalnızca senin gördüğün özel not olarak saklayabilirsin.",
            "Ayarlarda \"Alıntıları varsayılan olarak gizli paylaş\" seçeneği.",
        },
    },
    {
        surum = "0.2.8",
        maddeler = {
            "Toplu işler (kitaplığa ekleme, durum aktarma) arka planda, sayfa çevirmeni bölmeden yavaş yavaş gönderiliyor.",
        },
    },
    {
        surum = "0.2.7",
        maddeler = {
            "Okuduklarımı aktar: KOReader'da bitirdiğin kitapları 1000Kitap'ta \"Okudum\" yapar, vurgularını göndermeyi önerir.",
        },
    },
    {
        surum = "0.2.6",
        maddeler = {
            "Okuyacaklarıma ekle: Kobo'daki kitaplardan seçerek ya da 1000Kitap'ta arayarak; SimpleUI dahil her arayüzde çalışır.",
        },
    },
}
