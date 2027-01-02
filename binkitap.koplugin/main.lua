--[[
1000Kitap eklentisi (resmi değildir)

Ana dosya: kurulum, eşleştirme, alıntı gönderme, okuma durumu, ilerleme,
okuma seansları, renkle otomatik gönderim, gönderim sırası, menü.
Dosya tarayıcısı ve toplu işler: binkitap_toplu.lua
Keşif (ne okusam, koleksiyon, bilgi kartı, hedef, uyku ekranı): binkitap_kesif.lua
GitHub'dan güncelleme: binkitap_guncelle.lua
İleti yazma: binkitap_ileti.lua
Okuduklarını aktarma: binkitap_aktar.lua
Kobo Senkron (Kobo notlarını KOReader'a aktarma): binkitap_kobo.lua, binkitap_kobo_*.lua
Yinelenen alıntıları temizleme: binkitap_yineleme.lua
]]

local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local eklenti_dizini = (debug.getinfo(1, "S").source or ""):match("^@(.+)/[^/]+$") or "."

local function yukle(ad)
    local ok, m = pcall(require, ad)
    if ok then return m end
    return dofile(eklenti_dizini .. "/" .. ad .. ".lua")
end

local Api = yukle("binkitap_api")
local Y = yukle("binkitap_yardimci")
local kirp, kisalt = Y.kirp, Y.kisalt

-- Sürüm tek yerde, _meta.lua'da tutulur (güncelleme denetimi de onu okur).
local SURUM = (function()
    local ok, meta = pcall(dofile, eklenti_dizini .. "/_meta.lua")
    return ok and type(meta) == "table" and meta.version or "?"
end)()
local GONDERIM_ARALIGI = 1.5   -- saniye; art arda çok hızlı göndermemek için
local SAYFA_UST_SINIR = 300    -- bir sayfada en fazla bu kadar saniye sayılır (boşta kalma)
local SEANS_ALT_SINIR = 60     -- bundan kısa okuma seansı gönderilmez
local SEANS_UST_SINIR = 4 * 3600

-- Dosya tarayıcısı ve okuyucu ayrı eklenti örnekleri açar; ayarlar ve gönderim
-- kilidi hepsi için ortak olmalı.
local ORTAK = { settings = nil, gonderiliyor = false, wifi_biz_actik = false,
    arka_plan = nil,        -- arka planda gönderim sürüyorsa { gonderilen, hata, hatalar }
    son_etkilesim = 0 }     -- son sayfa çevirme zamanı: okurken araya girmemek için
local ARKA_ARALIK = 3        -- saniye; arka planda iki gönderim arası
local ARKA_SESSIZLIK = 4     -- saniye; sayfa çevirdikten sonra bu kadar beklenir
local TOPLU_ESIK = 5         -- bundan fazla iş tek seferde sıraya girerse arka planda gönderilir

local RENKLER = {
    { kod = "yellow", ad = "Sarı" }, { kod = "orange", ad = "Turuncu" },
    { kod = "red", ad = "Kırmızı" }, { kod = "green", ad = "Yeşil" },
    { kod = "olive", ad = "Zeytin" }, { kod = "cyan", ad = "Camgöbeği" },
    { kod = "blue", ad = "Mavi" }, { kod = "purple", ad = "Mor" },
    { kod = "gray", ad = "Gri" },
}

local KO_DURUMU = {
    complete = Api.DURUM.okudum,
    abandoned = Api.DURUM.yarim,
    reading = Api.DURUM.okuyorum,
    tbr = Api.DURUM.okuyacagim,
}

local BinKitap = WidgetContainer:extend{
    name = "binkitap",
    is_doc_only = false,
}
BinKitap.Api = Api
BinKitap.Y = Y
BinKitap.ORTAK = ORTAK
BinKitap.TOPLU_ESIK = TOPLU_ESIK
BinKitap.SURUM = SURUM
BinKitap.DIZIN = eklenti_dizini

function BinKitap:init()
    if not ORTAK.settings then
        ORTAK.settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/binkitap.lua")
    end
    self.settings = ORTAK.settings
    Api.gunluk = BinKitap.hataKaydet
    self:kimlikYukle()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)

    if self.ui.highlight and self.ui.highlight.addToHighlightDialog then
        self.ui.highlight:addToHighlightDialog("12_binkitap", function(this)
            return {
                text = _("1000Kitap'a gönder"),
                callback = function()
                    local secim = this.selected_text
                    local metin = secim and secim.text
                    local pos = secim and secim.pos0
                    this:onClose()
                    metin = kirp(metin)
                    if metin ~= "" then
                        self:yeniAlinti(metin, pos, nil, "")
                    end
                end,
            }
        end)
    end
    if self.dosyaMenusunuKaydet then self:dosyaMenusunuKaydet() end
    if not self.ui.document and self.ilkAktarimSor then self:ilkAktarimSor() end
    if self.yenilikKontrol then self:yenilikKontrol() end
    -- SimpleUI kuruluysa eylemlerimizi onun Hızlı İşlemler listesine ekle. SimpleUI kendi
    -- ayarlarını yüklemeden önce olmalı: eklentiler alfabetik sırayla başlar (binkitap < simpleui).
    if self.simpleUIKaydet then pcall(self.simpleUIKaydet, self) end
    -- Kobo Senkron bölümü: bir sorun çıkarsa 1000Kitap'ın geri kalanı etkilenmesin
    if self.koboBaslat then
        local ok, hata = pcall(self.koboBaslat, self)
        if not ok then
            logger.err("1000Kitap: Kobo Senkron başlatılamadı", hata)
            BinKitap.hataKaydet("eklenti", "Kobo Senkron", tostring(hata))
            self.kobo = nil
        end
    end
    -- KOReader yeniden açıldıysa yarım kalan kalabalık sırayı sürdür
    if not ORTAK.arka_plan and Api:kimlikVar() and #self:kuyruk() > TOPLU_ESIK and NetworkMgr:isOnline() then
        UIManager:scheduleIn(10, function() self:yavasGonder() end)
    end
end

function BinKitap:onDispatcherRegisterActions()
    Dispatcher:registerAction("binkitap_simdi_gonder", {
        category = "none", event = "BinKitapSimdiGonder",
        title = _("1000Kitap: bekleyenleri gönder"), general = true,
    })
    Dispatcher:registerAction("binkitap_hayalet_modu", {
        category = "none", event = "BinKitapHayaletModu",
        title = _("1000Kitap: hayalet modu aç/kapat"), general = true,
    })
    Dispatcher:registerAction("binkitap_hiz_modu", {
        category = "none", event = "BinKitapHizModu",
        title = _("1000Kitap: hız modu aç/kapat"), general = true,
    })
    Dispatcher:registerAction("binkitap_ileti_yaz", {
        category = "none", event = "BinKitapIletiYaz",
        title = _("1000Kitap: ileti yaz"), general = true,
    })
    Dispatcher:registerAction("binkitap_okuyacaklara_ekle", {
        category = "none", event = "BinKitapOkuyacaklaraEkle",
        title = _("1000Kitap: Okuyacaklarıma ekle"), general = true,
    })
    Dispatcher:registerAction("binkitap_ne_okusam", {
        category = "none", event = "BinKitapNeOkusam",
        title = _("1000Kitap: ne okusam?"), general = true,
    })
    Dispatcher:registerAction("binkitap_ekran", {
        category = "none", event = "BinKitapEkran",
        title = _("1000Kitap: ekranı aç"), general = true,
    })
    if self.koboEylemleriKaydet then self:koboEylemleriKaydet() end
end

---------------------------------------------------------------------------
-- Kimlik ve genel yardımcılar
---------------------------------------------------------------------------

function BinKitap:kimlikYukle()
    -- Öncelik eklenti klasöründeki ayar.lua dosyasında (bilgisayardan düzenlemek kolay)
    local oturum, cihaz, surum, kadi
    local ok, ayar = pcall(dofile, eklenti_dizini .. "/ayar.lua")
    if ok and type(ayar) == "table" then
        oturum = kirp(ayar.oturum_kodu)
        cihaz = kirp(ayar.cihaz_kodu)
        surum = kirp(ayar.app_surumu)
        kadi = kirp(ayar.kullanici_adi)
    end
    if not oturum or oturum == "" then
        oturum = kirp(self.settings:readSetting("oturum_kodu"))
        cihaz = kirp(self.settings:readSetting("cihaz_kodu"))
    end
    if not kadi or kadi == "" then
        kadi = kirp(self.settings:readSetting("kullanici_adi"))
    end
    self.kullanici_adi = kadi ~= "" and kadi:gsub("^@", "") or nil
    Api:setKimlik(oturum, cihaz, surum)
end

function BinKitap:kimlikPenceresi()
    local dialog
    dialog = MultiInputDialog:new{
        title = _("1000Kitap hesap bilgileri"),
        fields = {
            { text = self.settings:readSetting("oturum_kodu") or "", hint = _("Oturum kodu (oturumkodube çerezi)") },
            { text = self.settings:readSetting("cihaz_kodu") or "", hint = _("Cihaz kodu (cik-v2be çerezi)") },
            { text = self.settings:readSetting("kullanici_adi") or "", hint = _("Kullanıcı adı (profil adresindeki)") },
        },
        buttons = {{
            { text = _("Vazgeç"), id = "close", callback = function() UIManager:close(dialog) end },
            {
                text = _("Kaydet"),
                callback = function()
                    local a = dialog:getFields()
                    self.settings:saveSetting("oturum_kodu", kirp(a[1]))
                    self.settings:saveSetting("cihaz_kodu", kirp(a[2]))
                    self.settings:saveSetting("kullanici_adi", kirp(a[3]))
                    self.settings:flush()
                    UIManager:close(dialog)
                    self:kimlikYukle()
                    self:bildir(_("Kaydedildi."))
                    if self.ilkAktarimSor then self:ilkAktarimSor() end
                end,
            },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function BinKitap:kimlikUyarisi()
    UIManager:show(InfoMessage:new{
        text = _("1000Kitap hesap bilgileri girilmemiş.\n\n1000Kitap → Ayarlar → Hesap bilgileri bölümünden ya da eklenti klasöründeki ayar.lua dosyasından girebilirsin."),
    })
end

function BinKitap:kullaniciAdiGerekli()
    if self.kullanici_adi then return self.kullanici_adi end
    UIManager:show(InfoMessage:new{
        text = _("Bu özellik için 1000Kitap kullanıcı adın gerekli (profil adresindeki ad, ör. 1000kitap.com/KullaniciAdin).\n\nAyar.lua dosyasına kullanici_adi olarak ya da 1000Kitap → Ayarlar → Hesap bilgileri'nden ekleyebilirsin."),
    })
    return nil
end

---------------------------------------------------------------------------
-- Hata günlüğü: son 50 hata; aynı hata art arda gelirse sayacı artar
---------------------------------------------------------------------------

local ISLEM_ADI = {
    ["alintilar/alintiEkle"] = "Alıntı", ["koleksiyonlar/not-ayarla"] = "Gizli alıntı",
    ["kitaplar/kitapKutuphanemeEkle"] = "Kitaplık", ["kitaplar/kitapOku"] = "Okuma durumu",
    ["diger/arama"] = "Arama", ["uyeler/kitaplar/liste"] = "Raf listesi", ["iletiler/iletiEkle"] = "İleti",
    ["kitaplar/kitapPuanVer"] = "Puan", ["kitaplar/kitapIncelemeKaydet"] = "İnceleme",
    ["kitaplar/kitapSayfaGuncelle"] = "İlerleme", ["uyeler/okumalar/gunluk/seansTamamla"] = "Okuma seansı",
    ["uye/kitap/modalVeBasimlar"] = "Durum sorgusu", ["kitaplar/basimlar"] = "Baskılar",
    ["kitaplar/kitapCek"] = "Kitap bilgisi",
}
local HATA_TURU = { ag = "bağlantı", yetki = "oturum", sunucu = "1000Kitap reddetti", atlandi = "gönderilmedi" }

--- Günlüğe yazmadan önce hesap kodlarına benzeyen her şeyi gizle.
local function kodlariGizle(m)
    m = tostring(m or "?")
    for _i, k in ipairs({ Api.oturum_kodu, Api.cihaz_kodu }) do
        if type(k) == "string" and #k >= 6 then
            m = m:gsub(k:gsub("%p", "%%%0"), "•••")
        end
    end
    return (m:gsub("%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x", "•••"))
end

function BinKitap.hataKaydet(tur, yer, mesaj)
    local st = ORTAK.settings
    if not st then return end
    mesaj = kodlariGizle(mesaj)
    local g = st:readSetting("hata_gunlugu") or {}
    local son = g[#g]
    local simdi = os.time()
    local islem = ISLEM_ADI[yer or ""] or yer or "?"
    if son and son.islem == islem and son.mesaj == mesaj and simdi - (son.zaman or 0) < 600 then
        son.sayi = (son.sayi or 1) + 1
        son.zaman = simdi
    else
        g[#g + 1] = { zaman = simdi, tur = tur, islem = islem, mesaj = mesaj, sayi = 1 }
        while #g > 50 do table.remove(g, 1) end
    end
    st:saveSetting("hata_gunlugu", g)
    -- Ağ hataları sık ve zararsız: diske her seferinde yazma
    if tur ~= "ag" and tur ~= "atlandi" then st:flush() end
end

function BinKitap:hataSayisi()
    return #(self.settings:readSetting("hata_gunlugu") or {})
end

function BinKitap:hataGunluguMetni()
    local g = self.settings:readSetting("hata_gunlugu") or {}
    if #g == 0 then return _("Kayıtlı hata yok.") end
    local satirlar = {}
    for i = #g, 1, -1 do
        local h = g[i]
        local ust = os.date("%d.%m %H:%M", h.zaman or 0) .. " · " .. h.islem .. " · " .. (HATA_TURU[h.tur] or h.tur or "hata")
        if (h.sayi or 1) > 1 then ust = ust .. T(_(" (%1 kez)"), h.sayi) end
        satirlar[#satirlar + 1] = ust .. "\n" .. h.mesaj
    end
    return table.concat(satirlar, "\n\n")
end

function BinKitap:hataGunluguMenusu()
    return {
        text_func = function() return T(_("Hata günlüğü (%1)"), self:hataSayisi()) end,
        sub_item_table = {
            {
                text = _("Göster"),
                callback = function()
                    local ok, TextViewer = pcall(require, "ui/widget/textviewer")
                    local metin = self:hataGunluguMetni()
                    if ok and TextViewer then
                        UIManager:show(TextViewer:new{ title = _("1000Kitap hata günlüğü"), text = metin })
                    else
                        UIManager:show(InfoMessage:new{ text = metin })
                    end
                end,
            },
            {
                text = _("Temizle"),
                enabled_func = function() return self:hataSayisi() > 0 end,
                callback = function()
                    self.settings:delSetting("hata_gunlugu")
                    self.settings:flush()
                    self:bildir(_("Hata günlüğü temizlendi."))
                end,
            },
        },
        help_text = _("1000Kitap'a gönderilemeyen işlemler ve bağlantı sorunları burada tarihiyle durur. Bir sorun olursa buradakini yazman yeterli."),
        separator = true,
    }
end

function BinKitap:bildir(metin, sure)
    UIManager:show(InfoMessage:new{ text = metin, timeout = sure or 3 })
end

function BinKitap:hataGoster(metin)
    UIManager:show(InfoMessage:new{ text = metin, icon = "notice-warning" })
end

function BinKitap:bekle(metin)
    local m = InfoMessage:new{ text = metin }
    UIManager:show(m)
    UIManager:forceRePaint()
    return m
end

function BinKitap:baglantiTesti()
    if not Api:kimlikVar() then return self:kimlikUyarisi() end
    local kitap = self:kitapBilgisi()
    local sonuc, err = Api:okumaDurumu(kitap and kitap.id or "24319")
    if not sonuc then return self:hataGoster(err) end
    local metin = _("Bağlantı çalışıyor.")
    if kitap then
        metin = metin .. "\n\n" .. T(_("“%1” için 1000Kitap'taki durumun: %2"),
            kitap.adi, Api.DURUM_ADI[sonuc.durum] or tostring(sonuc.durum))
    end
    if not self.kullanici_adi then
        metin = metin .. "\n\n" .. _("Kullanıcı adı girilmemiş; Ne okusam, koleksiyon ve uyku ekranı özellikleri için gerekli.")
    end
    UIManager:show(InfoMessage:new{ text = metin })
end

---------------------------------------------------------------------------
-- Kitap eşleştirme
---------------------------------------------------------------------------

function BinKitap:acikDosya()
    return self.ui.document and self.ui.document.file
end

--- Açık kitabın 1000Kitap eşi (yoksa nil).
function BinKitap:kitapBilgisi()
    if not (self.ui.document and self.ui.doc_settings) then return nil end
    local k = self.ui.doc_settings:readSetting("binkitap")
    if type(k) == "table" and k.id then return k end
    -- Dosya tarayıcısında (kitap açılmadan) yapılmış eşleşme
    local yol = self:acikDosya()
    local eslesmeler = self.settings:readSetting("eslesmeler")
    if yol and type(eslesmeler) == "table" and type(eslesmeler[yol]) == "table" then
        k = {}
        for a, v in pairs(eslesmeler[yol]) do k[a] = v end
        self.ui.doc_settings:saveSetting("binkitap", k)
        return k
    end
    return nil
end

--- Bir dosyanın eşleşmesini eklenti ayarlarına yazar (açık olmasa da).
-- ertele: ayar dosyasını hemen yazma (toplu işlerde arada bir yazılır)
function BinKitap:eslesmeKaydet(yol, kitap, ertele)
    if not yol or not kitap or not kitap.id then return end
    local eslesmeler = self.settings:readSetting("eslesmeler") or {}
    local onceki = eslesmeler[yol]
    local yeni_onay = onceki and onceki.otomatik and not kitap.otomatik and onceki.id == kitap.id
    if self.settings:isTrue("kitapliga_ekle") and not kitap.otomatik and not self:hayaletMi(kitap.id)
            and (not onceki or onceki.id ~= kitap.id or yeni_onay) then
        if onceki and onceki.id ~= kitap.id then
            -- sadece eklentinin kendi eklediği eski baskıyı çıkar; kullanıcının önceden kitaplığında olana dokunma
            self:siraya({ tur = "kitaplik_cikar", kitap_id = onceki.id, kitap_adi = onceki.adi, otomatik = true })
        end
        self:siraya({ tur = "kitaplik_ekle", kitap_id = kitap.id, kitap_adi = kitap.adi, otomatik = true })
    end
    local atlanan = self.settings:readSetting("kutuphane_atlanan")
    if type(atlanan) == "table" and atlanan[yol] then
        atlanan[yol] = nil
        self.settings:saveSetting("kutuphane_atlanan", atlanan)
    end
    -- Yanlış eşleşme düzeltildiyse, kitap açık olmasa da dosyanın gönderim kayıtları yeni kitaba ayrılır
    -- (açık kitapta bunu kitapSecildi / baskiSec zaten yapar)
    if onceki and onceki.id ~= nil and tostring(onceki.id) ~= tostring(kitap.id) and yol ~= self:acikDosya() then
        self:dosyaKitapDegisti(yol, kitap, onceki.id)
    end
    eslesmeler[yol] = { id = kitap.id, adi = kitap.adi, yazar = kitap.yazar, basili_sayfa = kitap.basili_sayfa,
        yayinevi = kitap.yayinevi, otomatik = kitap.otomatik or nil }
    self.settings:saveSetting("eslesmeler", eslesmeler)
    local dosyalar = self.settings:readSetting("kitap_dosyalari") or {}
    dosyalar[tostring(kitap.id)] = yol
    self.settings:saveSetting("kitap_dosyalari", dosyalar)
    if not ertele then self.settings:flush() end
end

function BinKitap:dosyaEslesmesi(yol)
    local eslesmeler = self.settings:readSetting("eslesmeler")
    return type(eslesmeler) == "table" and eslesmeler[yol] or nil
end

function BinKitap:kitapKaydetAyar(kitap)
    self.ui.doc_settings:saveSetting("binkitap", kitap)
    if self.ui.doc_settings.flush then self.ui.doc_settings:flush() end
    self:eslesmeKaydet(self:acikDosya(), kitap)
end

function BinKitap:belgeBilgisi()
    local props = self.ui.doc_props
    if not props and self.ui.document and self.ui.document.getProps then
        local ok, p = pcall(self.ui.document.getProps, self.ui.document)
        if ok then props = p end
    end
    props = props or {}
    -- doc_props bazen tanımlayıcıları içermez; belgeden de dene
    if not props.identifiers and self.ui.document and self.ui.document.getProps then
        local ok, p = pcall(self.ui.document.getProps, self.ui.document)
        if ok and type(p) == "table" and p.identifiers then
            props = setmetatable({ identifiers = p.identifiers }, { __index = props })
        end
    end
    local baslik = kirp(props.display_title or props.title)
    if baslik == "" then baslik = Y.dosyaAdindanBaslik(self:acikDosya()) end
    return {
        baslik = baslik,
        yazar = kirp((props.authors or ""):gsub("\n.*", "")),
        isbn = Y.isbnBul(props),
        kitap_id = Y.binkitapIdBul(props),
    }
end

--- ISBN ya da Calibre'deki 1000kitap kimliğiyle sormadan eşleştirmeyi dener.
-- Dönüş: kitap {id, adi, yazar} ya da nil
function BinKitap:kesinEslesme(bilgi)
    if bilgi.kitap_id then
        local b = Api:kitapBilgisi(bilgi.kitap_id)
        if b then return { id = b.id, adi = b.adi, yazar = b.yazar, basili_sayfa = b.sayfa } end
    end
    if bilgi.isbn then
        local sonuc = Api:kitapAra(bilgi.isbn)
        if sonuc and #sonuc == 1 then return sonuc[1] end
        -- Birden çok sonuç geldiyse ISBN'i tutan baskıyı bul
        for i = 1, math.min(3, sonuc and #sonuc or 0) do
            local b = Api:kitapBilgisi(sonuc[i].id)
            if b and b.isbn:gsub("[%-%s]", "") == bilgi.isbn then
                return { id = b.id, adi = b.adi, yazar = b.yazar, basili_sayfa = b.sayfa, yayinevi = b.yayinevi }
            end
        end
    end
    return nil
end

function BinKitap:kitapEslestir(sonra, onceki_sorgu)
    local bilgi = self:belgeBilgisi()
    if not onceki_sorgu and (bilgi.isbn or bilgi.kitap_id) then
        NetworkMgr:runWhenOnline(function()
            local kitap = self:kesinEslesme(bilgi)
            if kitap then
                self:kitapSecildi(kitap, sonra)
            else
                self:aramaPenceresi(kirp(bilgi.baslik .. " " .. bilgi.yazar), function(s) self:kitapSecildi(s, sonra) end)
            end
        end)
        return
    end
    self:aramaPenceresi(onceki_sorgu or kirp(bilgi.baslik .. " " .. bilgi.yazar),
        function(s) self:kitapSecildi(s, sonra) end)
end

--- Arama kutusu → sonuç listesi → secildi(sonuc)
function BinKitap:aramaPenceresi(sorgu, secildi, baslik)
    local dialog
    dialog = InputDialog:new{
        title = baslik or _("1000Kitap'ta kitap ara"),
        input = sorgu,
        buttons = {{
            { text = _("Vazgeç"), id = "close", callback = function() UIManager:close(dialog) end },
            {
                text = _("Ara"),
                is_enter_default = true,
                callback = function()
                    local q = kirp(dialog:getInputText())
                    UIManager:close(dialog)
                    if q ~= "" then self:aramaYap(q, secildi) end
                end,
            },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

--- Arama sonuçlarına yayınevi (ve basılı sayfa) ekler; öğrendiklerini hatırlar.
function BinKitap:yayineviEkle(sonuclar, en_fazla)
    local onbellek = self.settings:readSetting("kitap_onbellek") or {}
    local degisti = false
    for i, s in ipairs(sonuclar) do
        if i > (en_fazla or 6) then break end
        local o = onbellek[s.id]
        if not o then
            local b = Api:kitapBilgisi(s.id)
            if b then
                o = { yayinevi = b.yayinevi, sayfa = b.sayfa, yil = b.baski_yili }
                onbellek[s.id] = o
                degisti = true
            end
        end
        if o then
            s.yayinevi = o.yayinevi
            s.yil = o.yil
            s.basili_sayfa = s.basili_sayfa or o.sayfa
        end
    end
    if degisti then
        local n = 0
        for _k in pairs(onbellek) do n = n + 1 end
        if n > 1000 then onbellek = {} end
        self.settings:saveSetting("kitap_onbellek", onbellek)
        self.settings:flush()
    end
end

--- Listelerde satırın sağındaki yazı. KOReader bu yazı satırdan genişse çöktüğü için
-- (MenuItem'da eksi genişlik) her zaman kısa tutulur: en fazla 32 harf.
--- İlerleme yüzdesi: "%42" (Türkçede işaret önde). T() şablonuna değer olarak verilir.
function BinKitap.yuzde(i, n)
    i, n = tonumber(i) or 0, tonumber(n) or 0
    if n <= 0 then return "%0" end
    return "%" .. math.max(0, math.min(100, math.floor(i / n * 100)))
end

function BinKitap.sagYazi(s)
    if s == nil then return nil end
    s = tostring(s):gsub("%s+", " ")
    if s == "" then return nil end
    local harf = 0
    for i = 1, #s do
        local b = s:byte(i)
        if b < 0x80 or b >= 0xC0 then
            harf = harf + 1
            if harf > 32 then return s:sub(1, i - 1) .. "…" end
        end
    end
    return s
end

--- 1000Kitap genel puanı, kısa: "★ 7,8"
function BinKitap.puanYazi(puan)
    puan = Api.puanOku(puan)
    if not puan then return nil end
    return "★ " .. (string.format("%.1f", puan):gsub("%.", ","))
end

function BinKitap.kitapEtiketi(s)
    local etiket = s.adi
    if s.yazar and s.yazar ~= "" then etiket = etiket .. " — " .. s.yazar end
    local ek = {}
    if s.yayinevi and s.yayinevi ~= "" then ek[#ek + 1] = s.yayinevi end
    if s.yil and s.yil ~= "" and s.yil ~= "0" then ek[#ek + 1] = s.yil end
    if #ek > 0 then etiket = etiket .. " · " .. table.concat(ek, ", ") end
    local p = BinKitap.puanYazi(s.puan)
    if p then etiket = etiket .. " · " .. p end
    return etiket
end

function BinKitap:aramaYap(q, secildi, ek_dugmeler)
    NetworkMgr:runWhenOnline(function()
        local bekle = self:bekle(_("1000Kitap'ta aranıyor…"))
        local sonuclar, err = Api:kitapAra(q)
        if sonuclar then self:yayineviEkle(sonuclar, 6) end
        UIManager:close(bekle)
        if not sonuclar then return self:hataGoster(err) end
        self:sonucListesi(q, sonuclar, secildi, ek_dugmeler)
    end)
end

function BinKitap:sonucListesi(q, sonuclar, secildi, ek_dugmeler)
    local dialog
    local buttons = {}
    for i, s in ipairs(sonuclar) do
        if i > 8 then break end
        buttons[#buttons + 1] = {{
            text = BinKitap.kitapEtiketi(s),
            align = "left",
            callback = function()
                UIManager:close(dialog)
                secildi(s)
            end,
        }}
    end
    if #sonuclar == 0 then
        buttons[#buttons + 1] = {{ text = T(_("“%1” için sonuç yok"), q), enabled = false }}
    end
    local alt = {
        {
            text = _("Yeniden ara"),
            callback = function()
                UIManager:close(dialog)
                self:aramaPenceresi(q, secildi)
            end,
        },
    }
    for _i, d in ipairs(ek_dugmeler or {}) do
        alt[#alt + 1] = {
            text = d.text,
            callback = function()
                UIManager:close(dialog)
                d.callback()
            end,
        }
    end
    alt[#alt + 1] = { text = _("Vazgeç"), callback = function() UIManager:close(dialog) end }
    buttons[#buttons + 1] = alt
    dialog = ButtonDialog:new{ title = _("Hangi kitap?"), buttons = buttons }
    UIManager:show(dialog)
end

--- Gözden geçirmede toplu onaylanan (otomatik) eşleşmeyi kitap açılınca doğrulatır.
-- devam(kitap): eşleşme doğrulandıktan ya da değiştirildikten sonra çağrılır.
function BinKitap:otomatikEslesmeSor(kitap, devam)
    local dialog
    local function sonra()
        if devam then
            local k = self:kitapBilgisi()
            if k and not k.otomatik then devam(k) end
        end
    end
    dialog = ButtonDialog:new{
        title = T(_("Bu kitap 1000Kitap'ta otomatik eşleştirildi:\n\n%1\n\nYanlış olabilir. Doğrulayana kadar bu kitap için durum, ilerleme ve renkli vurgular kendiliğinden gönderilmez."),
            BinKitap.kitapEtiketi(kitap)),
        title_align = "left",
        buttons = {
            {
                { text = _("Doğru"), callback = function()
                    UIManager:close(dialog)
                    kitap.otomatik = nil
                    self:kitapKaydetAyar(kitap)
                    self:bildir(_("Eşleşme onaylandı."), 2)
                    sonra()
                end },
                { text = _("Baskıyı değiştir"), callback = function()
                    UIManager:close(dialog)
                    self:baskiSec()
                end },
            },
            {
                { text = _("Başka kitap ara"), callback = function()
                    UIManager:close(dialog)
                    self:kitapEslestir(sonra)
                end },
                { text = _("Sonra"), callback = function() UIManager:close(dialog) end },
            },
        },
    }
    UIManager:show(dialog)
end

--- Yanlış eşleşme düzeltilince: gönderilmiş vurgular ve durumlar önceki kitaba aitti. Önceki kitabın
-- kayıtları saklanır (aynı kitaba dönülürse geri gelir); yeni kitapta vurgular yeniden gönderilebilir olur.
function BinKitap:kitapDegisince(kitap, eski_id)
    local ds = self.ui and self.ui.doc_settings
    if not self:gonderimKayitlariAyir(ds, kitap, eski_id) then return false end
    for _i, alan in ipairs({ "okuyorum_islendi", "okudum_islendi", "son_ko_durum", "bitis_reddedildi" }) do
        kitap[alan] = nil
    end
    return true
end

--- Yüklü gönderim kayıtlarını, hangi kitaba ait olduklarını koruyarak yeni kitabınkine çevirir.
-- Önceki kitabın kayıtları saklanır, yeni kitabın kayıtları yüklenir. Tekrar çağrılırsa bir şey yapmaz.
-- Değişiklik yaptıysa true döner. ds: kitabın ayar dosyası (açık ya da sidecar).
function BinKitap:gonderimKayitlariAyir(ds, kitap, eski_id)
    if not ds or kitap.id == nil then return false end
    local yeni = tostring(kitap.id)
    local aktif = ds:readSetting("binkitap_gonderilen_kitap")
    if aktif == nil then aktif = eski_id end
    if aktif == nil then
        ds:saveSetting("binkitap_gonderilen_kitap", yeni)
        if ds.flush then ds:flush() end
        return false
    end
    if tostring(aktif) == yeni then return false end
    local saklanan = ds:readSetting("binkitap_gonderilen_kitaplar") or {}
    saklanan[tostring(aktif)] = ds:readSetting("binkitap_gonderilen") or {}
    ds:saveSetting("binkitap_gonderilen_kitaplar", saklanan)
    ds:saveSetting("binkitap_gonderilen", saklanan[yeni] or {})
    ds:saveSetting("binkitap_gonderilen_kitap", yeni)
    if ds.flush then ds:flush() end
    logger.info("1000Kitap: kitap değişti, gönderim kayıtları ayrıldı", tostring(aktif), yeni)
    return true
end

--- Kitap açık değilken dosya listesinden eşleşme değişince: dosyanın gönderim kayıtlarını ve
-- kitap bilgisini (sidecar'da varsa) yeni kitaba göre ayırır. Açık dosya için kitapDegisince kullanılır.
function BinKitap:dosyaKitapDegisti(yol, kitap, eski_id)
    local ok, DocSettings = pcall(require, "docsettings")
    if not (ok and DocSettings and DocSettings:hasSidecarFile(yol)) then return end
    local ds = DocSettings:open(yol)
    if not ds then return end
    local kitap_bilgisi = ds:readSetting("binkitap")
    self:gonderimKayitlariAyir(ds, kitap, eski_id)
    if type(kitap_bilgisi) == "table" and tostring(kitap_bilgisi.id) ~= tostring(kitap.id) then
        local yeni = { renk_baslangic = kitap_bilgisi.renk_baslangic }
        for _i, alan in ipairs({ "id", "adi", "yazar", "basili_sayfa", "yayinevi", "otomatik" }) do
            yeni[alan] = kitap[alan]
        end
        ds:saveSetting("binkitap", yeni)
    end
    if ds.flush then ds:flush() end
end

--- Elle silinmiş bir vurgu: 1000Kitap'a gitmedi. Otomatik gönderim onu kendiliğinden yeniden sıraya almaz,
-- ama "Bu kitabın vurgularını gönder" listesinde görünür. Gönderilince ya da geri alınınca kalkar.
function BinKitap:vurguSilinmeIsaretle(kitap_id, anahtar, sil)
    if kitap_id == nil or not anahtar then return end
    local s = self.settings:readSetting("silinen_vurgular")
    if type(s) ~= "table" then s = {} end
    local kimlik = tostring(kitap_id)
    if sil then
        s[kimlik] = s[kimlik] or {}
        s[kimlik][anahtar] = true
    elseif type(s[kimlik]) == "table" then
        s[kimlik][anahtar] = nil
        if next(s[kimlik]) == nil then s[kimlik] = nil end
    end
    self.settings:saveSetting("silinen_vurgular", s)
end

function BinKitap:vurguSilindiMi(kitap_id, anahtar)
    local s = self.settings:readSetting("silinen_vurgular")
    local k = type(s) == "table" and s[tostring(kitap_id)]
    return type(k) == "table" and k[anahtar] == true
end

--- Gönderilen vurguların 1000Kitap alıntı kimliği. Vurgu açıkta silinince 1000Kitap'tan da sormak ve
-- yanlış kitaba gidenleri listelemek için kullanılır. Biçim:
-- { [dosya] = { [kayıt anahtarı] = { anahtar, kitap_id, id, soz, zaman } } }
-- Kayıt anahtarı vurgu + kitaptır: aynı vurgu iki kitaba gittiyse iki kayıt tutulur.
local GONDERILEN_ALINTI_SINIRI = 500

local function metniDuzenle(s)
    return (kirp(s or ""):gsub("%s+", " "))
end

function BinKitap:gonderilenAnahtar(vurgu_anahtari, kitap_id)
    return tostring(vurgu_anahtari) .. "@" .. tostring(kitap_id)
end

function BinKitap:gonderilenAlintilar()
    local s = self.settings:readSetting("gonderilen_alintilar")
    return type(s) == "table" and s or {}
end

function BinKitap:gonderilenAlintiKaydet(oge, sonuc)
    if oge.tur ~= "alinti" or not oge.vurgu_anahtari or not oge.dosya then return end
    local kimlik = type(sonuc) == "table" and type(sonuc._sonuc) == "table" and sonuc._sonuc.id or nil
    local s = self:gonderilenAlintilar()
    s[oge.dosya] = s[oge.dosya] or {}
    s[oge.dosya][self:gonderilenAnahtar(oge.vurgu_anahtari, oge.kitap_id)] = {
        anahtar = oge.vurgu_anahtari, kitap_id = oge.kitap_id,
        id = kimlik and tostring(kimlik) or nil, soz = oge.soz, zaman = os.time(),
    }
    -- En eski kayıtlar düşer; toplam sınırın altında kalır
    local liste = {}
    for dosya, kayitlar in pairs(s) do
        for skey, kayit in pairs(kayitlar) do
            liste[#liste + 1] = { dosya = dosya, skey = skey, zaman = kayit.zaman or 0 }
        end
    end
    if #liste > GONDERILEN_ALINTI_SINIRI then
        table.sort(liste, function(x, y) return x.zaman < y.zaman end)
        for i = 1, #liste - GONDERILEN_ALINTI_SINIRI do
            local x = liste[i]
            s[x.dosya][x.skey] = nil
            if next(s[x.dosya]) == nil then s[x.dosya] = nil end
        end
    end
    self.settings:saveSetting("gonderilen_alintilar", s)
end

--- Açık kitapta 1000Kitap'a gönderilmiş ama artık vurgu olarak bulunmayan kayıtlar.
-- Anahtarı değişmiş olsa bile aynı metni taşıyan bir vurgu varsa silinmiş sayılmaz.
function BinKitap:silinenGonderilenAlintilar()
    local dosya = self:acikDosya()
    local kayitlar = dosya and self:gonderilenAlintilar()[dosya]
    if type(kayitlar) ~= "table" or next(kayitlar) == nil then return {} end
    local liste = self.ui.annotation and self.ui.annotation.annotations
    if type(liste) ~= "table" then return {} end
    local anahtarlar, metinler = {}, {}
    for _i, a in ipairs(liste) do
        anahtarlar[self:vurguAnahtari(a)] = true
        metinler[metniDuzenle(a.text)] = true
    end
    local silinen = {}
    for skey, kayit in pairs(kayitlar) do
        local metin = metniDuzenle(kayit.soz)
        if not anahtarlar[kayit.anahtar] and not (metin ~= "" and metinler[metin]) then
            silinen[#silinen + 1] = { skey = skey, kayit = kayit }
        end
    end
    return silinen
end

--- Kayıtları listeden çıkarır (sorulurken ya da silinirken; hata olursa GeriYaz ile döner).
function BinKitap:gonderilenAlintilariCikar(dosya, kayit_listesi)
    local s = self:gonderilenAlintilar()
    if not s[dosya] then return end
    for _i, x in ipairs(kayit_listesi) do s[dosya][x.skey] = nil end
    if next(s[dosya]) == nil then s[dosya] = nil end
    self.settings:saveSetting("gonderilen_alintilar", s)
end

-- Silme olmadıysa kayıtları geri koyar; bir sonraki vurgu değişikliğinde yeniden sorulur.
function BinKitap:gonderilenAlintilariGeriYaz(dosya, kayit_listesi)
    local s = self:gonderilenAlintilar()
    s[dosya] = s[dosya] or {}
    for _i, x in ipairs(kayit_listesi) do s[dosya][x.skey] = s[dosya][x.skey] or x.kayit end
    self.settings:saveSetting("gonderilen_alintilar", s)
end

--- Düzeltmeden önce yanlış kitaba gönderilmiş alıntılar: kaydın kitabı şu anki kitap değil.
function BinKitap:yanlisKitapAlintilari()
    local dosya = self:acikDosya()
    local kitap = dosya and self:kitapBilgisi()
    local kayitlar = kitap and self:gonderilenAlintilar()[dosya]
    local liste = {}
    if type(kayitlar) ~= "table" then return liste, dosya end
    for skey, kayit in pairs(kayitlar) do
        if tostring(kayit.kitap_id) ~= tostring(kitap.id) then
            liste[#liste + 1] = { skey = skey, kayit = kayit }
        end
    end
    table.sort(liste, function(x, y) return (x.kayit.zaman or 0) < (y.kayit.zaman or 0) end)
    return liste, dosya
end

--- Silinen gönderilmiş vurguların 1000Kitap'taki alıntılarını da silmek isteyip istemediğini sorar.
-- Varsayılan "Hayır": yalnızca "Sil" onayıyla 1000Kitap'a yazılır.
function BinKitap:silinenAlintilariSor()
    local silinenler = self:silinenGonderilenAlintilar()
    if #silinenler == 0 then return end
    local dosya = self:acikDosya()
    -- Aynı silme iki kez sorulmasın diye kayıtlar hemen ayrılır
    self:gonderilenAlintilariCikar(dosya, silinenler)
    local metin
    if #silinenler == 1 then
        metin = T(_("Sildiğin vurgu 1000Kitap'ta alıntı olarak da gönderilmişti:\n\n“%1”\n\n1000Kitap'tan da silinsin mi? Bu işlem geri alınamaz."),
            kisalt(silinenler[1].kayit.soz, 160))
    else
        metin = T(_("Sildiğin vurgu 1000Kitap'ta %1 yerde alıntı olarak gönderilmişti.\n\n1000Kitap'tan da silinsin mi? Bu işlem geri alınamaz."), #silinenler)
    end
    UIManager:show(ConfirmBox:new{
        text = metin,
        ok_text = _("Sil"),
        cancel_text = _("Hayır"),
        ok_callback = function() self:alintilariUyeliktenSil(dosya, silinenler) end,
    })
end

--- Menü: yanlış kitapta kalan alıntılar. Kapanıp kaybolmaz; istenince 1000Kitap'tan silinir.
function BinKitap:yanlisKitapOgesi()
    return {
        text_func = function()
            return T(_("Yanlış kitaba giden alıntılar (%1)"), #self:yanlisKitapAlintilari())
        end,
        help_text = _("Kitabı yanlış seçip doğrusunu seçtiysen eski kitaba giden alıntılar burada durur. Sil dersen 1000Kitap'tan silinir; doğru kitaba gönderilenler etkilenmez."),
        callback = function()
            local liste, dosya = self:yanlisKitapAlintilari()
            if #liste == 0 then return self:bildir(_("Yanlış kitaba giden alıntı yok.")) end
            UIManager:show(ConfirmBox:new{
                text = T(_("Yanlış kitaba gönderdiğin %1 alıntı 1000Kitap'tan silinsin mi?\n\nBu işlem geri alınamaz. Doğru kitaba gönderilenler etkilenmez."), #liste),
                ok_text = _("Sil"),
                cancel_text = _("Vazgeç"),
                ok_callback = function()
                    self:gonderilenAlintilariCikar(dosya, liste)
                    self:alintilariUyeliktenSil(dosya, liste)
                end,
            })
        end,
    }
end

--- Gönderim yanıtı alıntı kimliğini vermediyse kullanıcının 1000Kitap alıntılarında metne göre arar.
function BinKitap:alintiKimligiBul(kayit)
    local kadi = self.kullanici_adi
    local hedef = metniDuzenle(kayit.soz)
    if not kadi or hedef == "" or not kayit.kitap_id then return nil end
    local sayfalama_bilgisi
    for _i = 1, 10 do
        local liste, ikinci, ucuncu = Api:okurAlintilari(kadi, sayfalama_bilgisi, kayit.kitap_id)
        if not liste then return nil, ikinci, ucuncu end
        for _j, q in ipairs(liste) do
            if q.id and metniDuzenle(q.soz) == hedef then return tostring(q.id) end
        end
        if not ikinci then return nil end
        sayfalama_bilgisi = ikinci
    end
    return nil
end

--- Onaylanan alıntıları 1000Kitap'tan siler. Hata olursa kalanları yeniden kaydeder.
function BinKitap:alintilariUyeliktenSil(dosya, silinenler)
    NetworkMgr:runWhenOnline(function()
        local bekle = self:bekle(_("1000Kitap'tan siliniyor…"))
        local silinen, bulunamayan = 0, 0
        for i, x in ipairs(silinenler) do
            local kimlik, err = x.kayit.id, nil
            if not kimlik then kimlik, err = self:alintiKimligiBul(x.kayit) end
            if err then
                UIManager:close(bekle)
                local kalan = {}
                for j = i, #silinenler do kalan[#kalan + 1] = silinenler[j] end
                self:gonderilenAlintilariGeriYaz(dosya, kalan)
                return self:hataGoster(T(_("1000Kitap'a ulaşılamadı: %1"), tostring(err)))
            elseif not kimlik then
                bulunamayan = bulunamayan + 1
            else
                local sonuc, silme_err, silme_tur = Api:alintiKaldir(kimlik)
                if sonuc then
                    silinen = silinen + 1
                elseif silme_tur == "sunucu" then
                    bulunamayan = bulunamayan + 1 -- 1000Kitap'ta zaten yok
                else
                    UIManager:close(bekle)
                    local kalan = {}
                    for j = i, #silinenler do kalan[#kalan + 1] = silinenler[j] end
                    self:gonderilenAlintilariGeriYaz(dosya, kalan)
                    return self:hataGoster(T(_("1000Kitap'a ulaşılamadı: %1"), tostring(silme_err or "?")))
                end
            end
        end
        UIManager:close(bekle)
        local mesajlar = {}
        if silinen > 0 then mesajlar[#mesajlar + 1] = T(_("%1 alıntı 1000Kitap'tan silindi."), silinen) end
        if bulunamayan > 0 then
            mesajlar[#mesajlar + 1] = T(_("%1 alıntı 1000Kitap'ta bulunamadı (zaten silinmiş olabilir)."), bulunamayan)
        end
        self:bildir(table.concat(mesajlar, "\n"), 5)
    end)
end

function BinKitap:kitapSecildi(s, sonra)
    local eski = self:kitapBilgisi()
    local kitap = { id = s.id, adi = s.adi, yazar = s.yazar, basili_sayfa = s.basili_sayfa, yayinevi = s.yayinevi }
    if eski then
        for _i, alan in ipairs({ "okuyorum_islendi", "okudum_islendi", "son_ko_durum", "renk_baslangic", "bitis_reddedildi" }) do
            kitap[alan] = eski[alan]
        end
    end
    if not kitap.basili_sayfa or not kitap.yayinevi then
        local b = Api:kitapBilgisi(s.id)
        if b then
            kitap.basili_sayfa = kitap.basili_sayfa or b.sayfa
            kitap.yayinevi = kitap.yayinevi or b.yayinevi
        end
    end
    if not kitap.renk_baslangic then kitap.renk_baslangic = os.date("%Y-%m-%d %H:%M:%S") end
    self:kitapDegisince(kitap, eski and eski.id)
    self:kitapKaydetAyar(kitap)
    local yanlis = #self:yanlisKitapAlintilari()
    if yanlis > 0 then
        self:bildir(T(_("Eşleşti: %1"), kitap.adi) .. "\n"
            .. T(_("Eski kitaba giden %1 alıntı var; menüde “Yanlış kitaba giden alıntılar” ile silebilirsin."), yanlis), 6)
    else
        self:bildir(T(_("Eşleşti: %1"), kitap.adi), 2)
    end
    self:acilistaOkuyorum(kitap)
    if sonra then UIManager:scheduleIn(0.5, sonra) end
end

--- Eşleşen kitabın baskısını değiştirir (sayfa numaraları baskıya göre değişir).
function BinKitap:baskiSec(sayfalama_bilgisi, onceki)
    local kitap = self:kitapBilgisi()
    if not kitap then return self:kitapEslestir(function() self:baskiSec() end) end
    NetworkMgr:runWhenOnline(function()
        local bekle = self:bekle(_("Baskılar getiriliyor…"))
        local liste, sonraki = Api:basimlar(kitap.id, sayfalama_bilgisi)
        UIManager:close(bekle)
        if not liste then return self:hataGoster(sonraki) end
        local tumu = {}
        for _i, b in ipairs(onceki or {}) do tumu[#tumu + 1] = b end
        for _i, b in ipairs(liste) do tumu[#tumu + 1] = b end
        local dialog
        local buttons = {}
        for _i, b in ipairs(tumu) do
            local ek = {}
            if b.yayinevi ~= "" then ek[#ek + 1] = b.yayinevi end
            if b.yil ~= "" and b.yil ~= "0" then ek[#ek + 1] = b.yil end
            if b.sayfa then ek[#ek + 1] = T(_("%1 sayfa"), b.sayfa) end
            local etiket = b.adi .. (#ek > 0 and (" — " .. table.concat(ek, ", ")) or "")
            if b.id == kitap.id then etiket = "✓ " .. etiket end
            buttons[#buttons + 1] = {{
                text = etiket,
                align = "left",
                callback = function()
                    UIManager:close(dialog)
                    local eski_id = kitap.id
                    kitap.id, kitap.adi, kitap.basili_sayfa = b.id, b.adi, b.sayfa or kitap.basili_sayfa
                    kitap.yayinevi = b.yayinevi
                    kitap.otomatik = nil -- baskıyı kendin seçtin: eşleşme onaylandı
                    self:kitapDegisince(kitap, eski_id)
                    self:kitapKaydetAyar(kitap)
                    self:bildir(T(_("Baskı: %1"), etiket), 2)
                end,
            }}
        end
        local alt = {}
        if sonraki then
            alt[#alt + 1] = {
                text = _("Daha fazla"),
                callback = function()
                    UIManager:close(dialog)
                    self:baskiSec(sonraki, tumu)
                end,
            }
        end
        alt[#alt + 1] = { text = _("Vazgeç"), callback = function() UIManager:close(dialog) end }
        buttons[#buttons + 1] = alt
        dialog = ButtonDialog:new{ title = _("Hangi baskıyı okuyorsun?"), buttons = buttons }
        UIManager:show(dialog)
    end)
end

---------------------------------------------------------------------------
-- Basılı sayfa numarası
---------------------------------------------------------------------------

function BinKitap:mevcutYuzde()
    local doc = self.ui.document
    if not doc or not doc.getPageCount or not self.ui.getCurrentPage then return nil end
    local toplam = doc:getPageCount()
    local sayfa = self.ui:getCurrentPage()
    if not toplam or toplam <= 0 or not sayfa then return nil end
    return math.max(0, math.min(1, sayfa / toplam))
end

function BinKitap:basiliSayfa(pos, pageno)
    local doc = self.ui.document
    if not doc then return nil end
    -- 1) EPUB'da yayıncının sayfa listesi (referans sayfa) varsa onu kullan
    if type(pos) == "string" and self.ui.pagemap and self.ui.pagemap.wantsPageLabels
            and self.ui.pagemap:wantsPageLabels() and self.ui.pagemap.getXPointerPageLabel then
        local ok, etiket = pcall(self.ui.pagemap.getXPointerPageLabel, self.ui.pagemap, pos)
        if ok and tonumber(etiket) then return tonumber(etiket) end
    end
    -- 2) KOReader sayfası
    local sayfa = pageno
    if not sayfa then
        if type(pos) == "string" and doc.getPageFromXPointer then
            sayfa = doc:getPageFromXPointer(pos)
        elseif type(pos) == "table" and pos.page then
            sayfa = pos.page
        elseif type(pos) == "number" then
            sayfa = pos
        elseif self.ui.getCurrentPage then
            sayfa = self.ui:getCurrentPage()
        end
    end
    if not sayfa then return nil end
    if self.ui.paging then return sayfa end -- PDF/DjVu: sayfa zaten basılı sayfaya yakın
    -- 3) EPUB: okunan yüzdeyi 1000Kitap'taki basılı sayfa sayısına oranla
    local kitap = self:kitapBilgisi()
    local basili = kitap and tonumber(kitap.basili_sayfa)
    local toplam = doc.getPageCount and doc:getPageCount()
    if basili and toplam and toplam > 0 then
        return math.max(1, math.min(basili, math.floor(sayfa / toplam * basili + 0.5)))
    end
    return sayfa
end

---------------------------------------------------------------------------
-- Alıntı ve özel not
---------------------------------------------------------------------------

function BinKitap:yeniAlinti(metin, pos, pageno, not_metni, on_sirada)
    local kitap = self:kitapBilgisi()
    if not kitap then
        return self:kitapEslestir(function()
            self:yeniAlinti(metin, pos, pageno, not_metni, on_sirada)
        end)
    end
    local sayfa = self:basiliSayfa(pos, pageno)
    self:alintiPenceresi({
        kitap_id = kitap.id,
        kitap_adi = kitap.adi,
        otomatik = kitap.otomatik,
        soz = metin,
        sayfa = sayfa and tostring(sayfa) or "",
        ekbilgi = not_metni or "",
        ozel = self.settings:isTrue("alinti_gizli"),
        yorum_ayari = self.settings:readSetting("yorum_ayari") or 0,
        on_sirada = on_sirada,
    })
end

local function yorumAyariAdi(kod)
    for _i, y in ipairs(Api.YORUM_AYARLARI) do
        if y.kod == kod then return y.ad end
    end
    return Api.YORUM_AYARLARI[1].ad
end

function BinKitap:alintiPenceresi(taslak)
    local satirlar = {
        taslak.kitap_adi .. (taslak.otomatik and _(" (otomatik eşleşme, onaylanmadı)") or ""), "",
        "“" .. kisalt(taslak.soz, 700) .. "”", "",
        T(_("Sayfa: %1"), taslak.sayfa ~= "" and taslak.sayfa or "—"),
    }
    if taslak.ekbilgi ~= "" then satirlar[#satirlar + 1] = T(_("Not: %1"), kisalt(taslak.ekbilgi, 200)) end
    if taslak.ozel then
        satirlar[#satirlar + 1] = _("Gizli: yalnızca sen görürsün. 1000Kitap'ta kitabın sayfasında özel notların arasında durur; profilinde ve akışta görünmez.")
    else
        satirlar[#satirlar + 1] = T(_("Herkese açık alıntı · Konu: %1 · Yorumlar: %2"),
            taslak.konu_adi or _("yok"), yorumAyariAdi(taslak.yorum_ayari))
    end
    local dialog
    local function kapatVe(f) return function() UIManager:close(dialog); f() end end
    dialog = ButtonDialog:new{
        title = table.concat(satirlar, "\n"),
        title_align = "left",
        buttons = {
            {
                { text = _("Metni düzenle"), callback = kapatVe(function() self:alanDuzenle(taslak, "soz", _("Alıntı"), true) end) },
                { text = _("Sayfa"), callback = kapatVe(function() self:alanDuzenle(taslak, "sayfa", _("Sayfa numarası"), false) end) },
                { text = _("Not"), callback = kapatVe(function() self:alanDuzenle(taslak, "ekbilgi", _("Ek bilgi / not"), true) end) },
            },
            {
                {
                    text = taslak.ozel and _("Herkese açık yap") or _("Gizli yap"),
                    callback = kapatVe(function()
                        taslak.ozel = not taslak.ozel
                        self:alintiPenceresi(taslak)
                    end),
                },
                { text = _("Konu"), enabled = not taslak.ozel, callback = kapatVe(function() self:konuSec(taslak) end) },
                { text = _("Yorumlar"), enabled = not taslak.ozel, callback = kapatVe(function() self:yorumAyariSec(taslak) end) },
            },
            {
                { text = _("Vazgeç"), callback = function() UIManager:close(dialog) end },
                { text = _("Gönder"), callback = kapatVe(function() self:alintiSirala(taslak) end) },
            },
        },
    }
    UIManager:show(dialog)
end

--- Alıntı ya da ileti taslağının penceresine döner.
function BinKitap:taslakPenceresi(taslak)
    if taslak.ileti then return self:iletiPenceresi(taslak) end
    return self:alintiPenceresi(taslak)
end

function BinKitap:alanDuzenle(taslak, alan, baslik, cok_satir)
    local dialog
    dialog = InputDialog:new{
        title = baslik,
        input = taslak[alan] or "",
        input_type = (alan == "sayfa") and "number" or nil,
        allow_newline = cok_satir,
        buttons = {{
            {
                text = _("Geri"), id = "close",
                callback = function()
                    UIManager:close(dialog)
                    self:taslakPenceresi(taslak)
                end,
            },
            {
                text = _("Tamam"), is_enter_default = not cok_satir,
                callback = function()
                    taslak[alan] = kirp(dialog:getInputText())
                    UIManager:close(dialog)
                    self:taslakPenceresi(taslak)
                end,
            },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function BinKitap:konuSec(taslak)
    local dialog
    dialog = InputDialog:new{
        title = _("Konu ara"),
        input = "",
        buttons = {{
            { text = _("Konu yok"), callback = function()
                UIManager:close(dialog)
                taslak.konu_id, taslak.konu_adi = nil, nil
                self:taslakPenceresi(taslak)
            end },
            { text = _("Ara"), is_enter_default = true, callback = function()
                local q = kirp(dialog:getInputText())
                UIManager:close(dialog)
                if q == "" then return self:taslakPenceresi(taslak) end
                NetworkMgr:runWhenOnline(function()
                    local liste, err = Api:konuAra(q)
                    if not liste then
                        self:hataGoster(err)
                        return self:taslakPenceresi(taslak)
                    end
                    local secim
                    local buttons = {}
                    for i, k in ipairs(liste) do
                        if i > 8 then break end
                        buttons[#buttons + 1] = {{ text = k.adi, align = "left", callback = function()
                            UIManager:close(secim)
                            taslak.konu_id, taslak.konu_adi = k.id, k.adi
                            self:taslakPenceresi(taslak)
                        end }}
                    end
                    buttons[#buttons + 1] = {{ text = _("Geri"), callback = function()
                        UIManager:close(secim)
                        self:taslakPenceresi(taslak)
                    end }}
                    secim = ButtonDialog:new{ title = _("Konu seç"), buttons = buttons }
                    UIManager:show(secim)
                end)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function BinKitap:yorumAyariSec(taslak)
    local dialog
    local buttons = {}
    for _i, y in ipairs(Api.YORUM_AYARLARI) do
        buttons[#buttons + 1] = {{
            text = (y.kod == taslak.yorum_ayari and "● " or "○ ") .. y.ad,
            align = "left",
            callback = function()
                UIManager:close(dialog)
                taslak.yorum_ayari = y.kod
                self.settings:saveSetting("yorum_ayari", y.kod)
                self.settings:flush()
                self:taslakPenceresi(taslak)
            end,
        }}
    end
    dialog = ButtonDialog:new{
        title = _("Kimler yorum yapıp alıntılayabilir?\n(Seçimin sonraki alıntı ve iletiler için de hatırlanır.)"),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

function BinKitap:alintiSirala(taslak)
    if kirp(taslak.soz) == "" then return end
    if taslak.ozel then
        local parcalar = { "“" .. taslak.soz .. "”" }
        if taslak.sayfa ~= "" then parcalar[1] = parcalar[1] .. T(_(" (s. %1)"), taslak.sayfa) end
        if taslak.ekbilgi ~= "" then parcalar[#parcalar + 1] = "\n" .. taslak.ekbilgi end
        self:siraya({
            tur = "ozel_not", kitap_id = taslak.kitap_id, kitap_adi = taslak.kitap_adi,
            metin = table.concat(parcalar, "\n"), anahtar = Api.rastgeleKod(16),
        })
    else
        self:siraya({
            tur = "alinti", kitap_id = taslak.kitap_id, kitap_adi = taslak.kitap_adi,
            soz = taslak.soz, sayfa = taslak.sayfa, ekbilgi = taslak.ekbilgi,
            konu_id = taslak.konu_id, yorum_ayari = taslak.yorum_ayari,
        })
    end
    if taslak.on_sirada then taslak.on_sirada() end
    if not Api:kimlikVar() then return self:kimlikUyarisi() end
    if NetworkMgr:isOnline() then
        self:kuyruguGonder(false)
    else
        self:bildir(_("Sıraya alındı. Wi-Fi açılınca gönderilecek."))
        NetworkMgr:runWhenOnline(function() self:kuyruguGonder(false) end)
    end
end

function BinKitap:vurguAnahtari(a)
    return tostring(a.datetime or "") .. "|" .. tostring(a.page or a.pos0 or "")
end

--- Bir vurguyu (KOReader açıklaması) sıra öğesine çevirir.
function BinKitap:vurgudanOge(kitap, a, ozel)
    local pos = a.page or a.pos0
    local sayfa = self:basiliSayfa(pos, (type(pos) ~= "string") and a.pageno or nil)
    sayfa = sayfa and tostring(sayfa) or ""
    if ozel then
        local metin = "“" .. kirp(a.text) .. "”" .. (sayfa ~= "" and T(_(" (s. %1)"), sayfa) or "")
        if kirp(a.note) ~= "" then metin = metin .. "\n\n" .. kirp(a.note) end
        return { tur = "ozel_not", kitap_id = kitap.id, kitap_adi = kitap.adi, metin = metin, anahtar = Api.rastgeleKod(16),
            vurgu_anahtari = self:vurguAnahtari(a) }
    end
    return {
        tur = "alinti", kitap_id = kitap.id, kitap_adi = kitap.adi,
        soz = kirp(a.text), sayfa = sayfa, ekbilgi = kirp(a.note),
        yorum_ayari = self.settings:readSetting("yorum_ayari") or 0,
        vurgu_anahtari = self:vurguAnahtari(a), dosya = self:acikDosya(),
    }
end

--- Otomatik vurgu modu: açıkken renk seçmeden yapılan her vurgu (renksizler dahil) gider.
function BinKitap:otomatikMod()
    return self.settings:isTrue("otomatik_mod")
end

function BinKitap:otomatikModGorunurluk()
    return self.settings:readSetting("otomatik_mod_gorunurluk") == "alinti" and "alinti" or "ozel"
end

function BinKitap:otomatikModAyarla(acik)
    if acik == self:otomatikMod() then return end
    if acik then
        self.settings:makeTrue("otomatik_mod")
        -- Modu açtığın andan önceki vurgular kendiliğinden gönderilmez
        self.settings:saveSetting("otomatik_mod_zamani", os.date("%Y-%m-%d %H:%M:%S"))
    else
        self.settings:delSetting("otomatik_mod")
    end
    self.settings:flush()
end

function BinKitap:otomatikModGorunurlukAyarla(deger)
    self.settings:saveSetting("otomatik_mod_gorunurluk", deger)
    self.settings:flush()
end

--- Bu renkteki vurgunun eylemi: "alinti", "ozel" ya da nil (gönderilmez).
--- İkinci dönüş: eylem renk seçiminden mi, otomatik moddan mı geliyor.
function BinKitap:renkEylemi(kod)
    local e = self.settings:readSetting("renk_eylemleri") or {}
    local v = kod and e[kod]
    if v == "alinti" or v == "ozel" then return v, false end
    if v == "yok" then return nil, false end
    if self:otomatikMod() then return self:otomatikModGorunurluk(), true end
    return nil, false
end

--- Otomatik vurgu gönderimi: renk kuralına ya da otomatik moda uyan yeni vurguları sıraya alır.
function BinKitap:renkTaramasi()
    local eylemler = self.settings:readSetting("renk_eylemleri") or {}
    if next(eylemler) == nil and not self:otomatikMod() then return 0 end
    local kitap = self:kitapBilgisi()
    if not kitap or kitap.otomatik then return 0 end -- onaylanınca gönderilir
    if self:hayaletMi(kitap.id) then return 0 end
    local liste = self.ui.annotation and self.ui.annotation.annotations
    if type(liste) ~= "table" then return 0 end
    if not kitap.renk_baslangic then
        -- İlk kez: eski vurguları gönderme, bundan sonrakileri gönder
        kitap.renk_baslangic = os.date("%Y-%m-%d %H:%M:%S")
        self:kitapKaydetAyar(kitap)
        return 0
    end
    local zamanlar = self.settings:readSetting("renk_zamanlari") or {}
    local zaman_eklendi = false
    for renk, eylem in pairs(eylemler) do
        if (eylem == "alinti" or eylem == "ozel") and not zamanlar[renk] then
            zamanlar[renk] = os.date("%Y-%m-%d %H:%M:%S") -- açılış zamanı bilinmiyorsa temkinli ol
            zaman_eklendi = true
        end
    end
    if zaman_eklendi then
        self.settings:saveSetting("renk_zamanlari", zamanlar)
        self.settings:flush()
    end
    local gonderilen = self.ui.doc_settings:readSetting("binkitap_gonderilen") or {}
    local eklenen = 0
    local hayalet_bitti = self.settings:readSetting("hayalet_bitti")
    local kb = self.settings:readSetting("hayalet_kitap_bitti")
    kb = type(kb) == "table" and kb[tostring(kitap.id)]
    if kb and (not hayalet_bitti or kb > hayalet_bitti) then hayalet_bitti = kb end
    local modzamani = self:otomatikMod() and self.settings:readSetting("otomatik_mod_zamani") or nil
    for _i, a in ipairs(liste) do
        -- Kobo'dan aktarılan vurgular kendiliğinden gönderilmez (Vurgular'dan seçilerek gönderilebilir)
        local eylem, moddan = nil, false
        if a.drawer and not a.kobo_id then eylem, moddan = self:renkEylemi(a.color) end
        local esik = kitap.renk_baslangic
        if moddan then
            if modzamani and modzamani > esik then esik = modzamani end
        elseif eylem and zamanlar[a.color] and zamanlar[a.color] > esik then
            esik = zamanlar[a.color]
        end
        -- hayalet modundayken yapılan vurgular sonradan da kendiliğinden gitmez
        if hayalet_bitti and hayalet_bitti > esik then esik = hayalet_bitti end
        if eylem and kirp(a.text) ~= "" and tostring(a.datetime or "") > esik then
            local anahtar = self:vurguAnahtari(a)
            if not gonderilen[anahtar] then
                -- nasıl gönderildiği: 1000Kitap'la karşılaştırırken gizliler atlanır
                gonderilen[anahtar] = (eylem == "ozel") and "gizli" or "acik"
                local oge = self:vurgudanOge(kitap, a, eylem == "ozel")
                oge.renk = true -- renk kuralıyla kendiliğinden
                self:siraya(oge)
                eklenen = eklenen + 1
            end
        end
    end
    if eklenen > 0 then
        self.ui.doc_settings:saveSetting("binkitap_gonderilen", gonderilen)
    end
    return eklenen
end

---------------------------------------------------------------------------
-- Okuma durumu, puan, inceleme, bitiş ekranı
---------------------------------------------------------------------------

--- Otomatik (kullanıcı istemeden) yapılan durum değişikliği; istenirse önce sorar.
function BinKitap:otomatikDurum(kitap, durum, secenekler)
    secenekler = secenekler or {}
    if self:hayaletMi(kitap.id) then
        logger.info("1000Kitap: hayalet modu, durum gönderilmedi", kitap.id, durum)
        return
    end
    if kitap.otomatik then
        logger.info("1000Kitap: onaylanmamış otomatik eşleşme, durum gönderilmedi", kitap.id, durum)
        return
    end
    local function sirala()
        self:siraya({
            tur = "durum", kitap_id = kitap.id, kitap_adi = kitap.adi, durum = durum,
            otomatik = true, sadece_bossa = secenekler.sadece_bossa,
        })
        self:arkaPlanGonder(true)
    end
    if self.settings:isTrue("onay_sor") then
        UIManager:show(ConfirmBox:new{
            text = T(_("“%1” 1000Kitap'ta \"%2\" yapılsın mı?"), kitap.adi, Api.DURUM_ADI[durum]),
            ok_text = _("Evet"),
            ok_callback = sirala,
        })
    else
        sirala()
    end
end

---------------------------------------------------------------------------
-- Hız modu: kendiliğinden ağ işi ve ağır açılış işleri yapılmaz, gönderim elle.
-- Kullanıcının ayarlarına dokunmaz; "Normal mod" seçilince her şey eskisi gibi.
---------------------------------------------------------------------------

function BinKitap:hizModu()
    return self.settings:isTrue("hiz_modu")
end

--- Performans modu: sıradaki işler kısa aralıkla gider, vurgu gönderimi 3 sn beklemez.
-- Hız modu açıkken etkisizdir (o mod zaten otomatik gönderimi durdurur).
function BinKitap:performansModu()
    return not self:hizModu() and self.settings:isTrue("performans_modu")
end

--- Performans modunda işler arası bekleme en fazla yarım saniye olur; diğer durumda verilen aralık kullanılır.
function BinKitap:gonderimAraligi(normal)
    if self:performansModu() then return math.min(normal, 0.5) end
    return normal
end

function BinKitap:performansModuAyarla(acik)
    if acik then self.settings:makeTrue("performans_modu") else self.settings:delSetting("performans_modu") end
    self.settings:flush()
    self:bildir(acik and _("Performans modu açık: işler daha sık gönderilir.") or _("Performans modu kapalı."), 2)
end

function BinKitap:performansModuOgesi()
    return {
        text = _("Performans modu: gönderimi hızlandırır"),
        checked_func = function() return self.settings:isTrue("performans_modu") end,
        enabled_func = function() return not self:hizModu() end,
        callback = function() self:performansModuAyarla(not self.settings:isTrue("performans_modu")) end,
        help_text = _("Açıkken sıradaki işler birbirinin ardından yaklaşık yarım saniyeyle gider ve vurgu gönderimi beklemez. Wi-Fi ve pil daha çok kullanılır. Hız modundayken etkisizdir; Hız modu ayrı bir ayardır ve açık kalabilir."),
    }
end

---------------------------------------------------------------------------
-- Toplu çekme hızı: kütüphane sayfaları ve kitap eşleştirme arasındaki beklemeler.
-- Mod değil, ayrı bir ayar. Varsayılan "yavaş": aralar açık, ekran işlemler arasında yenilenir.
---------------------------------------------------------------------------

function BinKitap:topluHizli()
    return self.settings:isTrue("toplu_hizli")
end

--- Yavaş ya da hızlı değere göre bekleme süresini döndürür.
function BinKitap:topluBekleme(yavas, hizli)
    if self:topluHizli() then return hizli end
    return yavas
end

function BinKitap:topluHizliAyarla(acik)
    if acik then self.settings:makeTrue("toplu_hizli") else self.settings:delSetting("toplu_hizli") end
    self.settings:flush()
    self:bildir(acik and _("Toplu çekme hızlı: aralar kısaltıldı.") or _("Toplu çekme yavaş: aralar açık."), 2)
end

function BinKitap:topluHizliOgesi()
    return {
        text = _("Toplu çekme hızlı"),
        checked_func = function() return self:topluHizli() end,
        callback = function() self:topluHizliAyarla(not self:topluHizli()) end,
        help_text = _("Kapalıyken (varsayılan) kütüphane sayfaları ve kitap eşleştirme arasında bekleme kalır; ekran işlemler arasında yenilenir. Açıkken bekleme çok kısalır, işlem daha hızlı biter; ama ekran daha uzun süre yanıt vermeyebilir. Mod ayarlarından bağımsızdır."),
    }
end

--- Okuma ilerlemesi gönderim kipleri: kapatınca, her %10 ve her N sayfa. Birkaçı birlikte açık olabilir.
-- Ayar metni "kapali" ya da virgülle ayrılmış kipler (kapaninca, yuzde10, sayfa=N). Eski tek değerler de okunur.
function BinKitap:ilerlemeKipleri()
    local k = { kapaninca = false, yuzde10 = false, sayfa = nil }
    local m = self.settings:readSetting("ilerleme_modu")
    if type(m) ~= "string" then return k end
    for parca in m:gmatch("[^,]+") do
        local n = parca:match("^sayfa=(%d+)$")
        if parca == "kapaninca" then k.kapaninca = true
        elseif parca == "yuzde10" then k.yuzde10 = true
        elseif n then k.sayfa = tonumber(n)
        end
    end
    return k
end

function BinKitap:ilerlemeKipleriKaydet(k)
    local p = {}
    if k.kapaninca then p[#p + 1] = "kapaninca" end
    if k.yuzde10 then p[#p + 1] = "yuzde10" end
    if k.sayfa then p[#p + 1] = "sayfa=" .. k.sayfa end
    self.settings:saveSetting("ilerleme_modu", #p > 0 and table.concat(p, ",") or "kapali")
    self.settings:flush()
end

--- Kitap kapanınca ilerleme gönderilsin mi. Hız modunda yüzde ve sayfa kipleri beklemez, kapanışa döner.
function BinKitap:ilerlemeKapaninca()
    local k = self:ilerlemeKipleri()
    if k.kapaninca then return true end
    return (self:hizModu() and (k.yuzde10 or k.sayfa ~= nil)) and true or false
end

function BinKitap:ilerlemeMenusu()
    local function kip(anahtar, metin)
        return {
            text = metin, keep_menu_open = true,
            checked_func = function() return self:ilerlemeKipleri()[anahtar] == true end,
            callback = function(tm)
                local k = self:ilerlemeKipleri()
                k[anahtar] = not k[anahtar]
                self:ilerlemeKipleriKaydet(k)
                if tm then tm:updateItems() end
            end,
        }
    end
    return {
        kip("kapaninca", _("Kitabı kapatınca / uykuya geçince")),
        kip("yuzde10", _("Her %10'da bir")),
        {
            text_func = function()
                local n = self:ilerlemeKipleri().sayfa
                return n and T(_("Her %1 sayfada bir"), n) or _("Her N sayfada bir")
            end,
            keep_menu_open = true,
            checked_func = function() return self:ilerlemeKipleri().sayfa ~= nil end,
            callback = function(tm)
                local k = self:ilerlemeKipleri()
                if k.sayfa then
                    k.sayfa = nil
                    self:ilerlemeKipleriKaydet(k)
                    if tm then tm:updateItems() end
                else
                    self:sayfaAraligiSor(tm)
                end
            end,
        },
        {
            text = _("Sayfa aralığını değiştir"),
            keep_menu_open = true,
            enabled_func = function() return self:ilerlemeKipleri().sayfa ~= nil end,
            callback = function(tm) self:sayfaAraligiSor(tm) end,
        },
        {
            text = _("Hepsini seç"),
            keep_menu_open = true,
            separator = true,
            callback = function(tm)
                local k = self:ilerlemeKipleri()
                self:ilerlemeKipleriKaydet({ kapaninca = true, yuzde10 = true, sayfa = k.sayfa or 20 })
                if tm then tm:updateItems() end
            end,
        },
        {
            text = _("Gönderme"),
            keep_menu_open = true,
            help_text = _("Hiçbir ilerleme kendiliğinden gönderilmez."),
            callback = function(tm)
                self:ilerlemeKipleriKaydet({})
                if tm then tm:updateItems() end
            end,
        },
    }
end

--- Her kaç sayfada bir ilerleme gönderileceğini sorar.
function BinKitap:sayfaAraligiSor(tm)
    local k = self:ilerlemeKipleri()
    local dialog
    dialog = InputDialog:new{
        title = _("Kaç sayfada bir gönderilsin?"),
        input = tostring(k.sayfa or 20),
        input_type = "number",
        buttons = {{
            { text = _("Vazgeç"), id = "close", callback = function() UIManager:close(dialog) end },
            {
                text = _("Tamam"), is_enter_default = true,
                callback = function()
                    local n = math.floor(tonumber(dialog:getInputText()) or 0)
                    UIManager:close(dialog)
                    if n < 1 or n > 1000 then return self:bildir(_("1 ile 1000 arasında bir sayı yaz.")) end
                    local g = self:ilerlemeKipleri()
                    g.sayfa = n
                    self:ilerlemeKipleriKaydet(g)
                    if tm then tm:updateItems() end
                end,
            },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function BinKitap:hizModuAyarla(acik)
    if acik == self:hizModu() then return end
    if acik then
        self.settings:makeTrue("hiz_modu")
        ORTAK.arka_plan = nil -- süren arka plan gönderimi bir sonraki adımda durur
    else
        self.settings:delSetting("hiz_modu")
    end
    self.settings:flush()
    if acik then
        UIManager:show(InfoMessage:new{
            text = _("Hız modu açık.\n\nOkurken hiçbir şey kendiliğinden gönderilmez ya da indirilmez: kitap açılışında Kobo notları ve 1000Kitap durumu bakılmaz, uyurken gönderim ve Wi-Fi açma yapılmaz, sayfa her %10'da değil kapanışta sıraya alınır.\n\nAlıntılar, durumlar ve ilerleme sırada bekler. Göndermek için: 1000Kitap → Bekleyen gönderiler (ya da \"1000Kitap: bekleyenleri gönder\" hareketi). Kobo notları için: Kobo Senkron → Şimdi tara.\n\nAyarların değişmedi; Normal moda dönünce hepsi eskisi gibi çalışır."),
        })
    else
        local n = #self:kuyruk()
        self:bildir(n > 0 and T(_("Normal mod: ayarların geçerli. %1 bekleyen iş gönderilecek."), n)
            or _("Normal mod: ayarların geçerli."), 3)
        self:bekleyenleriSurdur(2)
    end
end

function BinKitap:modMenusu()
    return {
        text_func = function()
            local t = self:hizModu() and _("Mod: Hız modu") or _("Mod: Normal (kendi ayarların)")
            if self:hayaletGenel() then t = t .. _(" · hayalet") end
            if self:otomatikMod() then t = t .. _(" · otomatik vurgu") end
            return t
        end,
        help_text = _("Hız modu okurken eklentinin kendiliğinden yaptığı her işi durdurur; gönderimi sen yaparsın. Ayarlarına dokunmaz: Normal moda dönünce hepsi eskisi gibi."),
        sub_item_table = {
            {
                text = _("Normal mod (kendi ayarların)"), radio = true,
                checked_func = function() return not self:hizModu() end,
                callback = function() self:hizModuAyarla(false) end,
            },
            {
                text = _("Hız modu (otomatik işler kapalı, elle eşitle)"), radio = true,
                separator = true,
                checked_func = function() return self:hizModu() end,
                callback = function() self:hizModuAyarla(true) end,
                help_text = _("Kapalı olanlar: arka planda ve uyurken gönderim, Wi-Fi'yi açıp gönderme, kitap açılınca Kobo notlarını alma, dosya tarayıcısında Kobo taraması, açılışta 1000Kitap durumuna bakma, ISBN ile kendiliğinden eşleştirme, basılı sayfa sayısını indirme, hedef ve alıntı tazeleme, güncelleme denetimi, \"Okudum\"dan sonra hedef bildirimi. Sayfa ilerlemesi \"her %10\" yerine kapanışta sıraya alınır. Alıntılar, durumlar ve ilerleme sırada bekler; Bekleyen gönderiler'e dokununca gider."),
            },
            self:hayaletGenelOgesi(),
            self:otomatikModOgesi(),
            self:performansModuOgesi(),
        },
        separator = true,
    }
end

--- Otomatik vurgu gönderimi: renk seçmeden her vurgu gider. Renk kullanmayanlar için.
function BinKitap:otomatikModOgesi()
    local function gorunurluk(deger, metin)
        return {
            text = metin, radio = true,
            checked_func = function() return self:otomatikModGorunurluk() == deger end,
            callback = function() self:otomatikModGorunurlukAyarla(deger) end,
        }
    end
    return {
        text_func = function()
            if not self:otomatikMod() then return _("Otomatik vurgu gönderimi: kapalı") end
            return T(_("Otomatik vurgu gönderimi: açık, %1"),
                self:otomatikModGorunurluk() == "alinti" and _("herkese açık") or _("gizli"))
        end,
        help_text = _("Açıkken yaptığın her vurgu renk seçmeden 1000Kitap'a kendiliğinden gider (renksiz olanlar dahil). Renk kullanmıyorsan bunu açman yeterli. Açtığın andan önceki vurgular gönderilmez. Renk bazlı ayar istersen Renkle otomatik gönderim'den her rengi ayrı seçebilirsin: \"Otomatik moda uy\" bu moda bağlanır, \"Hiçbir zaman gönderme\" o rengi hep dışarıda bırakır. Görünürlük varsayılan olarak gizlidir: yalnızca sen görürsün."),
        sub_item_table = {
            {
                text = _("Açık"), radio = true,
                checked_func = function() return self:otomatikMod() end,
                callback = function() self:otomatikModAyarla(true) end,
            },
            {
                text = _("Kapalı"), radio = true, separator = true,
                checked_func = function() return not self:otomatikMod() end,
                callback = function() self:otomatikModAyarla(false) end,
            },
            gorunurluk("ozel", _("Görünürlük: gizli (yalnızca sen)")),
            gorunurluk("alinti", _("Görünürlük: herkese açık")),
        },
    }
end

function BinKitap:onBinKitapHizModu()
    self:hizModuAyarla(not self:hizModu())
    return true
end

---------------------------------------------------------------------------
-- Hayalet modu: 1000Kitap'a kendiliğinden hiçbir şey gitmez (durum, sayfa, seans,
-- renkle alıntı, kitaplığa ekleme, bitiş ekranı). Elle yaptıkların gider.
-- Genel (tüm kitaplar) ya da kitap başına.
---------------------------------------------------------------------------

function BinKitap:hayaletGenel()
    return self.settings:isTrue("hayalet_modu")
end

function BinKitap:hayaletKitap(kitap_id)
    local h = kitap_id and self.settings:readSetting("hayalet_kitaplar")
    return type(h) == "table" and h[tostring(kitap_id)] == true
end

function BinKitap:hayaletMi(kitap_id)
    return self:hayaletGenel() or self:hayaletKitap(kitap_id)
end

--- Kendiliğinden (kullanıcı istemeden) sıraya girmiş iş mi?
function BinKitap.otomatikOge(oge)
    return oge.tur == "ilerleme" or oge.tur == "seans" or oge.renk == true
        or ((oge.tur == "durum" or oge.tur == "kitaplik_ekle" or oge.tur == "kitaplik_cikar") and oge.otomatik == true)
end

--- kitap_id nil: genel hayalet modu. Açılınca o kapsamdaki kendiliğinden işler sıradan çıkar;
-- kapanınca o ana kadar yapılan renkli vurgular sonradan kendiliğinden gönderilmez.
function BinKitap:hayaletAyarla(kitap_id, acik, kitap_adi)
    local simdi = os.date("%Y-%m-%d %H:%M:%S")
    if kitap_id then
        local id = tostring(kitap_id)
        local h = self.settings:readSetting("hayalet_kitaplar") or {}
        h[id] = acik and true or nil
        self.settings:saveSetting("hayalet_kitaplar", h)
        if not acik then
            local b = self.settings:readSetting("hayalet_kitap_bitti") or {}
            b[id] = simdi
            self.settings:saveSetting("hayalet_kitap_bitti", b)
        end
    elseif acik then
        self.settings:makeTrue("hayalet_modu")
    else
        self.settings:delSetting("hayalet_modu")
        self.settings:saveSetting("hayalet_bitti", simdi)
    end
    local silinen = 0
    if acik then
        local yeni = {}
        for _i, oge in ipairs(self:kuyruk()) do
            if BinKitap.otomatikOge(oge) and (not kitap_id or tostring(oge.kitap_id) == tostring(kitap_id)) then
                silinen = silinen + 1
            else
                yeni[#yeni + 1] = oge
            end
        end
        if silinen > 0 then self.settings:saveSetting("kuyruk", yeni) end
    end
    self.settings:flush()
    local ek = silinen > 0 and T(_("\n\nSırada bekleyen %1 kendiliğinden iş silindi."), silinen) or ""
    if kitap_id then
        self:bildir((acik and T(_("“%1” için hayalet modu açık: bu kitaptan 1000Kitap'a kendiliğinden hiçbir şey gitmez. Elle yaptıkların gider."), kitap_adi or kitap_id)
            or T(_("“%1” için hayalet modu kapandı."), kitap_adi or kitap_id)) .. ek, 4)
    else
        self:bildir((acik and _("Hayalet modu açık (tüm kitaplar): 1000Kitap'a kendiliğinden hiçbir şey gitmez. Elle yaptıkların gider.")
            or _("Hayalet modu kapandı.")) .. ek, 4)
    end
end

function BinKitap:onBinKitapHayaletModu()
    self:hayaletAyarla(nil, not self:hayaletGenel())
    return true
end

function BinKitap:hayaletGenelOgesi()
    return {
        text = _("Hayalet modu (tüm kitaplar)"),
        checked_func = function() return self:hayaletGenel() end,
        callback = function() self:hayaletAyarla(nil, not self:hayaletGenel()) end,
        help_text = _("Açıkken 1000Kitap'a kendiliğinden hiçbir şey gitmez: okuma durumu (Okuyorum, Okudum…), sayfa ilerlemesi, okuma seansları, renkle otomatik alıntılar, kitaplığa ekleme ve bitiş ekranı. Elle yaptıkların (alıntı gönder, durumu ayarla, sayfamı gönder, puan…) yine gider. Tek bir kitap için: okurken menüde \"Bu kitap için hayalet modu\"."),
    }
end

function BinKitap:hayaletKitapOgesi()
    return {
        text = _("Bu kitap için hayalet modu"),
        enabled_func = function() return self:kitapBilgisi() ~= nil end,
        checked_func = function()
            local k = self:kitapBilgisi()
            return k ~= nil and self:hayaletKitap(k.id)
        end,
        callback = function()
            local k = self:kitapBilgisi()
            if k then self:hayaletAyarla(k.id, not self:hayaletKitap(k.id), k.adi) end
        end,
        help_text = _("Bu kitaptan 1000Kitap'a kendiliğinden hiçbir şey gitmez: okuma durumu, sayfa ilerlemesi, seanslar, renkle otomatik alıntılar, kitaplığa ekleme, bitiş ekranı. Toplu işlemlerde (ör. Okuduklarımı aktar, Kobo vurgularını gönder) de atlanır. Elle yaptıkların gider."),
    }
end

function BinKitap:okuyorumSirala(kitap)
    kitap.okuyorum_islendi = true
    self:kitapKaydetAyar(kitap)
    self:otomatikDurum(kitap, Api.DURUM.okuyorum)
end

--- Kitap 1000Kitap'ta ne zaman kendiliğinden "Okuyorum" olsun:
-- "okuyunca" (varsayılan: %2 ya da 20 basılı sayfa okuyunca) | "acilis" (açılınca) | "hic"
function BinKitap:okuyorumZamani()
    local z = self.settings:readSetting("okuyorum_zamani")
    if z == "okuyunca" or z == "acilis" or z == "hic" then return z end
    if self.settings:readSetting("acilista_okuyorum") == false then return "hic" end -- eski ayar
    return "okuyunca"
end

BinKitap.OKUYORUM_YUZDE, BinKitap.OKUYORUM_SAYFA = 0.02, 20

--- Açılışta/eşleşince: "Açılınca" ayarındaysa hemen Okuyorum yapar.
function BinKitap:acilistaOkuyorum(kitap)
    if self:hayaletMi(kitap.id) then return end
    if self:okuyorumZamani() == "acilis" and not kitap.okuyorum_islendi then
        self:okuyorumSirala(kitap)
    end
end

--- Okunan sayfaları sayar: yalnızca ileri, tek tek çevrilen sayfalar (içindekilerden
-- atlamak sayılmaz). %2'ye ya da 20 basılı sayfaya ulaşınca kitabı Okuyorum yapar.
function BinKitap:okumaSay(pageno)
    if self._okuma_sayildi then return end
    local doc = self.ui and self.ui.document
    if not doc or not doc.getPageCount then return end
    pageno = tonumber(pageno) or (self.ui.getCurrentPage and self.ui:getCurrentPage())
    if not pageno then return end
    local onceki = self._okuma_son_sayfa
    self._okuma_son_sayfa = pageno
    if not onceki or pageno <= onceki or pageno - onceki > 3 then return end
    if self:okuyorumZamani() ~= "okuyunca" then return end
    local kitap = self:kitapBilgisi()
    if not kitap or kitap.otomatik then return end -- eşleşmemiş/doğrulanmamış: sayma
    if kitap.okuyorum_islendi then self._okuma_sayildi = true; return end
    if self:hayaletMi(kitap.id) then return end
    self._okunan = (self._okunan or 0) + (pageno - onceki)
    local toplam = doc:getPageCount()
    if not toplam or toplam <= 0 then return end
    local okunan = (tonumber(kitap.okunan_sayfa) or 0) + self._okunan
    local oran = okunan / toplam
    local basili = tonumber(kitap.basili_sayfa) and oran * tonumber(kitap.basili_sayfa)
    if oran >= BinKitap.OKUYORUM_YUZDE or (basili and basili >= BinKitap.OKUYORUM_SAYFA) then
        self._okuma_sayildi = true
        kitap.okunan_sayfa, self._okunan = okunan, 0
        self:okuyorumSirala(kitap)
    end
end

--- Kapanışta/uykuda henüz eşiğe ulaşmamış okumayı kitaba yazar (sonraki açılışta sürer).
function BinKitap:okumaSayisiniKaydet()
    if not self._okunan or self._okunan <= 0 then return end
    local kitap = self:kitapBilgisi()
    if not kitap or kitap.okuyorum_islendi then return end
    kitap.okunan_sayfa = (tonumber(kitap.okunan_sayfa) or 0) + self._okunan
    self._okunan = 0
    self:kitapKaydetAyar(kitap)
end

function BinKitap:durumIstegi(durum)
    local kitap = self:kitapBilgisi()
    if not kitap then
        return self:kitapEslestir(function() self:durumIstegi(durum) end)
    end
    -- Okuma seansı durum değişikliğinden önce sıraya girsin: 1000Kitap'ta durum "Okuyorum" değilse
    -- seans atlanır. Bu yüzden açık oturum önce kapatılıp sıraya alınır, durum ondan sonra gelir.
    local oturum_aciktiydi = self.seans ~= nil
    self:seansBitir()
    if oturum_aciktiydi and durum == Api.DURUM.okuyorum and self.ui.document then self:seansBaslat() end
    if durum == Api.DURUM.okudum then kitap.okudum_islendi = true end
    if durum == Api.DURUM.okuyorum then kitap.okuyorum_islendi = true end
    self:kitapKaydetAyar(kitap)
    self:siraya({ tur = "durum", kitap_id = kitap.id, kitap_adi = kitap.adi, durum = durum, elle = true })
    if not Api:kimlikVar() then return self:kimlikUyarisi() end
    NetworkMgr:runWhenOnline(function() self:kuyruguGonder(false) end)
end

function BinKitap:puanSec(secildi)
    local dialog
    local function dugme(n)
        return { text = tostring(n), callback = function() UIManager:close(dialog); secildi(n) end }
    end
    dialog = ButtonDialog:new{
        title = _("Puanın (1–10)"),
        buttons = {
            { dugme(1), dugme(2), dugme(3), dugme(4), dugme(5) },
            { dugme(6), dugme(7), dugme(8), dugme(9), dugme(10) },
            {{ text = _("Puan verme"), callback = function() UIManager:close(dialog); secildi(nil) end }},
        },
    }
    UIManager:show(dialog)
end

function BinKitap:puanIstegi()
    local kitap = self:kitapBilgisi()
    if not kitap then return self:kitapEslestir(function() self:puanIstegi() end) end
    self:puanSec(function(puan)
        if not puan then return end
        self:siraya({ tur = "puan", kitap_id = kitap.id, kitap_adi = kitap.adi, puan = puan })
        if not Api:kimlikVar() then return self:kimlikUyarisi() end
        NetworkMgr:runWhenOnline(function() self:kuyruguGonder(false) end)
    end)
end

function BinKitap:bitisEkrani()
    local kitap = self:kitapBilgisi()
    if not kitap or kitap.okudum_islendi or not self.settings:nilOrTrue("bitis_ekrani") then return end
    if self:hayaletMi(kitap.id) then return end -- hayalet modu: sormadan geç
    if kitap.otomatik then
        return self:otomatikEslesmeSor(kitap, function() self:bitisEkrani() end)
    end
    self:bitisPenceresi(kitap, { puan = nil, inceleme = "" })
end

function BinKitap:bitisPenceresi(kitap, d)
    local satirlar = {
        T(_("“%1” bitti!"), kitap.adi), "",
        _("1000Kitap'ta \"Okudum\" olarak işaretlenecek."),
        T(_("Puan: %1"), d.puan and tostring(d.puan) or "—"),
        T(_("İnceleme: %1"), d.inceleme ~= "" and kisalt(d.inceleme, 300) or "—"),
    }
    local dialog
    local function kapatVe(f) return function() UIManager:close(dialog); f() end end
    dialog = ButtonDialog:new{
        title = table.concat(satirlar, "\n"),
        title_align = "left",
        buttons = {
            {
                { text = _("Puan ver"), callback = kapatVe(function()
                    self:puanSec(function(p) d.puan = p; self:bitisPenceresi(kitap, d) end)
                end) },
                { text = _("İnceleme yaz"), callback = kapatVe(function()
                    local girdi
                    girdi = InputDialog:new{
                        title = _("Kısa inceleme"),
                        input = d.inceleme,
                        allow_newline = true,
                        buttons = {{
                            { text = _("Geri"), id = "close", callback = function()
                                UIManager:close(girdi); self:bitisPenceresi(kitap, d)
                            end },
                            { text = _("Tamam"), callback = function()
                                d.inceleme = kirp(girdi:getInputText())
                                UIManager:close(girdi); self:bitisPenceresi(kitap, d)
                            end },
                        }},
                    }
                    UIManager:show(girdi)
                    girdi:onShowKeyboard()
                end) },
            },
            {
                { text = _("Şimdi değil"), callback = kapatVe(function()
                    kitap.bitis_reddedildi = true
                    self:kitapKaydetAyar(kitap)
                end) },
                { text = _("Kaydet"), callback = kapatVe(function()
                    kitap.okudum_islendi = true
                    self:kitapKaydetAyar(kitap)
                    self:siraya({ tur = "durum", kitap_id = kitap.id, kitap_adi = kitap.adi, durum = Api.DURUM.okudum, elle = true })
                    if d.puan then
                        self:siraya({ tur = "puan", kitap_id = kitap.id, kitap_adi = kitap.adi, puan = d.puan })
                    end
                    if d.inceleme ~= "" then
                        self:siraya({ tur = "inceleme", kitap_id = kitap.id, kitap_adi = kitap.adi,
                            metin = d.inceleme, yorum_ayari = self.settings:readSetting("yorum_ayari") or 0 })
                    end
                    if not Api:kimlikVar() then return self:kimlikUyarisi() end
                    NetworkMgr:runWhenOnline(function() self:kuyruguGonder(false) end)
                end) },
            },
        },
    }
    UIManager:show(dialog)
end

--- KOReader'daki kitap durumu değiştiyse 1000Kitap'a yansıtır.
function BinKitap:koDurumuKontrol()
    if not self.settings:nilOrTrue("durum_senkron") then return end
    local kitap = self:kitapBilgisi()
    if not kitap or kitap.otomatik then return end -- onaylanınca işlenir
    local ozet = self.ui.doc_settings:readSetting("summary")
    local st = type(ozet) == "table" and ozet.status or nil
    if not st then return end
    if kitap.son_ko_durum == nil then
        kitap.son_ko_durum = st -- ilk görüş: sadece kaydet
        self:kitapKaydetAyar(kitap)
        return
    end
    if kitap.son_ko_durum == st then return end
    kitap.son_ko_durum = st
    local hedef = KO_DURUMU[st]
    if hedef == Api.DURUM.okudum then
        if kitap.bitis_reddedildi then self:kitapKaydetAyar(kitap); return end
        kitap.okudum_islendi = true
    end
    self:kitapKaydetAyar(kitap)
    if hedef then self:otomatikDurum(kitap, hedef) end
end

---------------------------------------------------------------------------
-- Okuma ilerlemesi ve okuma seansları
---------------------------------------------------------------------------

function BinKitap:ilerlemeSirala(kitap)
    -- Otomatik (onaylanmamış) eşleşmede de gönderilir: gönderirken kitabın 1000Kitap'ta
    -- "Okuyorum" olması şart, yanlış eşleşmiş bir kitaba sayfa yazılmaz.
    if self:hayaletMi(kitap.id) then return end
    local yuzde = self:mevcutYuzde()
    if not yuzde then return end
    self:siraya({ tur = "ilerleme", kitap_id = kitap.id, kitap_adi = kitap.adi,
        yuzde = yuzde, basili_sayfa = kitap.basili_sayfa, otomatik_eslesme = kitap.otomatik or nil })
end

function BinKitap:seansBaslat()
    self.seans = { toplam = 0, son = os.time() }
end

function BinKitap:seansIlerle()
    if not self.seans then return end
    local simdi = os.time()
    if self.seans.son then
        local fark = simdi - self.seans.son
        if fark > 0 then self.seans.toplam = self.seans.toplam + math.min(fark, SAYFA_UST_SINIR) end
    end
    self.seans.son = simdi
end

--- Seansı bitirir; uygunsa sıraya alır. Dönüş: sıraya alındıysa true
function BinKitap:seansBitir()
    self:seansIlerle()
    local s = self.seans
    self.seans = nil
    if not s or s.toplam < SEANS_ALT_SINIR or not self.settings:isTrue("seans_kaydi") then return false end
    local kitap = self:kitapBilgisi()
    local yuzde = self:mevcutYuzde()
    if not kitap or not yuzde or kitap.otomatik or self:hayaletMi(kitap.id) then return false end
    self:siraya({
        tur = "seans", kitap_id = kitap.id, kitap_adi = kitap.adi,
        sure = math.min(s.toplam, SEANS_UST_SINIR), yuzde = yuzde,
        basili_sayfa = kitap.basili_sayfa, istemci_kodu = "W2-" .. Api.rastgeleKod(12),
    })
    return true
end

--- Okumaya ara verirken (kapatma, uyku): seans/ilerleme kaydet, durum senkronu.
function BinKitap:araVer()
    self:okumaSayisiniKaydet()
    local kitap = self:kitapBilgisi()
    local seans_gitti = self:seansBitir()
    if kitap and not seans_gitti and self:ilerlemeKapaninca() then
        self:ilerlemeSirala(kitap)
    end
    self:koDurumuKontrol()
    self:renkTaramasi()
end

---------------------------------------------------------------------------
-- Gönderim sırası
---------------------------------------------------------------------------

function BinKitap:kuyruk()
    local k = self.settings:readSetting("kuyruk")
    if type(k) ~= "table" then
        k = {}
        self.settings:saveSetting("kuyruk", k)
    end
    return k
end

local function ayniIs(a, b)
    if a.kitap_id ~= b.kitap_id then return false end
    if b.tur == "durum" or b.tur == "ilerleme" or b.tur == "puan" then return a.tur == b.tur end
    if b.tur == "kitaplik_ekle" or b.tur == "kitaplik_cikar" then
        return a.tur == "kitaplik_ekle" or a.tur == "kitaplik_cikar"
    end
    return false
end

--- Birden çok öğeyi sıraya tek seferde ekler: aynı kitabın bekleyen eski durum/ilerleme/puan/
-- kitaplık işini yenisiyle değiştirir; ayar dosyası bir kez yazılır (yüzlerce kitapta cihaz kilitlenmesin).
function BinKitap:topluSiraya(ogeler)
    local k = self:kuyruk()
    local yeni = {}
    for _i, o in ipairs(ogeler) do
        if o.kitap_id then yeni[tostring(o.kitap_id)] = o end
    end
    local kalan = {}
    for _i, eski in ipairs(k) do
        local o = eski.kitap_id and yeni[tostring(eski.kitap_id)]
        if not (o and ayniIs(eski, o)) then kalan[#kalan + 1] = eski end
    end
    for _i, o in ipairs(ogeler) do kalan[#kalan + 1] = o end
    self.settings:saveSetting("kuyruk", kalan)
    self.settings:flush()
end

function BinKitap:siraya(oge)
    self:topluSiraya({ oge })
end

local function sayfaHesapla(oge, m)
    local toplam = m.toplam_sayfa or tonumber(oge.basili_sayfa)
    if not toplam or toplam <= 0 then return nil, nil end
    return math.max(1, math.min(toplam, math.floor(oge.yuzde * toplam + 0.5))), toplam
end

BinKitap.sayfaHesapla = sayfaHesapla

--- "Sayfamı şimdi gönder": okuduğun sayfayı hemen 1000Kitap'a yazar ve sonucu açıkça söyler.
-- Kitap 1000Kitap'ta "Okuyorum" değilse (Okudum hariç) önce Okuyorum yapmayı önerir.
function BinKitap:sayfamiGonder()
    if not self.ui.document then return end
    if not Api:kimlikVar() then return self:kimlikUyarisi() end
    local kitap = self:kitapBilgisi()
    if not kitap then return self:kitapEslestir(function() self:sayfamiGonder() end) end
    local yuzde = self:mevcutYuzde()
    if not yuzde then return self:hataGoster(_("Kitapta nerede olduğun hesaplanamadı.")) end
    NetworkMgr:runWhenOnline(function()
        local bekle = self:bekle(_("1000Kitap'taki durumun alınıyor…"))
        local m, err = Api:okumaDurumu(kitap.id)
        UIManager:close(bekle)
        if not m then return self:hataGoster(err) end
        local function gonder(m2)
            if not m2.okuma_id then
                return self:hataGoster(_("1000Kitap bu kitap için okuma kaydı döndürmedi, sayfa güncellenemedi. Sitede kitabın durumunu bir kez Okuyorum'a alıp tekrar dene."))
            end
            local sayfa, toplam = sayfaHesapla({ yuzde = yuzde, basili_sayfa = kitap.basili_sayfa }, m2)
            if not sayfa then
                return self:hataGoster(_("Kitabın sayfa sayısı bilinmiyor. Okurken menüden \"Baskıyı değiştir\" ile baskıyı seç."))
            end
            local bekle2 = self:bekle(_("Sayfan gönderiliyor…"))
            local sonuc, err2 = Api:sayfaGuncelle(m2.okuma_kitap_id or kitap.id, m2.okuma_id, toplam, sayfa)
            UIManager:close(bekle2)
            if not sonuc then return self:hataGoster(err2) end
            self:bildir(T(_("1000Kitap'ta sayfan güncellendi: s. %1 / %2"), sayfa, toplam))
        end
        if m.durum == Api.DURUM.okuyorum then return gonder(m) end
        --- Durumu değiştirdikten sonra okumayı yeniden al; Okuyorum olduysa sayfayı gönder
        local function sonraGonder(r, e)
            if not r then return self:hataGoster(e) end
            if self.bkDurumKaydet then self:bkDurumKaydet(kitap.id, Api.DURUM.okuyorum) end
            local m3, e3 = Api:okumaDurumu(kitap.id)
            if not m3 then return self:hataGoster(e3) end
            if m3.durum ~= Api.DURUM.okuyorum then
                return self:hataGoster(T(_("1000Kitap durumu değiştirmedi (hâlâ \"%1\"); sayfa gönderilmedi."),
                    Api.DURUM_ADI[m3.durum] or tostring(m3.durum)))
            end
            gonder(m3)
        end
        if m.durum == Api.DURUM.okudum then
            local dialog
            dialog = ButtonDialog:new{
                title = _("1000Kitap'ta bu kitap \"Okudum\" görünüyor; sayfa yalnızca \"Okuyorum\" olan kitapta güncellenir.\n\nNe yapayım?"),
                title_align = "left",
                buttons = {
                    {{ text = _("Yeniden okuyorum: yeni okuma başlat"), callback = function()
                        UIManager:close(dialog)
                        NetworkMgr:runWhenOnline(function()
                            local r, e = self:yenidenOkumaGonder(kitap.id)
                            sonraGonder(r, e)
                        end)
                    end }},
                    {{ text = _("\"Okudum\" yanlış: Okuyorum yap"), callback = function()
                        UIManager:close(dialog)
                        NetworkMgr:runWhenOnline(function()
                            local r, e = Api:durumAyarla(kitap.id, Api.DURUM.okuyorum)
                            sonraGonder(r, e)
                        end)
                    end }},
                    {{ text = _("Vazgeç"), callback = function() UIManager:close(dialog) end }},
                },
            }
            return UIManager:show(dialog)
        end
        UIManager:show(ConfirmBox:new{
            text = T(_("1000Kitap'ta bu kitap \"%1\" görünüyor; sayfa yalnızca \"Okuyorum\" olan kitapta güncellenir.\n\nOkuyorum yapıp sayfanı göndereyim mi?"),
                Api.DURUM_ADI[m.durum] or tostring(m.durum)),
            ok_text = _("Okuyorum yap ve gönder"),
            ok_callback = function()
                sonraGonder(Api:durumAyarla(kitap.id, Api.DURUM.okuyorum))
            end,
        })
    end)
end

--- İlk kez bir kitap açılınca bir kez sorar: sayfa ilerlemesi 1000Kitap'a gitsin mi?
function BinKitap:ilerlemeSor()
    if self.settings:readSetting("ilerleme_modu") ~= nil or self.settings:isTrue("ilerleme_soruldu") then return end
    self.settings:makeTrue("ilerleme_soruldu")
    self.settings:flush()
    local dialog
    local function sec(kod, mesaj)
        return function()
            UIManager:close(dialog)
            self.settings:saveSetting("ilerleme_modu", kod)
            self.settings:flush()
            if mesaj then self:bildir(mesaj, 3) end
        end
    end
    dialog = ButtonDialog:new{
        title = _("1000Kitap'ta kaçıncı sayfada olduğun güncellensin mi?\n\nKitap 1000Kitap'ta \"Okuyorum\" ise sayfan oraya yazılır. Not: sitede \"Okuduğun sayfa sayısını güncellerken yeni bir gönderi paylaşılsın mı?\" ayarın açıksa her güncelleme bir gönderi olur.\n\nSonradan: Ayarlar → Okuma ilerlemesi."),
        title_align = "left",
        buttons = {
            {{ text = _("Kitabı kapatınca / uykuya geçince"), callback = sec("kapaninca", _("Sayfan kitabı kapatınca ve uykuya geçince 1000Kitap'a gidecek.")) }},
            {{ text = _("Her %10'da bir"), callback = sec("yuzde10", _("Sayfan her %10'da bir 1000Kitap'a gidecek.")) }},
            {{ text = _("Hayır, gönderme"), callback = sec("kapali") }},
        },
    }
    UIManager:show(dialog)
end

--- Tek bir sıra öğesini gönderir. Dönüş: sonuç | nil, hata, tür
---------------------------------------------------------------------------
-- Yeniden okuma: 1000Kitap'ta "Okudum" olan kitabı tekrar okumak eski okumayı
-- bozmaz, sitede yeni (2., 3. …) bir okuma olarak başlar.
---------------------------------------------------------------------------

local YENIDEN_RED_SURESI = 30 * 24 * 3600 -- "Hayır, sadece bakıyorum" 30 gün geçerli
local OKUDUM_SONRASI = 24 * 3600 -- bitirdikten sonraki gün içinde gelen ilerleme yeniden okuma sayılmaz

--- Eklentinin bir kitabı "Okudum" yaptığı zamanı kaydeder (bitince kapanışta giden
-- ilerleme "yeniden okuyorsun" sanılmasın diye).
function BinKitap:okudumKaydet(kitap_id)
    local g = self.settings:readSetting("okudum_gonderilen") or {}
    local simdi = os.time()
    for k, z in pairs(g) do
        if type(z) ~= "number" or simdi - z > OKUDUM_SONRASI then g[k] = nil end
    end
    g[tostring(kitap_id)] = simdi
    self.settings:saveSetting("okudum_gonderilen", g)
end

--- Eklenti bu kitabı son bir gün içinde "Okudum" yaptı mı?
function BinKitap:yeniOkudum(kitap_id)
    local g = self.settings:readSetting("okudum_gonderilen")
    local z = type(g) == "table" and g[tostring(kitap_id)]
    return type(z) == "number" and os.time() - z < OKUDUM_SONRASI
end

--- Okudum olan kitaba gelen ilerleme yeniden okuma işareti mi?
function BinKitap:ilerlemeYenidenOkumaMi(oge)
    if oge.otomatik_eslesme then return false end -- eşleşme doğrulanmadı
    if not oge.yuzde or oge.yuzde >= 0.9 then return false end -- kitabın sonu: yeni bitirmiş
    return not self:yeniOkudum(oge.kitap_id)
end

--- "sor" (varsayılan) | "otomatik" | "hayir"
function BinKitap:yenidenOkumaAyari()
    local a = self.settings:readSetting("yeniden_okuma")
    if a == "otomatik" or a == "hayir" then return a end
    return "sor"
end

--- Bu kitap yeniden okunmaya başlandı: bitiş ekranı bu okumanın sonunda yine çıksın.
-- Açık kitaba hemen, öbür dosyalara açıldıklarında (yenidenOkumaAcilis) uygulanır.
function BinKitap:yenidenOkumaIsaretle(kitap_id)
    local id = tostring(kitap_id)
    local y = self.settings:readSetting("yeniden_okunan") or {}
    y[id] = math.max(os.time(), (tonumber(y[id]) or 0) + 1) -- 3., 4. okuma da ayrı sayılsın
    self.settings:saveSetting("yeniden_okunan", y)
    local red = self.settings:readSetting("yeniden_okuma_red")
    if type(red) == "table" and red[id] then
        red[id] = nil
        self.settings:saveSetting("yeniden_okuma_red", red)
    end
    self.settings:flush()
    local acik = self.ui and self.ui.document and self:kitapBilgisi()
    if acik and tostring(acik.id) == id then self:yenidenOkumaAcilis(acik) end
end

function BinKitap:yenidenOkumaAcilis(kitap)
    local y = self.settings:readSetting("yeniden_okunan")
    local id = kitap and kitap.id and tostring(kitap.id)
    local z = id and type(y) == "table" and y[id]
    if not z or (kitap.yeniden_okuma or 0) >= z then return end
    kitap.yeniden_okuma = z
    kitap.okudum_islendi, kitap.bitis_reddedildi = nil, nil
    self:kitapKaydetAyar(kitap)
end

--- Okudum olan kitaba yeni okuma ekler (kuyruk işi olarak döner). durum: Okuyorum (varsayılan,
-- yeniden okumaya başladın) ya da Okudum (yeniden okuyup bitirdin, okuma olarak eklensin).
function BinKitap:yenidenOkumaGonder(kitap_id, durum)
    durum = durum or Api.DURUM.okuyorum
    local r, err, tur = Api:yeniOkumaEkle(kitap_id, durum)
    if not r then return nil, err, tur end
    -- Kendi değişikliğimizi "sitede değişmiş" sanıp KOReader'a geri yansıtmayalım
    if self.bkDurumKaydet then self:bkDurumKaydet(kitap_id, durum, true) end
    if durum == Api.DURUM.okuyorum then
        self:yenidenOkumaIsaretle(kitap_id)
        return { yeni_okuma = true, durum_metni = _("yeni okuma başladı (önceki okumaların duruyor)") }
    end
    self:okudumKaydet(kitap_id)
    if self.hedefBildirimiPlanla then pcall(self.hedefBildirimiPlanla, self) end
    return { yeni_okuma = true, durum_metni = _("Okudum, yeni okuma olarak eklendi (önceki okumaların duruyor)") }
end

--- Okunmuş kitap yeniden okunuyor/bitirildi görünce bir kez sorar (oturum başına).
-- hedef = Okuyorum: yeniden okumaya mı başladın? ("Hayır" 30 gün hatırlanır)
-- hedef = Okudum: yeniden okuyup bitirdin, bu okuma yeni okuma olarak eklensin mi?
function BinKitap:yenidenOkumaSor(oge, hedef)
    hedef = hedef or Api.DURUM.okuyorum
    local id = tostring(oge.kitap_id)
    local anahtar = id .. ":" .. hedef
    ORTAK.yeniden_sorulan = ORTAK.yeniden_sorulan or {}
    if ORTAK.yeniden_sorulan[anahtar] then return end
    local bitti = hedef == Api.DURUM.okudum
    local red = self.settings:readSetting("yeniden_okuma_red")
    if not bitti and type(red) == "table" and red[id] and os.time() - red[id] < YENIDEN_RED_SURESI then return end
    ORTAK.yeniden_sorulan[anahtar] = true
    UIManager:scheduleIn(1, function()
        local dialog
        local function evet()
            UIManager:close(dialog)
            ORTAK.yeniden_sorulan[anahtar] = nil
            self:siraya({ tur = "durum", kitap_id = oge.kitap_id, kitap_adi = oge.kitap_adi, durum = hedef, yeni_okuma = true })
            if not Api:kimlikVar() then return self:kimlikUyarisi() end
            NetworkMgr:runWhenOnline(function() self:kuyruguGonder(false) end)
        end
        local baslik, dugmeler
        if bitti then
            baslik = T(_("“%1” 1000Kitap'ta zaten \"Okudum\" görünüyor.\n\nBu kitabı yeniden okuyup bitirdiysen bu okumayı yeni bir okuma (2., 3., 4. … okuma) olarak ekleyeyim mi? Önceki okumaların olduğu gibi kalır."),
                oge.kitap_adi or id)
            dugmeler = {
                {{ text = _("Yeni okuma olarak ekle"), callback = evet }},
                {{ text = _("Hayır, aynı okuma"), callback = function() UIManager:close(dialog) end }},
            }
        else
            baslik = T(_("“%1” 1000Kitap'ta \"Okudum\" görünüyor.\n\nYeniden mi okuyorsun? Önceki okumaların olduğu gibi kalır; 1000Kitap'ta yeni bir okuma (2., 3., 4. … okuma) başlar."),
                oge.kitap_adi or id)
            dugmeler = {
                {{ text = _("Yeniden okuyorum: yeni okuma başlat"), callback = evet }},
                {{ text = _("Hayır, sadece bakıyorum"), callback = function()
                    UIManager:close(dialog)
                    local r = self.settings:readSetting("yeniden_okuma_red") or {}
                    r[id] = os.time()
                    self.settings:saveSetting("yeniden_okuma_red", r)
                    self.settings:flush()
                end }},
                {{ text = _("Sonra sor"), callback = function() UIManager:close(dialog) end }},
            }
        end
        dialog = ButtonDialog:new{ title = baslik, title_align = "left", buttons = dugmeler }
        UIManager:show(dialog)
    end)
end

function BinKitap:ogeGonder(oge)
    -- Hayalet modunda kendiliğinden işler gitmez (açılmadan önce sıraya girmiş olsalar da)
    if BinKitap.otomatikOge(oge) and self:hayaletMi(oge.kitap_id) then return { atlandi = true } end
    if oge.tur == "alinti" then
        local sonuc, err, tur = Api:alintiEkle(oge.kitap_id, oge.soz, oge.sayfa, oge.ekbilgi, {
            ilerlemeyi_guncelle = self.settings:isTrue("ilerleme_guncelle"),
            konu_id = oge.konu_id, yorum_ayari = oge.yorum_ayari,
        })
        if sonuc and self.sonAlintiKaydet then self:sonAlintiKaydet(oge) end
        if sonuc then self:gonderilenAlintiKaydet(oge, sonuc) end
        if sonuc and self.cevrimdisiAlintiKaydet then self:cevrimdisiAlintiKaydet(oge, sonuc) end
        return sonuc, err, tur
    elseif oge.tur == "ozel_not" then
        local sonuc, err, tur = Api:ozelNotEkle(oge.kitap_id, oge.metin, oge.anahtar)
        if sonuc and self.sonAlintiKaydet then self:sonAlintiKaydet(oge) end
        return sonuc, err, tur
    elseif oge.tur == "ileti" then
        return Api:iletiEkle(oge.metin, {
            baslik = oge.baslik, konu_id = oge.konu_id, konu_adi = oge.konu_adi, yorum_ayari = oge.yorum_ayari,
        })
    elseif oge.tur == "puan" then
        return Api:puanVer(oge.kitap_id, oge.puan)
    elseif oge.tur == "inceleme" then
        return Api:incelemeKaydet(oge.kitap_id, oge.metin, oge.yorum_ayari)
    elseif oge.tur == "kitaplik_ekle" then
        local eklenen = self.settings:readSetting("kitapliga_eklenen") or {}
        if not oge.yok_biliniyor then
            local m, err, tur = Api:okumaDurumu(oge.kitap_id)
            if not m then return nil, err, tur end
            if m.kitaplikta then return { atlandi = true } end
        end
        local sonuc, err, tur = Api:kitapligaEkle(oge.kitap_id)
        if sonuc then
            eklenen[tostring(oge.kitap_id)] = true
            self.settings:saveSetting("kitapliga_eklenen", eklenen)
        end
        return sonuc, err, tur
    elseif oge.tur == "kitaplik_cikar" then
        local eklenen = self.settings:readSetting("kitapliga_eklenen") or {}
        local anahtar = tostring(oge.kitap_id)
        if oge.otomatik and not eklenen[anahtar] then return { atlandi = true, sessiz = true } end
        -- Aynı istek ekle/çıkar diye çalışıyor: sadece gerçekten kitaplıktaysa gönder
        local m, err, tur = Api:okumaDurumu(oge.kitap_id)
        if not m then return nil, err, tur end
        local sonuc
        if m.kitaplikta then
            sonuc, err, tur = Api:kitaplikDegistir(oge.kitap_id)
        else
            sonuc = { atlandi = true, sessiz = oge.otomatik }
        end
        if sonuc and eklenen[anahtar] then
            eklenen[anahtar] = nil
            self.settings:saveSetting("kitapliga_eklenen", eklenen)
        end
        return sonuc, err, tur
    elseif oge.tur == "durum" then
        -- Aynı durumu tekrar göndermek onu kaldırabilir; önce mevcut duruma bak.
        local m, err, tur = Api:okumaDurumu(oge.kitap_id)
        if not m then return nil, err, tur end
        if m.durum == Api.DURUM.okudum and oge.durum == Api.DURUM.okudum then
            -- Zaten Okudum: onaylanmışsa yeni okuma olarak ekle; bitiş ekranından ya da elle
            -- geldiyse sor (yeniden okuyup bitirmiş olabilirsin); toplu/kendiliğinden ise dokunma.
            if oge.yeni_okuma then return self:yenidenOkumaGonder(oge.kitap_id, Api.DURUM.okudum) end
            if oge.elle and not oge.otomatik and not self:yeniOkudum(oge.kitap_id) then
                self:yenidenOkumaSor(oge, Api.DURUM.okudum)
            end
            return { atlandi = true }
        end
        if m.durum == oge.durum then return { atlandi = true } end
        if oge.sadece_bossa and m.durum ~= Api.DURUM.yok then return { atlandi = true } end
        if m.durum == Api.DURUM.okudum and oge.durum ~= Api.DURUM.okudum then
            -- Daha önce okunmuş kitap: eski "Okudum" hiç bozulmaz. Okuyorum = yeni (2.) okuma.
            if oge.durum == Api.DURUM.okuyorum then
                if oge.otomatik then
                    local ne = self:yenidenOkumaAyari()
                    if ne == "hayir" then return { atlandi = true } end
                    if ne == "sor" then
                        self:yenidenOkumaSor(oge)
                        return { atlandi = true }
                    end
                end
                return self:yenidenOkumaGonder(oge.kitap_id)
            end
            -- Kendiliğinden Yarım/Okuyacağım yapma (ör. KOReader'da durum değişince)
            if oge.otomatik then return { atlandi = true } end
        end
        -- Tarihli okuma yalnızca kitapta açık bir okuma yokken: yoksa ikinci bir okuma kaydı açılır
        local tarih
        if oge.tarih_bas and oge.tarih_bit and oge.durum == Api.DURUM.okudum
                and (m.durum == Api.DURUM.yok or m.durum == Api.DURUM.okuyacagim) then
            tarih = { bas = oge.tarih_bas, bit = oge.tarih_bit }
        end
        local sonuc, err2, tur2 = Api:durumAyarla(oge.kitap_id, oge.durum, tarih)
        -- Kendi değişikliğimizi "sitede değişmiş" sanıp KOReader'a geri yansıtmayalım
        if sonuc and self.bkDurumKaydet then self:bkDurumKaydet(oge.kitap_id, oge.durum, true) end
        -- Bildirim planlanamazsa bile gönderim başarılıdır
        if sonuc and oge.durum == Api.DURUM.okudum then self:okudumKaydet(oge.kitap_id) end
        if sonuc and oge.durum == Api.DURUM.okudum and self.hedefBildirimiPlanla then pcall(self.hedefBildirimiPlanla, self) end
        return sonuc, err2, tur2
    elseif oge.tur == "ilerleme" or oge.tur == "seans" then
        local m, err, tur = Api:okumaDurumu(oge.kitap_id)
        if not m then return nil, err, tur end
        local islem = oge.tur == "seans" and "Okuma seansı" or "İlerleme"
        local function atla(sebep)
            BinKitap.hataKaydet("atlandi", islem, T("%1: %2", oge.kitap_adi or oge.kitap_id, sebep))
            return { atlandi = true, sebep = sebep }
        end
        if m.durum == Api.DURUM.okudum and self:ilerlemeYenidenOkumaMi(oge) then
            -- Okunmuş kitapta ilerleme: yeniden okunuyor olabilir
            local ne = self:yenidenOkumaAyari()
            if ne == "otomatik" then
                local r, e2, t2 = self:yenidenOkumaGonder(oge.kitap_id)
                if not r then return nil, e2, t2 end
                m, err, tur = Api:okumaDurumu(oge.kitap_id)
                if not m then return nil, err, tur end
            elseif ne == "sor" then
                self:yenidenOkumaSor(oge)
            end
        end
        if m.durum ~= Api.DURUM.okuyorum then
            return atla(T(_("1000Kitap'ta \"%1\", sayfa yalnızca \"Okuyorum\" olan kitapta güncellenir"),
                Api.DURUM_ADI[m.durum] or tostring(m.durum)))
        end
        if not m.okuma_id then return atla(_("1000Kitap okuma kaydını döndürmedi")) end
        local sayfa, toplam = sayfaHesapla(oge, m)
        if not sayfa then return atla(_("kitabın sayfa sayısı bilinmiyor (baskıyı seç)")) end
        if oge.tur == "seans" then
            return Api:seansTamamla(m.okuma_id, sayfa, oge.sure, oge.istemci_kodu)
        end
        if m.mevcut_sayfa and sayfa <= m.mevcut_sayfa then return { atlandi = true } end
        return Api:sayfaGuncelle(m.okuma_kitap_id or oge.kitap_id, m.okuma_id, toplam, sayfa)
    end
    return { atlandi = true }
end

local OZET_METNI = {
    alinti = "%1 alıntı gönderildi.", ozel_not = "%1 gizli alıntı gönderildi.", ileti = "%1 ileti paylaşıldı.",
    puan = "%1 puan gönderildi.", inceleme = "%1 inceleme gönderildi.",
    ilerleme = "%1 ilerleme gönderildi.", seans = "%1 okuma seansı gönderildi.",
    kitaplik_ekle = "%1 kitap kitaplığına eklendi.", kitaplik_cikar = "%1 kitap kitaplığından çıkarıldı.",
}

--- Sırayı arka planda, okumayı bölmeden yavaş yavaş gönderir: bir seferde tek iş,
-- işler arasında ARKA_ARALIK saniye; sayfa yeni çevrildiyse biraz bekler. Ağ yoksa durur,
-- Wi-Fi gelince (onNetworkConnected) kaldığı yerden sürer. Bitince kısa bir özet gösterir.
--- 1000Kitap'ın günlük sınırı ("Sıkı okur olarak 1 günde en fazla 500 alıntı
--- paylaşabilirsiniz"): o türden iş bugün bir daha denenmez, sırada bekler ve
--- ertesi gün kendiliğinden gönderilir. Silinmez.
function BinKitap.gunlukSinirMi(err)
    err = tostring(err or "")
    return err:find("günde en fazla", 1, true) ~= nil or err:find("gunde en fazla", 1, true) ~= nil
end

function BinKitap:sinirliTurler()
    local s = self.settings:readSetting("gunluk_sinir")
    if type(s) ~= "table" or s.tarih ~= os.date("%Y-%m-%d") or type(s.turler) ~= "table" then return {} end
    return s.turler
end

function BinKitap:sinirKaydet(tur)
    local bugun = os.date("%Y-%m-%d")
    local s = self.settings:readSetting("gunluk_sinir")
    if type(s) ~= "table" or s.tarih ~= bugun or type(s.turler) ~= "table" then s = { tarih = bugun, turler = {} } end
    s.turler[tur] = true
    self.settings:saveSetting("gunluk_sinir", s)
end

--- Sıradaki gönderilebilir işin yeri (bugün sınırı dolan türler atlanır).
function BinKitap:siradakiYer(k)
    local engel = self:sinirliTurler()
    for i, oge in ipairs(k) do
        if not engel[oge.tur] then return i end
    end
end

--- Sınır yüzünden bekleyenler için tek satır.
function BinKitap:sinirMetni(k)
    local engel = self:sinirliTurler()
    local n = 0
    for _i, oge in ipairs(k or self:kuyruk()) do if engel[oge.tur] then n = n + 1 end end
    if n == 0 then return nil end
    return T(_("1000Kitap'ın günlük sınırı doldu: %1 alıntı sırada bekliyor, yarın kendiliğinden gönderilir. Hiçbiri silinmedi."), n)
end

function BinKitap:yavasGonder()
    if self:hizModu() then return end
    if ORTAK.arka_plan or #self:kuyruk() == 0 or not Api:kimlikVar() then return end
    if not self:siradakiYer(self:kuyruk()) then return end -- hepsi günlük sınırda
    ORTAK.arka_plan = { gonderilen = 0, hata = 0, hatalar = {} }
    local adim
    local function devam(sn) UIManager:scheduleIn(sn, adim) end
    local function bitir(mesaj)
        local d = ORTAK.arka_plan
        ORTAK.arka_plan = nil
        self.settings:flush()
        if not d then return end
        local satirlar = {}
        if d.gonderilen > 0 then satirlar[#satirlar + 1] = T(_("1000Kitap: %1 iş arka planda gönderildi."), d.gonderilen) end
        if d.hata > 0 then
            satirlar[#satirlar + 1] = T(_("%1 iş gönderilemedi:"), d.hata)
            for _i, h in ipairs(d.hatalar) do satirlar[#satirlar + 1] = h end
        end
        if mesaj then satirlar[#satirlar + 1] = mesaj end
        if d.sinir then satirlar[#satirlar + 1] = self:sinirMetni() end
        if #satirlar > 0 and (d.gonderilen + d.hata >= TOPLU_ESIK or d.hata > 0 or mesaj or d.sinir) then
            UIManager:show(InfoMessage:new{ text = table.concat(satirlar, "\n"), timeout = d.hata > 0 and 8 or 4 })
        end
    end
    local yazilmadi = 0
    adim = function()
        local d = ORTAK.arka_plan
        if not d then return end
        if ORTAK.gonderiliyor then return devam(5) end -- elle gönderim sürüyor
        if not Api:kimlikVar() then return bitir() end
        if not NetworkMgr:isOnline() then
            ORTAK.arka_plan = nil -- Wi-Fi gelince yeniden başlar
            return
        end
        if os.time() - (ORTAK.son_etkilesim or 0) < ARKA_SESSIZLIK then return devam(ARKA_SESSIZLIK) end
        local k = self:kuyruk()
        local yer = self:siradakiYer(k)
        local oge = yer and k[yer]
        if not oge then return bitir() end
        ORTAK.gonderiliyor = true
        local ok, sonuc, err, tur = pcall(function() return self:ogeGonder(oge) end)
        ORTAK.gonderiliyor = false
        if ok and not sonuc and tur == "sunucu" and BinKitap.gunlukSinirMi(err) then
            -- sırada kalsın; bu tür bugün bir daha denenmez, diğer işler sürer
            self:sinirKaydet(oge.tur)
            self.settings:flush()
            d.sinir = true
            return devam(self:gonderimAraligi(ARKA_ARALIK))
        end
        if not ok then
            logger.err("1000Kitap: arka plan gönderim hatası", sonuc)
            BinKitap.hataKaydet("eklenti", oge.tur, tostring(sonuc))
            err, tur, sonuc = tostring(sonuc), "sunucu", nil
        end
        if not sonuc and tur == "ag" then
            ORTAK.arka_plan = nil -- sırada kalsın; ağ gelince tekrar denenir
            return
        end
        if not sonuc and tur == "yetki" then
            return bitir(err)
        end
        table.remove(k, yer)
        self.settings:saveSetting("kuyruk", k)
        local tekrarlanabilir = oge.tur == "kitaplik_ekle" or oge.tur == "kitaplik_cikar"
            or oge.tur == "durum" or oge.tur == "ilerleme" or oge.tur == "puan"
        yazilmadi = yazilmadi + 1
        if not tekrarlanabilir or yazilmadi >= 10 then
            self.settings:flush()
            yazilmadi = 0
        end
        if sonuc then
            if not sonuc.atlandi then d.gonderilen = d.gonderilen + 1 end
        else
            d.hata = d.hata + 1
            if #d.hatalar < 5 then
                local ozet = (oge.tur == "alinti" and kisalt(oge.soz or "", 50))
                    or ((oge.tur == "ozel_not" or oge.tur == "ileti") and kisalt(oge.metin or "", 50))
                    or (oge.kitap_adi or "")
                d.hatalar[#d.hatalar + 1] = T(_("• %1: %2"), ozet, err or "?")
            end
            if oge.tur == "ileti" and self.iletiGeriAl then self:iletiGeriAl(oge) end
        end
        if not self:siradakiYer(k) then return bitir() end
        devam(self:gonderimAraligi(ARKA_ARALIK))
    end
    devam(2)
end

--- Uyku tetikleyicileri: güç düğmesi ("guc"), zaman aşımı ("otomatik") ve eklentinin uyku düğmesi ("menu").
-- Ayarı hiç değiştirilmemişse eski "uykuda_gonder" ayarına bakılır.
function BinKitap:uykuAyarAcik(anahtar)
    local v = self.settings:readSetting("uyku_" .. anahtar)
    if v == nil then return self.settings:nilOrTrue("uykuda_gonder") end
    return v == true
end

--- Güç düğmesi ile zaman aşımı eklentiye aynı uyku olayıyla geldiği için ikisinden biri açıksa gönderilir.
function BinKitap:uykuTetikAcik(tetik)
    if tetik == "menu" then return self:uykuAyarAcik("menu") end
    return self:uykuAyarAcik("guc") or self:uykuAyarAcik("otomatik")
end

--- Cihaz uykuya geçerken sıradaki birkaç işi hemen gönderir (en fazla 5 iş / 8 sn).
-- Yalnızca başarılı olanlar sıradan çıkar; hata olursa durur, iş sırada kalır.
local UYKU_EN_FAZLA, UYKU_SURESI = 5, 8
function BinKitap:uykuOncesiGonder(tetik)
    if self:hizModu() or not self:uykuTetikAcik(tetik) then return 0 end
    if ORTAK.gonderiliyor or not Api:kimlikVar() or not NetworkMgr:isOnline() then return 0 end
    local k = self:kuyruk()
    if #k == 0 then return 0 end
    local bas, gonderilen = os.time(), 0
    ORTAK.gonderiliyor = true
    while gonderilen < UYKU_EN_FAZLA and os.time() - bas < UYKU_SURESI do
        local yer = self:siradakiYer(k)
        local oge = yer and k[yer]
        if not oge then break end
        local ok, sonuc, err, tur = pcall(function() return self:ogeGonder(oge) end)
        if ok and not sonuc and tur == "sunucu" and BinKitap.gunlukSinirMi(err) then
            self:sinirKaydet(oge.tur)
            sonuc = nil
        end
        if not ok then
            logger.err("1000Kitap: uyku öncesi gönderim hatası", sonuc)
            BinKitap.hataKaydet("eklenti", oge.tur, tostring(sonuc))
            sonuc = nil
        end
        if not sonuc then break end
        table.remove(k, yer)
        gonderilen = gonderilen + 1
    end
    ORTAK.gonderiliyor = false
    if gonderilen > 0 then
        self.settings:saveSetting("kuyruk", k)
        self.settings:flush()
    end
    return gonderilen
end

--- Bekleyen işleri uygun yoldan sürdürür (çoksa arka planda, azsa sessizce).
function BinKitap:bekleyenleriSurdur(gecikme)
    if self:hizModu() then return end
    local n = #self:kuyruk()
    if n == 0 or not Api:kimlikVar() or not NetworkMgr:isOnline() then return end
    if not self:siradakiYer(self:kuyruk()) then return end -- hepsi günlük sınırda, yarın
    if n > TOPLU_ESIK then
        self:yavasGonder()
    else
        UIManager:scheduleIn(gecikme or 3, function()
            if NetworkMgr:isOnline() then self:kuyruguGonder(true) end
        end)
    end
end

--- Elle ya da arka planda gönderim sürüyor mu?
function BinKitap.gonderimSuruyor()
    return ORTAK.gonderiliyor or ORTAK.arka_plan ~= nil
end

function BinKitap:arkaPlandaMi()
    return ORTAK.arka_plan ~= nil
end

--- Çok iş birden sıraya girdiyse arka planda, azsa hemen (ilerlemeyle) gönderir.
function BinKitap:sirayiGonder(yeni_is_sayisi)
    if not Api:kimlikVar() then return self:kimlikUyarisi() end
    if (yeni_is_sayisi or 0) > TOPLU_ESIK then
        if self:hizModu() then
            return self:bildir(T(_("%1 iş sıraya alındı. Hız modu açık: \"Bekleyen gönderiler\"e dokununca gönderilir."), yeni_is_sayisi), 5)
        end
        self:bildir(T(_("%1 iş sıraya alındı. Arka planda, okumanı bölmeden yavaş yavaş gönderilecek; \"Bekleyen gönderiler\"den izleyebilirsin."), yeni_is_sayisi), 5)
        if NetworkMgr:isOnline() then self:yavasGonder() end
        return
    end
    NetworkMgr:runWhenOnline(function() self:kuyruguGonder(false) end)
end

--- Bekleyen bir işin ekranda gösterilen kısa adı: ne gönderildiğini belli eder.
local function ogeEtiketi(oge)
    local ad = oge.kitap_adi or "?"
    local tur = oge.tur
    if tur == "alinti" then
        return T(_("alıntı: “%1” (%2)"), kisalt(oge.soz or "", 50), ad)
    elseif tur == "ozel_not" then
        return T(_("gizli alıntı: “%1” (%2)"), kisalt(oge.metin or "", 50), ad)
    elseif tur == "ileti" then
        return T(_("ileti: “%1”"), kisalt(oge.metin or "", 60))
    elseif tur == "durum" then
        return T(_("durum: %1 → %2"), ad, Api.DURUM_ADI[oge.durum] or "?")
    elseif tur == "puan" then
        return T(_("puan: %1 (%2)"), ad, tostring(oge.puan or "?"))
    elseif tur == "ilerleme" then
        return T(_("sayfa ilerlemesi: %1"), ad)
    elseif tur == "seans" then
        return T(_("okuma seansı: %1"), ad)
    elseif tur == "inceleme" then
        return T(_("inceleme: %1"), ad)
    elseif tur == "kitaplik_ekle" then
        return T(_("kitaplığa ekle: %1"), ad)
    elseif tur == "kitaplik_cikar" then
        return T(_("kitaplıktan çıkar: %1"), ad)
    end
    return ad
end

--- ayrintili: elle istenen gönderimde (Bekleyen gönderiler) her işte ekranda ne gönderildiğini gösterir.
function BinKitap:kuyruguGonder(sessiz, bitince, ayrintili)
    local function son()
        if bitince then bitince() end
    end
    if ORTAK.gonderiliyor then return son() end
    if not Api:kimlikVar() then
        if not sessiz then self:kimlikUyarisi() end
        return son()
    end
    if #self:kuyruk() == 0 then
        if not sessiz then self:bildir(_("Bekleyen gönderi yok.")) end
        return son()
    end
    ORTAK.gonderiliyor = true
    local sayac, durum_mesajlari, hatalar = {}, {}, {}
    local toplam, yapilan, iptal = #self:kuyruk(), 0, false
    local kutu, kapatiyorum
    local ilerleme_goster = not sessiz and (ayrintili or toplam >= 10)
    local function goster(etiket)
        if kutu then kapatiyorum = true; UIManager:close(kutu); kapatiyorum = false end
        local k
        local metin = T(_("1000Kitap'a gönderiliyor… %1\n\n%2 / %3"), BinKitap.yuzde(yapilan, toplam), yapilan, toplam)
        if etiket then metin = metin .. "\n\n" .. T(_("Şu an: %1"), etiket) end
        k = InfoMessage:new{
            text = metin .. "\n\n" .. _("Durdurmak için dokun; kalanlar sırada bekler."),
            dismiss_callback = function()
                if kapatiyorum then return end
                if kutu == k then kutu = nil end
                iptal = true
            end,
        }
        kutu = k
        UIManager:show(k)
        UIManager:forceRePaint()
    end
    local yazilmadi = 0

    local function bitir(durdu_mesaji, durdu_tur)
        if kutu then kapatiyorum = true; UIManager:close(kutu); kutu = nil; kapatiyorum = false end
        if yazilmadi > 0 then self.settings:flush() end
        ORTAK.gonderiliyor = false
        local satirlar = {}
        for tur, n in pairs(sayac) do
            satirlar[#satirlar + 1] = T(_(OZET_METNI[tur] or "%1 gönderildi."), n)
        end
        table.sort(satirlar)
        for _i, m in ipairs(durum_mesajlari) do satirlar[#satirlar + 1] = m end
        for _i, h in ipairs(hatalar) do satirlar[#satirlar + 1] = h end
        local sinir = self:sinirMetni()
        if sinir then satirlar[#satirlar + 1] = sinir end
        local basarili_bir_sey = #satirlar > 0
        if durdu_mesaji then
            satirlar[#satirlar + 1] = durdu_mesaji
            local kalan = #self:kuyruk()
            if kalan > 0 then satirlar[#satirlar + 1] = T(_("%1 gönderi sırada bekliyor."), kalan) end
        end
        if #satirlar > 0 then
            local metin = table.concat(satirlar, "\n")
            if #hatalar > 0 then
                self:hataGoster(metin)
            elseif durdu_mesaji then
                if sessiz and not basarili_bir_sey and durdu_tur ~= "yetki" then
                    logger.info("1000Kitap: gönderim ertelendi:", durdu_mesaji)
                else
                    self:hataGoster(metin)
                end
            else
                self:bildir(metin, sessiz and 2 or 3)
            end
        end
        son()
    end

    local function sonraki()
        if iptal then
            return bitir(_("Durduruldu."), "durdu")
        end
        local k = self:kuyruk()
        local yer = self:siradakiYer(k)
        local oge = yer and k[yer]
        if not oge then return bitir() end
        if ayrintili then goster(ogeEtiketi(oge)) end
        local ok, sonuc, err, tur = pcall(function() return self:ogeGonder(oge) end)
        if ok and not sonuc and tur == "sunucu" and BinKitap.gunlukSinirMi(err) then
            -- sırada kalsın; bu tür bugün bir daha denenmez, diğer işler sürer
            self:sinirKaydet(oge.tur)
            yazilmadi = yazilmadi + 1
            return UIManager:scheduleIn(GONDERIM_ARALIGI, sonraki)
        end
        if not ok then
            logger.err("1000Kitap: gönderim hatası", sonuc)
            BinKitap.hataKaydet("eklenti", oge.tur, tostring(sonuc))
            err, tur, sonuc = tostring(sonuc), "sunucu", nil
        end
        if not sonuc and (tur == "ag" or tur == "yetki") then
            return bitir(err, tur) -- öğe sırada kalsın, sonra tekrar denenir
        end
        table.remove(k, yer)
        self.settings:saveSetting("kuyruk", k)
        -- Tekrar gönderilmesi zarar vermeyen işlerde ayar dosyasını her seferinde yazma
        local tekrarlanabilir = oge.tur == "kitaplik_ekle" or oge.tur == "kitaplik_cikar"
            or oge.tur == "durum" or oge.tur == "ilerleme" or oge.tur == "puan"
        yazilmadi = yazilmadi + 1
        if not tekrarlanabilir or yazilmadi >= 10 then
            self.settings:flush()
            yazilmadi = 0
        end
        yapilan = yapilan + 1
        if ilerleme_goster and not ayrintili and (yapilan == 1 or yapilan % 5 == 0) then goster() end
        if sonuc then
            if oge.tur == "durum" then
                if not sonuc.atlandi then
                    durum_mesajlari[#durum_mesajlari + 1] = T(_("“%1”: %2"), oge.kitap_adi or "?",
                        sonuc.durum_metni or Api.DURUM_ADI[oge.durum] or "?")
                end
            elseif not sonuc.atlandi then
                sayac[oge.tur] = (sayac[oge.tur] or 0) + 1
            elseif oge.tur == "kitaplik_cikar" and not sonuc.sessiz then
                durum_mesajlari[#durum_mesajlari + 1] = T(_("“%1” zaten kitaplığında değildi."), oge.kitap_adi or "?")
            elseif oge.tur == "kitaplik_ekle" and not oge.otomatik then
                durum_mesajlari[#durum_mesajlari + 1] = T(_("“%1” zaten kitaplığındaydı."), oge.kitap_adi or "?")
            end
        else
            local ozet = (oge.tur == "alinti" and kisalt(oge.soz or "", 60))
                or ((oge.tur == "ozel_not" or oge.tur == "ileti") and kisalt(oge.metin or "", 60))
                or (oge.kitap_adi or "")
            hatalar[#hatalar + 1] = T(_("Gönderilemedi (%1): %2"), ozet, err or "?")
            if oge.tur == "ileti" and self.iletiGeriAl and self:iletiGeriAl(oge) then
                hatalar[#hatalar + 1] = _("İletin kaybolmadı: \"İleti yaz\"ı açınca taslak olarak duruyor.")
            end
        end
        if self:siradakiYer(k) then
            -- uzun sıralarda 25 işte bir kısa mola: işlemci ve pil rahatlasın
            local bekle = (yapilan % 25 == 0) and (self:performansModu() and 1 or 8) or self:gonderimAraligi(GONDERIM_ARALIGI)
            UIManager:scheduleIn(bekle, sonraki)
        else
            bitir()
        end
    end
    if ilerleme_goster and not ayrintili then goster() end
    sonraki()
end

--- Arka planda gönderim: bağlıysa hemen; değilse ve izin varsa Wi-Fi'yi açıp
-- gönderdikten sonra kapatır.
function BinKitap:arkaPlanGonder(wifi_acabilir)
    if self:hizModu() then return end -- hız modu: elle gönderilir
    if #self:kuyruk() == 0 or not Api:kimlikVar() then return end
    if NetworkMgr:isOnline() then
        return self:kuyruguGonder(true)
    end
    if not wifi_acabilir or not self.settings:isTrue("otomatik_wifi") then return end
    if not NetworkMgr.turnOnWifiAndWaitForConnection or ORTAK.wifi_biz_actik then return end
    ORTAK.wifi_biz_actik = true
    local ok = pcall(function()
        NetworkMgr:turnOnWifiAndWaitForConnection(function()
            self:kuyruguGonder(true, function()
                if ORTAK.wifi_biz_actik then
                    ORTAK.wifi_biz_actik = false
                    pcall(function() NetworkMgr:turnOffWifi() end)
                end
            end)
        end)
    end)
    if not ok then ORTAK.wifi_biz_actik = false end
end

--- "Gönder ve uyku moduna geç": sıradaki birkaç işi gönderir. Wi-Fi kapalıysa geçici açar,
-- gönderdikten sonra kapatır, sonra cihazı uyutur. Bağlanamazsa iş sırada kalır.
function BinKitap:gonderVeUyut()
    if self.ui.document then
        self:araVer()
        ORTAK.uyku_araVer = true -- onSuspend aynı işi ikinci kez yapmasın
    end
    ORTAK.elle_uyku = true
    local bitti, wifiBizActi = false, false
    local function uyut()
        if bitti then return end
        bitti = true
        if wifiBizActi then
            wifiBizActi = false
            pcall(function() NetworkMgr:turnOffWifi() end)
        end
        if UIManager.suspend then
            UIManager:suspend()
        else
            ORTAK.elle_uyku, ORTAK.uyku_araVer = nil, nil
            self:bildir(_("Bu cihazda uyku komutu kullanılamıyor."))
        end
    end
    local function gonder()
        pcall(self.uykuOncesiGonder, self, "menu")
        uyut()
    end
    if #self:kuyruk() == 0 or not Api:kimlikVar() or NetworkMgr:isOnline() then
        return gonder()
    end
    if not NetworkMgr.turnOnWifiAndWaitForConnection then return uyut() end
    wifiBizActi = true
    local ok = pcall(function() NetworkMgr:turnOnWifiAndWaitForConnection(gonder) end)
    if not ok then return uyut() end
    -- bağlanamazsa en geç 40 sn sonra vazgeç: işler sırada kalır
    UIManager:scheduleIn(40, uyut)
end

---------------------------------------------------------------------------
-- Olaylar
---------------------------------------------------------------------------

function BinKitap:onReaderReady()
    self:seansBaslat()
    self._okuma_son_sayfa = self.ui.getCurrentPage and self.ui:getCurrentPage() or nil
    if self.koboKitapAcildi then
        local ok, hata = pcall(self.koboKitapAcildi, self)
        if not ok then logger.err("1000Kitap: Kobo notları", hata) end
    end
    local kitap = self:kitapBilgisi()
    if kitap then
        if not kitap.renk_baslangic then
            kitap.renk_baslangic = os.date("%Y-%m-%d %H:%M:%S")
            self:kitapKaydetAyar(kitap)
        end
        if not kitap.basili_sayfa and NetworkMgr:isOnline() and not self:hizModu() then
            -- Kütüphane eşleştirmesinde atlanan basılı sayfa sayısını şimdi al
            UIManager:scheduleIn(5, function()
                local b = Api:kitapBilgisi(kitap.id)
                if b and b.sayfa and self.ui.document then
                    kitap.basili_sayfa = b.sayfa
                    kitap.yayinevi = kitap.yayinevi or b.yayinevi
                    self:kitapKaydetAyar(kitap)
                end
            end)
        end
        local function acilisIsleri(k)
            self:yenidenOkumaAcilis(k)
            self:koDurumuKontrol()
            if self.settings:readSetting("ilerleme_modu") == nil and not self.settings:isTrue("ilerleme_soruldu") then
                UIManager:scheduleIn(3, function() if self.ui.document then self:ilerlemeSor() end end)
            end
            if self.acilistaBkDurumu then self:acilistaBkDurumu(k) end
            self:acilistaOkuyorum(k)
        end
        if kitap.otomatik then
            UIManager:scheduleIn(1, function()
                if self.ui.document then self:otomatikEslesmeSor(kitap, acilisIsleri) end
            end)
        else
            acilisIsleri(kitap)
        end
    elseif Api:kimlikVar() and NetworkMgr:isOnline() and not self:hizModu() then
        -- ISBN ya da Calibre kimliği varsa sormadan eşleştir
        local bilgi = self:belgeBilgisi()
        if bilgi.isbn or bilgi.kitap_id then
            UIManager:scheduleIn(2, function()
                if self:kitapBilgisi() then return end
                local k = self:kesinEslesme(bilgi)
                if k then self:kitapSecildi(k) end
            end)
        end
    end
    if self.uykuMesajiGuncelle then self:uykuMesajiGuncelle() end
    if self:hizModu() then return end
    if #self:kuyruk() > TOPLU_ESIK and Api:kimlikVar() and NetworkMgr:isOnline() then
        self:yavasGonder()
    elseif #self:kuyruk() > 0 and Api:kimlikVar() and NetworkMgr:isOnline() then
        UIManager:scheduleIn(4, function() self:kuyruguGonder(true) end)
    end
end

function BinKitap:onPageUpdate(pageno)
    ORTAK.son_etkilesim = os.time()
    self:seansIlerle()
    self:okumaSay(pageno)
    local k = self:ilerlemeKipleri()
    if self:hizModu() or not (k.yuzde10 or k.sayfa) then return end
    local kitap = self:kitapBilgisi()
    local yuzde = self:mevcutYuzde()
    if not kitap or not yuzde then return end
    local gonder = false
    if k.yuzde10 then
        local dilim = math.floor(yuzde * 10)
        if dilim > (kitap.son_ilerleme_dilimi or 0) then
            kitap.son_ilerleme_dilimi = dilim
            gonder = true
        end
    end
    if k.sayfa then
        local son = kitap.son_ilerleme_sayfa
        if not son then
            kitap.son_ilerleme_sayfa = pageno
            self:kitapKaydetAyar(kitap)
        elseif math.abs(pageno - son) >= k.sayfa then
            kitap.son_ilerleme_sayfa = pageno
            gonder = true
        end
    end
    if gonder then
        self:kitapKaydetAyar(kitap)
        self:ilerlemeSirala(kitap)
        self:arkaPlanGonder(false)
    end
end

--- Eklentinin bağlı olduğu ekran (dosya tarayıcısı ya da okuyucu) kapanınca 1000Kitap ekranı da kapansın;
-- yoksa eski bir eklenti örneğine bağlı ekran yığında kalır.
function BinKitap:onCloseWidget()
    if self._ekran then
        UIManager:close(self._ekran)
        self._ekran = nil
    end
end

function BinKitap:onCloseDocument()
    self:araVer()
    self:arkaPlanGonder(true)
end

function BinKitap:onSuspend()
    if self.ui.document and not ORTAK.uyku_araVer then self:araVer() end
    ORTAK.uyku_araVer = nil
    local elle = ORTAK.elle_uyku
    ORTAK.elle_uyku = nil
    self:uykuOncesiGonder(elle and "menu" or "guc_otomatik")
end

function BinKitap:onResume()
    ORTAK.elle_uyku = nil
    if self.ui.document then self:seansBaslat() end
    if self.uykuMesajiGuncelle then self:uykuMesajiGuncelle() end
    -- Wi-Fi uyanınca açık kaldıysa bekleyenleri sürdür; kapalıysa onNetworkConnected halleder
    UIManager:scheduleIn(5, function() self:bekleyenleriSurdur(1) end)
end

function BinKitap:onEndOfBook()
    self:bitisEkrani()
end

function BinKitap:onAnnotationsModified()
    if not self.ui.document then return end
    UIManager:scheduleIn(self:gonderimAraligi(3), function()
        if not self.ui.document then return end
        self:silinenAlintilariSor()
        if self:renkTaramasi() > 0 then self:arkaPlanGonder(false) end
    end)
end

function BinKitap:onNetworkConnected()
    self:bekleyenleriSurdur(3)
    if self.guncellemeKendiliginden and not self:hizModu() then self:guncellemeKendiliginden() end
end

function BinKitap:onBinKitapSimdiGonder()
    NetworkMgr:runWhenOnline(function() self:kuyruguGonder(false, nil, true) end)
    return true
end

function BinKitap:onBinKitapNeOkusam()
    if self.neOkusam then self:neOkusam() end
    return true
end

---------------------------------------------------------------------------
-- Menü
---------------------------------------------------------------------------

function BinKitap:addToMainMenu(menu_items)
    menu_items.binkitap = {
        text = _("1000Kitap"),
        sorting_hint = "tools",
        sub_item_table_func = function() return BinKitap.acikTut(self:menuOgeleri()) end,
    }
    -- Kısayol: ana menü sekmesinde (☰) doğrudan 1000Kitap ekranı
    if self.ekranAc then
        menu_items.binkitap_ekran = {
            text = _("1000Kitap ekranı"),
            sorting_hint = "main",
            callback = function(touchmenu_instance)
                if touchmenu_instance and touchmenu_instance.closeMenu then touchmenu_instance:closeMenu() end
                self:ekranAc()
            end,
        }
    end
end

function BinKitap:secenekMenusu(anahtar, varsayilan, secenekler)
    local ogeler = {}
    for _i, s in ipairs(secenekler) do
        ogeler[#ogeler + 1] = {
            text = s.ad,
            radio = true,
            checked_func = function()
                local v = self.settings:readSetting(anahtar)
                if v == nil then v = varsayilan end
                return v == s.kod
            end,
            callback = function()
                self.settings:saveSetting(anahtar, s.kod)
                self.settings:flush()
                if s.sonra then s.sonra() end
            end,
            help_text = s.yardim,
        }
    end
    return ogeler
end

function BinKitap:renkMenusu()
    local ogeler = {}
    local secenekler = {
        { kod = nil, ad = _("Otomatik moda uy") },
        { kod = "alinti", ad = _("Herkese açık alıntı") },
        { kod = "ozel", ad = _("Gizli alıntı (yalnızca sen)") },
        { kod = "yok", ad = _("Hiçbir zaman gönderme") },
    }
    for _i, r in ipairs(RENKLER) do
        local alt = {}
        for _i, s in ipairs(secenekler) do
            alt[#alt + 1] = {
                text = s.ad,
                radio = true,
                checked_func = function()
                    local e = self.settings:readSetting("renk_eylemleri") or {}
                    return e[r.kod] == s.kod
                end,
                callback = function()
                    local onceki, onceki_moddan = self:renkEylemi(r.kod)
                    local e = self.settings:readSetting("renk_eylemleri") or {}
                    local z = self.settings:readSetting("renk_zamanlari") or {}
                    e[r.kod] = s.kod
                    self.settings:saveSetting("renk_eylemleri", e)
                    local yeni = self:renkEylemi(r.kod)
                    local simdi = os.date("%Y-%m-%d %H:%M:%S")
                    -- Renk ilk kez etkinleşince o andan önceki vurgular gönderilmesin
                    if yeni and not onceki then
                        z[r.kod] = simdi
                    elseif not yeni then
                        z[r.kod] = nil
                    elseif onceki_moddan then
                        z[r.kod] = self.settings:readSetting("otomatik_mod_zamani") or simdi
                    end
                    self.settings:saveSetting("renk_zamanlari", z)
                    self.settings:flush()
                end,
            }
        end
        ogeler[#ogeler + 1] = {
            text_func = function()
                local eylem, moddan = self:renkEylemi(r.kod)
                local ad = (eylem == "alinti" and _("herkese açık alıntı"))
                    or (eylem == "ozel" and _("gizli alıntı")) or _("gönderme")
                if moddan then ad = ad .. _(" (otomatik mod)") end
                return T(_("%1: %2"), r.ad, ad)
            end,
            sub_item_table = alt,
        }
    end
    ogeler[1].help_text = _("Seçtiğin renkte yeni bir vurgu yaptığında eklenti onu otomatik gönderir. \"Otomatik moda uy\" seçiliyse bu renk, otomatik vurgu gönderimi açıkken gider; kapalıyken gitmez. \"Hiçbir zaman gönderme\" moda rağmen bu renkte göndermez. Bir rengi açmadan önce o renkle yaptığın vurgular gönderilmez.")
    return ogeler
end

function BinKitap:okuyorumZamaniMenusu()
    local function secenek(deger, metin)
        return {
            text = metin, radio = true,
            checked_func = function() return self:okuyorumZamani() == deger end,
            callback = function() self.settings:saveSetting("okuyorum_zamani", deger); self.settings:flush() end,
        }
    end
    local adlar = { okuyunca = _("%2 ya da 20 sayfa okuyunca"), acilis = _("açılınca"), hic = _("hiçbir zaman") }
    return {
        text_func = function()
            return T(_("\"Okuyorum\" yap: %1"), adlar[self:okuyorumZamani()])
        end,
        help_text = _("Kitap 1000Kitap'ta ne zaman kendiliğinden \"Okuyorum\" olsun? Varsayılan: kitabın %2'sini ya da 20 basılı sayfasını okuyunca (hangisi önce gelirse). Yalnızca ileri çevrilen sayfalar sayılır; içindekilerden atlamak ya da bir göz atmak sayılmaz. Okuma kapanışta kaydedilir, sonraki açılışta kaldığı yerden sayılır."),
        sub_item_table = {
            secenek("okuyunca", _("%2 ya da 20 sayfa okuyunca (önerilen)")),
            secenek("acilis", _("Eşleşince / açılınca")),
            secenek("hic", _("Hiçbir zaman")),
        },
    }
end

function BinKitap:yenidenOkumaMenusu()
    local function secenek(deger, metin)
        return {
            text = metin, radio = true,
            checked_func = function() return self:yenidenOkumaAyari() == deger end,
            callback = function() self.settings:saveSetting("yeniden_okuma", deger); self.settings:flush() end,
        }
    end
    local adlar = { sor = _("sor"), otomatik = _("yeni okuma başlat"), hayir = _("dokunma") }
    return {
        text_func = function()
            return T(_("Okunmuş kitabı yeniden açınca: %1"), adlar[self:yenidenOkumaAyari()])
        end,
        help_text = _("1000Kitap'ta \"Okudum\" olan bir kitabı yeniden okumaya başladığında ne olsun? Yeni okuma önceki okumalarını bozmaz; 1000Kitap'ta 2., 3., 4. … okuma olarak görünür. Menüden elle \"Okuyorum\" seçersen de böyle olur. Zaten Okudum olan kitabı yeniden bitirince de yeni okuma olarak eklemeyi sorar."),
        sub_item_table = {
            secenek("sor", _("Sor (önerilen)")),
            secenek("otomatik", _("Sormadan yeni okuma başlat")),
            secenek("hayir", _("Dokunma")),
        },
    }
end

function BinKitap:ayarlarMenusu()
    local g_mod = {
        self:modMenusu(),
        self:hataGunluguMenusu(),
        { text = _("Hesap bilgileri"), keep_menu_open = true, callback = function() self:kimlikPenceresi() end },
        {
            text = _("Bağlantıyı test et"), keep_menu_open = true,
            callback = function() NetworkMgr:runWhenOnline(function() self:baglantiTesti() end) end,
            separator = true,
        },
    }
    local g_okuma = {
        self:okuyorumZamaniMenusu(),
        self:yenidenOkumaMenusu(),
        {
            text = _("Kitap bitince bitiş ekranını göster"),
            checked_func = function() return self.settings:nilOrTrue("bitis_ekrani") end,
            callback = function() self.settings:flipNilOrTrue("bitis_ekrani"); self.settings:flush() end,
            help_text = _("Kitabın sonunda \"Okudum\", puan ve kısa incelemeyi tek ekranda sorar."),
        },
        {
            text = _("KOReader'daki kitap durumunu yansıt"),
            checked_func = function() return self.settings:nilOrTrue("durum_senkron") end,
            callback = function() self.settings:flipNilOrTrue("durum_senkron"); self.settings:flush() end,
            help_text = _("KOReader'da kitap durumunu değiştirdiğinde 1000Kitap'a da yansır: Bitti → Okudum, Beklemede → Yarım bıraktım, Okunuyor → Okuyorum."),
        },
        {
            text = _("1000Kitap'taki değişiklikleri KOReader'a yansıt"),
            checked_func = function() return self.settings:nilOrTrue("durum_ters") end,
            callback = function() self.settings:flipNilOrTrue("durum_ters"); self.settings:flush() end,
            help_text = _("Bir kitabın durumunu 1000Kitap'ta (site ya da telefon) değiştirdiysen, kitabı Kobo'da açınca KOReader'daki durumu da değiştirmeyi önerir: Okudum → Bitti, Yarım bıraktım → Beklemede, Okuyorum → Okunuyor. Tüm kitaplar için menüdeki \"Durumları 1000Kitap'tan al\"ı kullan."),
        },
        {
            text = _("\"Okudum\"dan sonra hedef ilerlemesini göster"),
            checked_func = function() return self.settings:nilOrTrue("hedef_bildirimi") end,
            callback = function() self.settings:flipNilOrTrue("hedef_bildirimi"); self.settings:flush() end,
            help_text = _("Bir kitap 1000Kitap'ta \"Okudum\" olunca yıllık okuma hedefinde nerede olduğunu kısa bir bildirimle gösterir. Hedefin yoksa bir şey göstermez."),
        },
        {
            text = _("Otomatik durum değişikliklerinde onay iste"),
            checked_func = function() return self.settings:isTrue("onay_sor") end,
            callback = function() self.settings:flipTrue("onay_sor"); self.settings:flush() end,
            separator = true,
        },
    }
    local g_gonderim = {
        {
            text_func = function()
                local k = self:ilerlemeKipleri()
                local ad = {}
                if k.kapaninca then ad[#ad + 1] = _("kapatınca") end
                if k.yuzde10 then ad[#ad + 1] = _("her %10") end
                if k.sayfa then ad[#ad + 1] = T(_("her %1 sayfa"), k.sayfa) end
                return T(_("Okuma ilerlemesi: %1"), #ad > 0 and table.concat(ad, ", ") or _("kapalı"))
            end,
            sub_item_table_func = function() return self:ilerlemeMenusu() end,
            help_text = _("Dikkat: 1000Kitap'ta \"Okuduğun sayfa sayısını güncellerken yeni bir gönderi paylaşılsın mı?\" ayarı açıksa her güncelleme herkese açık bir gönderi oluşturur. Önce o ayarı kapatmanı öneririm."),
        },
        {
            text = _("Okuma seanslarını kaydet (günlük seri)"),
            checked_func = function() return self.settings:isTrue("seans_kaydi") end,
            callback = function() self.settings:flipTrue("seans_kaydi"); self.settings:flush() end,
            help_text = _("Kitabı kapatınca ya da cihaz uykuya geçince okuduğun süreyi ve sayfayı 1000Kitap'taki okuma seanslarına ekler. 1 dakikadan kısa seanslar gönderilmez; bir sayfada 5 dakikadan uzun kalınan süre sayılmaz. Sayfa güncellemesi paylaşımı ayarın açıksa bir gönderi de oluşabilir."),
        },
        {
            text = _("Alıntıyla okuma ilerlemesini de güncelle"),
            checked_func = function() return self.settings:isTrue("ilerleme_guncelle") end,
            callback = function() self.settings:flipTrue("ilerleme_guncelle"); self.settings:flush() end,
            separator = true,
        },
        {
            text = _("İhtiyaç anında Wi-Fi"),
            checked_func = function() return self.settings:isTrue("otomatik_wifi") end,
            callback = function() self.settings:flipTrue("otomatik_wifi"); self.settings:flush() end,
            help_text = _("Kitabı kapatınca sırada bekleyen bir şey varsa Wi-Fi'yi açar, gönderir ve kapatır."),
        },
    }
    local g_alinti = {
        {
            text = _("Alıntıları varsayılan olarak gizli paylaş"),
            checked_func = function() return self.settings:isTrue("alinti_gizli") end,
            callback = function() self.settings:flipTrue("alinti_gizli"); self.settings:flush() end,
            help_text = _("Açıksa alıntı penceresi \"Gizli\" seçili açılır ve toplu gönderimde önce gizli seçenek gelir. Gizli alıntılar 1000Kitap'ta kitabın sayfasında yalnızca senin görebildiğin özel not olarak saklanır."),
        },
        { text = _("Renkle otomatik gönderim"), sub_item_table = self:renkMenusu() },
        {
            text_func = function()
                return T(_("Alıntılarda yorum izni: %1"), yorumAyariAdi(self.settings:readSetting("yorum_ayari") or 0))
            end,
            sub_item_table = (function()
                local s = {}
                for _i, y in ipairs(Api.YORUM_AYARLARI) do s[#s + 1] = { kod = y.kod, ad = y.ad } end
                return self:secenekMenusu("yorum_ayari", 0, s)
            end)(),
            separator = true,
        },
    }
    local g_kitaplik = {
        self:topluHizliOgesi(),
        {
            text = _("Eşleşen kitapları 1000Kitap kitaplığıma ekle"),
            checked_func = function() return self.settings:isTrue("kitapliga_ekle") end,
            callback = function() self.settings:flipTrue("kitapliga_ekle"); self.settings:flush() end,
            help_text = _("Bir kitap 1000Kitap'la eşleştiğinde (kütüphane eşleştirmesi dahil) 1000Kitap'taki kitaplığına da eklenir. Eşleşmeyi değiştirirsen eklentinin eklediği eski baskı çıkarılır; önceden kitaplığında olan kitaplara dokunulmaz."),
            separator = true,
        },
        {
            text = _("Okuduklarımı aktarırken okuma tarihlerini de gönder"),
            checked_func = function() return self.settings:nilOrTrue("aktar_tarihli") end,
            callback = function() self.settings:flipNilOrTrue("aktar_tarihli"); self.settings:flush() end,
            help_text = _("Okuduklarımı aktar, kitapları KOReader'daki okuma tarihleriyle (istatistiklerden ilk ve son okuma; yoksa Bitti işaretlediğin gün) \"Okudum\" yapar. Kapalıysa bugünün tarihiyle kaydedilir ve hepsi bu yılın hedefine sayılır."),
        },
    }
    local g_uyku = {
        {
            text = _("Güç düğmesiyle elle uyku"),
            keep_menu_open = true,
            checked_func = function() return self:uykuAyarAcik("guc") end,
            callback = function(tm)
                self.settings:saveSetting("uyku_guc", not self:uykuAyarAcik("guc"))
                self.settings:flush()
                if tm then tm:updateItems() end
            end,
            help_text = _("Cihazı güç düğmesiyle uyutunca sıradaki birkaç işi (en fazla 5, 8 saniye) gönderir. Kalanlar uyanınca ya da Wi-Fi bağlanınca sürer."),
        },
        {
            text = _("Otomatik uyku (zaman aşımı)"),
            keep_menu_open = true,
            checked_func = function() return self:uykuAyarAcik("otomatik") end,
            callback = function(tm)
                self.settings:saveSetting("uyku_otomatik", not self:uykuAyarAcik("otomatik"))
                self.settings:flush()
                if tm then tm:updateItems() end
            end,
            help_text = _("Cihaz boşta kalıp kendiliğinden uyuyunca gönderir. Eklenti bunu güç düğmesinden ayıramaz; ikisinden biri açıksa gönderir."),
        },
        {
            text = _("Eklentinin uyku düğmesiyle uyuyunca"),
            keep_menu_open = true,
            checked_func = function() return self:uykuAyarAcik("menu") end,
            callback = function(tm)
                self.settings:saveSetting("uyku_menu", not self:uykuAyarAcik("menu"))
                self.settings:flush()
                if tm then tm:updateItems() end
            end,
            help_text = _("1000Kitap menüsünün en üstündeki \"Gönder ve uyku moduna geç\" ile uyutunca gönderir; cihazın kendi uyku düğmesiyle göndermez."),
        },
    }
    if self.uykuMenuOgesi then g_uyku[#g_uyku + 1] = self:uykuMenuOgesi() end
    local ogeler = {
        { text = _("Mod ve bağlantı"), sub_item_table = g_mod },
        { text = _("Okuma"), sub_item_table = g_okuma },
        { text = _("Gönderim"), sub_item_table = g_gonderim },
        { text = _("Alıntılar"), sub_item_table = g_alinti },
        { text = _("Kitaplık"), sub_item_table = g_kitaplik },
        { text = _("Uyku"), sub_item_table = g_uyku },
    }
    if self.guncellemeMenuOgeleri then
        for _i, o in ipairs(self:guncellemeMenuOgeleri()) do ogeler[#ogeler + 1] = o end
    else
        ogeler[#ogeler + 1] = { text = T(_("Sürüm %1"), SURUM), enabled = false }
    end
    return ogeler
end

function BinKitap:bekleyenlerMenuOgesi()
    return {
        text_func = function()
            if ORTAK.arka_plan then
                return T(_("Bekleyen gönderiler: %1 (arka planda gönderiliyor)"), #self:kuyruk())
            end
            local k = self:kuyruk()
            if #k > 0 and not self:siradakiYer(k) then
                return T(_("Bekleyen gönderiler: %1 (günlük sınır, yarın)"), #k)
            end
            if self:hizModu() then return T(_("Bekleyen gönderiler: %1 (hız modu: dokun, gönder)"), #k) end
            return T(_("Bekleyen gönderiler: %1"), #k)
        end,
        keep_menu_open = true,
        callback = function()
            if #self:kuyruk() == 0 then return self:bildir(_("Bekleyen gönderi yok.")) end
            NetworkMgr:runWhenOnline(function() self:kuyruguGonder(false, nil, true) end)
        end,
        hold_callback = function(touchmenu_instance)
            if #self:kuyruk() == 0 then return end
            UIManager:show(ConfirmBox:new{
                text = _("Bekleyen tüm gönderiler silinsin mi?"),
                ok_text = _("Sil"),
                ok_callback = function()
                    ORTAK.arka_plan = nil
                    for _i, o in ipairs(self:kuyruk()) do
                        if o.vurgu_anahtari then self:vurguSilinmeIsaretle(o.kitap_id, o.vurgu_anahtari, true) end
                    end
                    self.settings:saveSetting("kuyruk", {})
                    self.settings:flush()
                    if touchmenu_instance then touchmenu_instance:updateItems() end
                end,
            })
        end,
        help_text = _("Dokun: beklemeden şimdi gönder (ilerleme gösterilir). Basılı tut: sırayı temizle. Çok iş birden sıraya girince arka planda kendiliğinden gönderilir."),
    }
end

local SILINEN_SINIR = 100 -- "Silinen gönderiler"de en fazla bu kadar kayıt tutulur

function BinKitap:silinenGonderiler()
    local s = self.settings:readSetting("silinen_gonderiler")
    if type(s) ~= "table" then
        s = {}
        self.settings:saveSetting("silinen_gonderiler", s)
    end
    return s
end

--- Bekleyen bir işi sıradan çıkarıp "Silinen gönderiler"e koyar; geri alınabilir.
function BinKitap:kuyruktanSil(oge)
    local k = self:kuyruk()
    local yer
    for i, o in ipairs(k) do
        if o == oge then yer = i; break end
    end
    if not yer then return false end
    table.remove(k, yer)
    self.settings:saveSetting("kuyruk", k)
    if oge.vurgu_anahtari then self:vurguSilinmeIsaretle(oge.kitap_id, oge.vurgu_anahtari, true) end
    local kayit = {}
    for key, v in pairs(oge) do kayit[key] = v end
    kayit.silinme = os.date("%Y-%m-%d %H:%M")
    local s = self:silinenGonderiler()
    table.insert(s, 1, kayit)
    while #s > SILINEN_SINIR do table.remove(s) end
    self.settings:saveSetting("silinen_gonderiler", s)
    self.settings:flush()
    return true
end

--- Silinen bir işi yeniden sıraya koyar. Aynı kitabın daha yeni bir işi sıradaysa onu bozmaz.
function BinKitap:silinenSiraya(kayit)
    local s = self:silinenGonderiler()
    local yer
    for i, o in ipairs(s) do
        if o == kayit then yer = i; break end
    end
    if not yer then return false, "yok" end
    local k = self:kuyruk()
    for _i, mevcut in ipairs(k) do
        if ayniIs(mevcut, kayit) or (kayit.anahtar and mevcut.anahtar == kayit.anahtar) then
            return false, "ayni"
        end
    end
    table.remove(s, yer)
    local oge = {}
    for key, v in pairs(kayit) do
        if key ~= "silinme" then oge[key] = v end
    end
    k[#k + 1] = oge
    self.settings:saveSetting("kuyruk", k)
    self.settings:saveSetting("silinen_gonderiler", s)
    if oge.vurgu_anahtari then self:vurguSilinmeIsaretle(oge.kitap_id, oge.vurgu_anahtari, false) end
    self.settings:flush()
    return true
end

--- Silinenlerin hepsini en eskiden başlayarak sıraya koyar. Döner: alınan, atlanan.
function BinKitap:silinenHepsiniSiraya()
    local s = self:silinenGonderiler()
    local alinan, atlanan = 0, 0
    for i = #s, 1, -1 do
        local ok, sebep = self:silinenSiraya(s[i])
        if ok then alinan = alinan + 1 elseif sebep == "ayni" then atlanan = atlanan + 1 end
    end
    return alinan, atlanan
end

function BinKitap:silinenKalici(kayit)
    local s = self:silinenGonderiler()
    for i, o in ipairs(s) do
        if o == kayit then
            table.remove(s, i)
            self.settings:saveSetting("silinen_gonderiler", s)
            self.settings:flush()
            return true
        end
    end
    return false
end

function BinKitap:bekleyenYonetimListesi()
    local k = self:kuyruk()
    if #k == 0 then
        return { { text = _("Bekleyen gönderi yok."), enabled = false } }
    end
    local liste = {}
    for _i, oge in ipairs(k) do
        liste[#liste + 1] = {
            text = ogeEtiketi(oge),
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                if self:kuyruktanSil(oge) then
                    self:bildir(_("Silindi. “Silinen gönderiler”den geri alabilirsin."), 2)
                else
                    self:bildir(_("Bu gönderi artık sırada değil."), 2)
                end
                if touchmenu_instance then
                    touchmenu_instance.item_table = self:bekleyenYonetimListesi()
                    touchmenu_instance:updateItems()
                end
            end,
        }
    end
    return liste
end

function BinKitap:silinenListesi()
    local s = self:silinenGonderiler()
    if #s == 0 then
        return { { text = _("Silinen gönderi yok."), enabled = false } }
    end
    local function yenile(touchmenu_instance)
        if touchmenu_instance then
            touchmenu_instance.item_table = self:silinenListesi()
            touchmenu_instance:updateItems()
        end
    end
    local liste = {
        {
            text = _("Hepsini sıraya al"),
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                local alinan, atlanan = self:silinenHepsiniSiraya()
                local metin = T(_("%1 gönderi sıraya alındı."), alinan)
                if atlanan > 0 then
                    metin = metin .. "\n" .. T(_("%1 gönderi, aynı kitabın daha yeni bir işi sırada olduğu için alınmadı."), atlanan)
                end
                self:bildir(metin, 4)
                yenile(touchmenu_instance)
            end,
        },
        {
            text = _("Listeyi temizle"),
            separator = true,
            callback = function(touchmenu_instance)
                UIManager:show(ConfirmBox:new{
                    text = _("Silinen gönderiler kalıcı olarak silinsin mi? Bunlar bir daha gönderilemez."),
                    ok_text = _("Sil"),
                    ok_callback = function()
                        self.settings:saveSetting("silinen_gonderiler", {})
                        self.settings:flush()
                        yenile(touchmenu_instance)
                    end,
                })
            end,
        },
    }
    for _i, kayit in ipairs(s) do
        liste[#liste + 1] = {
            text = T(_("%1 · %2"), ogeEtiketi(kayit), kayit.silinme or "?"),
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                local ok, sebep = self:silinenSiraya(kayit)
                if ok then
                    self:bildir(_("Sıraya alındı."), 2)
                elseif sebep == "ayni" then
                    self:bildir(_("Aynı kitabın daha yeni bir işi sırada; bu gönderi alınmadı."), 3)
                else
                    self:bildir(_("Bu kayıt artık listede değil."), 2)
                end
                yenile(touchmenu_instance)
            end,
            hold_callback = function(touchmenu_instance)
                UIManager:show(ConfirmBox:new{
                    text = _("Bu gönderi kalıcı olarak silinsin mi?"),
                    ok_text = _("Sil"),
                    ok_callback = function()
                        self:silinenKalici(kayit)
                        yenile(touchmenu_instance)
                    end,
                })
            end,
        }
    end
    return liste
end

--- Eklenti menüsünde bir öğeye dokununca menü komple kapanmasın: işlem yapan öğeler menüyü açık bırakır.
-- Alt menüler de (sonradan oluşanlar dahil) aynı kurala uyar.
function BinKitap.acikTut(liste)
    for _i, o in ipairs(liste) do
        if o.callback and o.keep_menu_open == nil then o.keep_menu_open = true end
        if type(o.sub_item_table) == "table" then BinKitap.acikTut(o.sub_item_table) end
        if o.sub_item_table_func then
            local f = o.sub_item_table_func
            o.sub_item_table_func = function()
                local t = f()
                if type(t) == "table" then BinKitap.acikTut(t) end
                return t
            end
        end
    end
    return liste
end

--- Ana menüde [bas+1 .. son] arasındaki öğeleri tek bir alt menüye toplar.
function BinKitap.grupla(ogeler, bas, metin)
    local son = #ogeler
    if son <= bas then return end
    local alt = {}
    for i = bas + 1, son do alt[#alt + 1] = ogeler[i] end
    for i = son, bas + 1, -1 do ogeler[i] = nil end
    ogeler[#ogeler + 1] = { text = metin, sub_item_table = alt }
end

function BinKitap:menuOgeleri()
    local ogeler = {}
    if self.ekranAc then
        ogeler[#ogeler + 1] = {
            text = _("1000Kitap ekranı"),
            callback = function(touchmenu_instance)
                if touchmenu_instance and touchmenu_instance.closeMenu then touchmenu_instance:closeMenu() end
                self:ekranAc()
            end,
            help_text = _("Okuduğun kitap, yıllık hedefin, Okuyacaklarım rafı, son alıntın ve bekleyen işler tek ekranda. Hareket ayarlarından \"1000Kitap: ekranı aç\" eylemine de bağlayabilirsin."),
            separator = true,
        }
    end
    -- En üstte: bekleyenleri gönderip cihazı uyutur (Ayarlar › Uyku içinde kalmasın)
    ogeler[#ogeler + 1] = {
        text = _("Gönder ve uyku moduna geç"),
        callback = function() self:gonderVeUyut() end,
        help_text = _("Bekleyen birkaç işi gönderir, Wi-Fi kapalıysa geçici açıp gönderdikten sonra kapatır ve cihazı uyutur."),
        separator = true,
    }
    local g_bukitap = #ogeler
    if self.ui.document then
        ogeler[#ogeler + 1] = {
            text_func = function()
                local k = self:kitapBilgisi()
                if not k then return _("Kitabı 1000Kitap'ta eşleştir") end
                local ek = k.otomatik and _(" · otomatik, onaylanmadı") or ""
                if self:hayaletMi(k.id) then ek = ek .. _(" · hayalet") end
                if k.yayinevi and k.yayinevi ~= "" then return T(_("Kitap: %1 (%2)"), k.adi, k.yayinevi) .. ek end
                return T(_("Kitap: %1"), k.adi) .. ek
            end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                local k = self:kitapBilgisi()
                local yenile = function() if touchmenu_instance then touchmenu_instance:updateItems() end end
                if k then
                    self:aramaPenceresi(kirp(k.adi .. " " .. (k.yazar or "")), function(s) self:kitapSecildi(s, yenile) end)
                else
                    self:kitapEslestir(yenile)
                end
            end,
        }
        ogeler[#ogeler + 1] = {
            text = _("Baskıyı değiştir"),
            enabled_func = function() return self:kitapBilgisi() ~= nil end,
            callback = function() self:baskiSec() end,
        }
        ogeler[#ogeler + 1] = {
            text = _("Okuma durumunu ayarla"),
            sub_item_table = {
                { text = _("Okuyorum"), callback = function() self:durumIstegi(Api.DURUM.okuyorum) end },
                { text = _("Okudum"), callback = function() self:durumIstegi(Api.DURUM.okudum) end },
                { text = _("Yarım bıraktım"), callback = function() self:durumIstegi(Api.DURUM.yarim) end },
                { text = _("Okuyacağım"), callback = function() self:durumIstegi(Api.DURUM.okuyacagim) end },
            },
        }
        ogeler[#ogeler + 1] = {
            text = _("Sayfamı şimdi gönder"),
            callback = function() self:sayfamiGonder() end,
            help_text = _("Kitapta kaçıncı sayfada olduğunu hemen 1000Kitap'a yazar ve sonucu söyler. Kitap orada \"Okuyorum\" değilse önce Okuyorum yapmayı önerir; \"Okudum\" ise yeni bir okuma başlatmayı ya da durumu düzeltmeyi sorar."),
        }
        ogeler[#ogeler + 1] = self:hayaletKitapOgesi()
        ogeler[#ogeler + 1] = { text = _("Puan ver"), callback = function() self:puanIstegi() end }
        if self.topluGonder then
            ogeler[#ogeler + 1] = { text = _("Bu kitabın vurgularını gönder"), callback = function() self:topluGonder() end }
        end
        if self.kitapKarti then
            ogeler[#ogeler + 1] = { text = _("Kitap bilgisi"), callback = function() self:kitapKarti() end }
            ogeler[#ogeler + 1] = {
                text = _("Popüler alıntılar"), callback = function() self:populerAlintilar() end,
            }
            ogeler[#ogeler + 1] = {
                text = _("Popüler incelemeler"), callback = function() self:populerIncelemeler() end,
                separator = true,
            }
        end
    end
    BinKitap.grupla(ogeler, g_bukitap, _("Bu kitap"))
    local g_kutup = #ogeler
    if self.okuyacaklaraEkle then
        ogeler[#ogeler + 1] = {
            text = _("Okuyacaklarıma ekle"),
            callback = function() self:okuyacaklaraEkle() end,
            help_text = _("Kobo'daki kitaplarından seçerek ya da 1000Kitap'ta arayarak \"Okuyacağım\" listene ekler. Okuduğun ya da okumakta olduğun kitaplara dokunulmaz."),
        }
    end
    if self.kutuphaneEslestir then
        ogeler[#ogeler + 1] = {
            text = _("Kütüphaneyi eşleştir"),
            callback = function() self:kutuphaneEslestir() end,
            help_text = _("Kobo'daki tüm kitapları 1000Kitap'ta arar; ISBN'i ya da başlığı ve yazarı birebir tutanları kendisi eşleştirir. Okuma durumlarını değiştirmez."),
        }
        if self.okuduklarimiAktar then
            ogeler[#ogeler + 1] = {
                text = _("Okuduklarımı aktar"),
                callback = function() self:okuduklarimiAktar() end,
                help_text = _("KOReader'da bitirdiğin kitapları bulur; seçtiklerini 1000Kitap'ta \"Okudum\" yapar, sonra vurgularını göndermek isteyip istemediğini sorar."),
            }
        end
        if self.durumlariAl then
            ogeler[#ogeler + 1] = {
                text = _("Durumları 1000Kitap'tan al"),
                callback = function() self:durumlariAl() end,
                help_text = _("Eşleşmiş kitapların 1000Kitap'taki durumlarına yavaşça bakar, KOReader'dakinden farklı olanları listeler; seçtiklerini KOReader'da Bitti / Beklemede / Okunuyor yapar. KOReader'da durumu olan kitaplara ancak 1000Kitap'ta değiştiyse dokunmayı önerir."),
            }
        end
        ogeler[#ogeler + 1] = {
            text_func = function() return T(_("Emin olunamayanları gözden geçir (%1)"), self:belirsizSayisi()) end,
            enabled_func = function() return self:belirsizSayisi() > 0 end,
            callback = function() self:kutuphaneGozdenGecir() end,
        }
        ogeler[#ogeler + 1] = {
            text_func = function() return T(_("Atlananlar (%1)"), self:atlananSayisi()) end,
            enabled_func = function() return self:atlananSayisi() > 0 end,
            callback = function() self:atlananlarListesi() end,
        }
        ogeler[#ogeler + 1] = {
            text = _("1000Kitap kitaplığım"),
            sub_item_table_func = function() return self:kitaplikMenusu() end,
            separator = true,
        }
    end
    BinKitap.grupla(ogeler, g_kutup, _("Kütüphane"))
    local g_kesif = #ogeler
    if self.neOkusam then
        ogeler[#ogeler + 1] = { text = _("Ne okusam?"), callback = function() self:neOkusam() end }
        if self.kesifListeleriMenusu then
            ogeler[#ogeler + 1] = {
                text = _("Kitap listeleri"),
                help_text = _("Sitenin Kitaplar sekmesindeki listeler: sana özel öneriler, son 7 günün en çok okunanları, yeni çıkanlar, en iyiler… Kobo'nda olanlar ✓ ile işaretli; dokununca açabilir ya da Okuyacaklarına ekleyebilirsin."),
                sub_item_table_func = function() return self:kesifListeleriMenusu() end,
            }
        end
        ogeler[#ogeler + 1] = {
            text = _("Okuyacaklarım koleksiyonunu güncelle"),
            callback = function() self:koleksiyonGuncelle() end,
        }
        ogeler[#ogeler + 1] = { text = _("Okuma hedefi"), sub_item_table_func = function() return self:hedefMenusu() end }
    end
    BinKitap.grupla(ogeler, g_kesif, _("Keşif"))
    if self.iletiYaz then
        ogeler[#ogeler + 1] = {
            text_func = function()
                return self:iletiTaslagi() and _("İleti yaz (taslak var)") or _("İleti yaz")
            end,
            callback = function() self:iletiYaz() end,
            help_text = _("Alıntı değil, kendi yazını 1000Kitap'ta ileti olarak paylaşır. Okuduğun kitabı etiketleyebilirsin."),
        }
    end
    if self.koboMenusu and self:koboVarMi() then
        ogeler[#ogeler + 1] = {
            text = _("Kobo Senkron"),
            help_text = _("Kobo'nun kendi okuyucusunda yaptığın vurguları, notları ve yer imlerini KOReader'a aktarır; okuma ilerlemesini eşleştirir, Kobo listelerini KOReader koleksiyonu yapar. Kobo'dan gelen vurgular 1000Kitap'a kendiliğinden gönderilmez."),
            sub_item_table_func = function() return self:koboMenusu() end,
        }
    end
    local g_alinti = #ogeler
    ogeler[#ogeler + 1] = {
        text = _("Alıntılarımda ara"),
        enabled_func = function() return Api:kimlikVar() end,
        sub_item_table_func = function() return self:alintiAramaMenusu() end,
    }
    ogeler[#ogeler + 1] = {
        text = _("Yinelenen alıntıları temizle"),
        help_text = _("1000Kitap profilindeki Alıntılar bölümünü okur; aynı kitapta aynı metne sahip alıntılardan ilk gönderileni bırakıp sonrakileri, onaylarsan siler."),
        enabled_func = function() return Api:kimlikVar() end,
        callback = function() self:yinelenenAlintilar() end,
    }
    ogeler[#ogeler + 1] = {
        text = _("Alıntılarımı kaydet"),
        help_text = _("Profilindeki alıntıları ve kitap adlarını bu cihaza kaydeder; sonra internet olmadan da bakabilirsin. Yeniden kaydetmek kaydı günceller."),
        enabled_func = function() return Api:kimlikVar() end,
        callback = function() self:alintilariniKaydet() end,
    }
    ogeler[#ogeler + 1] = {
        text = _("Kayıtlı alıntılarım"),
        help_text = _("Kayıtlı alıntılara kitap kitap bakarsın; dokununca alıntı ayrı bir ekranda açılır. İnternet gerekmez."),
        callback = function() self:kayitliKitaplar() end,
    }
    ogeler[#ogeler + 1] = {
        text = _("Okuma kartı paylaş"),
        help_text = _("Şu an okuduğun kitabın ya da mevcut serinin estetik bir görselini telefona gönderir. Arka planı ve içeriği ayarlardan seçersin."),
        callback = function() self:okumaKartiSor() end,
    }
    ogeler[#ogeler + 1] = {
        text = _("Favori alıntılarım"),
        help_text = _("Favoriye eklediğin alıntılar. Yalnızca bu cihazda tutulur."),
        callback = function() self:favoriAlintilar() end,
    }
    ogeler[#ogeler + 1] = {
        text = _("Alıntı ekranı görünümü"),
        help_text = _("Alıntının tamamı ya da sadece başı, bilgi satırında neler görüneceği ve bilgi satırının yeri."),
        sub_item_table_func = function() return self:alintiGorunumMenusu() end,
    }
    ogeler[#ogeler + 1] = {
        text = _("Alıntıları dışa aktar (metin)"),
        help_text = _("Kayıtlı alıntıları kitap kitap, her kitap için bir metin dosyası olarak ana klasöre yazar (binkitap-alintilar). Dosyaları USB ile ya da bulut üzerinden telefona taşıyabilirsin."),
        callback = function() self:alintilariDisaAktar() end,
    }
    BinKitap.grupla(ogeler, g_alinti, _("Alıntılar"))
    local g_gonderim = #ogeler
    ogeler[#ogeler + 1] = self:bekleyenlerMenuOgesi()
    ogeler[#ogeler + 1] = {
        text_func = function() return T(_("Bekleyenleri yönet (%1)"), #self:kuyruk()) end,
        sub_item_table_func = function() return self:bekleyenYonetimListesi() end,
        help_text = _("Sıradaki gönderileri tek tek sil. Silinenler “Silinen gönderiler”de durur; oradan yeniden sıraya alabilirsin."),
    }
    ogeler[#ogeler + 1] = {
        text_func = function() return T(_("Silinen gönderiler (%1)"), #self:silinenGonderiler()) end,
        sub_item_table_func = function() return self:silinenListesi() end,
        help_text = _("Sildiğin gönderiler burada durur. Dokunursan yeniden sıraya girer; basılı tutarsan kalıcı silinir."),
    }
    ogeler[#ogeler + 1] = self:yanlisKitapOgesi()
    BinKitap.grupla(ogeler, g_gonderim, _("Gönderim"))
    ogeler[#ogeler + 1] = { text = _("Ayarlar"), sub_item_table_func = function() return self:ayarlarMenusu() end }
    return ogeler
end

-- Dosya tarayıcısı ve toplu işler, keşif özellikleri
yukle("binkitap_toplu")(BinKitap)
yukle("binkitap_kesif")(BinKitap)
yukle("binkitap_alinti_ara")(BinKitap)
yukle("binkitap_guncelle")(BinKitap)
yukle("binkitap_ileti")(BinKitap)
yukle("binkitap_aktar")(BinKitap)
yukle("binkitap_durum")(BinKitap)
yukle("binkitap_ekran")(BinKitap)
yukle("binkitap_yineleme")(BinKitap)
BinKitap.Qr = yukle("binkitap_qr")
BinKitap.Gorsel = yukle("binkitap_gorsel")
BinKitap.Pdf = yukle("binkitap_pdf")
yukle("binkitap_alintilarim")(BinKitap)
-- Kobo Senkron yüklenemezse (ör. eksik dosya) 1000Kitap onsuz çalışır
do
    local ok, hata = pcall(function() yukle("binkitap_kobo")(BinKitap) end)
    if not ok then logger.err("1000Kitap: Kobo Senkron yüklenemedi", hata) end
end

return BinKitap
