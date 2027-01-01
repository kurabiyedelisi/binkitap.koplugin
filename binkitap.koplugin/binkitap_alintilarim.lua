--[[
1000Kitap eklentisi: alıntılarımı kaydetme, kitap kitap bakma, favoriler ve alıntı ekranı.

- "Alıntılarımı kaydet": profildeki alıntılar okunur (Durdur ile durdurulabilir) ve cihazda
  adı henüz olmayan kitapların adları çekilir. Sonuç bu cihazda saklanır. Okuma yarıda kalırsa
  ya da hata olursa önceki kayıt olduğu gibi kalır.
- Kayıtlara internet olmadan bakılır: kitap listesi, bir kitabın alıntıları, favoriler.
- Favoriler yalnızca bu cihazda tutulur; 1000Kitap hesabına hiçbir şey yazılmaz.
- Alıntı ekranında önceki/sonraki düğmeleriyle liste sayfa sayfa gezilir; uzun alıntı
  ekranın sayfalarıyla okunur. Görünüm (tam metin ya da sadece baş, bilgi satırındaki
  alanlar, bilgi satırının yeri) menüden ayarlanır.
- Veriler ayar dosyasında (binkitap_alintilarim.lua) durur. Oturum kodu burada tutulmaz.
]]

local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local Menu = require("ui/widget/menu")
local NetworkMgr = require("ui/network/manager")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local T = require("ffi/util").template
local okLfs, lfs = pcall(require, "libs/libkoreader-lfs")

local KIRPMA_BAYT = 400

local ayar_nesne

--- Ayar dosyası: alintilar (kimlik → kayıt), kitap_adlari (kitap_id → ad), favoriler (kimlik → true),
--- gorunum (ekran ayarları), kaydedildi (son kayıt zamanı).
local function ayar()
    if not ayar_nesne then
        ayar_nesne = LuaSettings:open(DataStorage:getSettingsDir() .. "/binkitap_alintilarim.lua")
    end
    return ayar_nesne
end

local function depoAl()
    local a = ayar()
    return {
        alintilar = a:readSetting("alintilar") or {},
        kitap_adlari = a:readSetting("kitap_adlari") or {},
        favoriler = a:readSetting("favoriler") or {},
        gorunum = a:readSetting("gorunum") or {},
        kaydedildi = a:readSetting("kaydedildi"),
    }
end

local function depoYaz(d)
    local a = ayar()
    a:saveSetting("alintilar", d.alintilar)
    a:saveSetting("kitap_adlari", d.kitap_adlari)
    a:saveSetting("favoriler", d.favoriler)
    a:saveSetting("gorunum", d.gorunum)
    a:saveSetting("kaydedildi", d.kaydedildi)
    a:flush()
end

--- Görünüm ayarları; eksik alanlar varsayılana düşer.
local function bayrak(v, varsayilan)
    if v == nil then return varsayilan end
    return v == true
end

local function gorunumAl(d)
    local g = d.gorunum or {}
    local b = g.bilgi or {}
    return {
        metin = g.metin == "bas" and "bas" or "tam",
        baslik = g.baslik == "alt" and "alt" or "ust",
        -- Paylaş düğmesi: metin (QR), görsel ya da her seferinde sor.
        paylasim = (g.paylasim == "metin" or g.paylasim == "gorsel") and g.paylasim or "sor",
        bilgi = {
            kitap = bayrak(b.kitap, true),
            sayfa = bayrak(b.sayfa, true),
            tarih = bayrak(b.tarih, false),
        },
    }
end

--- Metni n bayttan kısaltır; UTF-8 karakterinin ortasından kesmez.
local function kisalt(s, n)
    s = tostring(s or ""):gsub("%s+", " ")
    if #s <= n then return s end
    local k = n
    while k > 1 do
        local b = s:byte(k + 1)
        if not b or b < 128 or b >= 192 then break end
        k = k - 1
    end
    return s:sub(1, k) .. "…"
end

local function kitapAdi(d, kitap_id)
    return d.kitap_adlari[kitap_id] or T(_("Adı bilinmeyen kitap (%1)"), kitap_id ~= "" and kitap_id or "?")
end

local function idSirala(a, b)
    local x, y = tonumber(a.id), tonumber(b.id)
    if x and y and x ~= y then return x > y end
    return tostring(a.id) > tostring(b.id)
end

local function zamanMetni(z)
    if type(z) ~= "number" or z <= 0 or z > 4102444800 then return nil end
    local ok, s = pcall(os.date, "%d.%m.%Y", z)
    return ok and s or nil
end

local function kitapinAlintilari(d, kitap_id)
    local liste = {}
    for _kimlik, q in pairs(d.alintilar) do
        if (q.kitap_id or "") == kitap_id then liste[#liste + 1] = q end
    end
    return liste
end

--- Kitap içi sıra: sayfa numarasına göre, eşitse kayıt sırasına göre.
local function sayfaSirala(a, b)
    local sa = tonumber(a.kitap_sayfasi) or math.huge
    local sb = tonumber(b.kitap_sayfasi) or math.huge
    if sa ~= sb then return sa < sb end
    return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
end

local function favoriAlintilarI(d)
    local liste = {}
    for kimlik in pairs(d.favoriler) do
        if d.alintilar[kimlik] then liste[#liste + 1] = d.alintilar[kimlik] end
    end
    return liste
end

--- Dosya adı için güvenli metin: yol ayırıcılar ve denetim karakterleri çıkar, uzunluğu sınırla.
local function dosyaAdi(s)
    local t = tostring(s or "")
    t = t:gsub("[/\\:%*%?\"<>|%c]", " ")
    t = t:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    t = kisalt(t, 80):gsub("…$", "")
    if t == "" then t = "kitap" end
    return t
end

return function(BinKitap)
    local Api = BinKitap.Api

    --- Kayıtlı depo (test ve diğer ekranlar için).
    function BinKitap:alintiDepo()
        return depoAl()
    end

    --- Adı bilinmeyen kitapların adlarını çeker. bitti(adlar, kalan): kalan = adı alınamayan kitap sayısı.
    function BinKitap:kitapAdlariniTamamla(alintilar, bitti)
        local Y = BinKitap.YINELEME
        local adlar = {}
        for k, v in pairs(depoAl().kitap_adlari) do adlar[k] = v end
        local eksik, goru = {}, {}
        for _i, a in ipairs(alintilar) do
            local k = a.kitap_id or ""
            if k ~= "" and not adlar[k] and not goru[k] then
                goru[k] = true
                eksik[#eksik + 1] = k
            end
        end
        if #eksik == 0 then return bitti(adlar, 0) end
        local i, cozulen, durduruldu = 0, 0, false
        local adim
        adim = function()
            i = i + 1
            if i > #eksik or durduruldu then
                return bitti(adlar, #eksik - cozulen)
            end
            if i % 10 == 1 then
                UIManager:show(InfoMessage:new{ text = T(_("Kitap adları alınıyor: %1 / %2"), i, #eksik), timeout = 3 })
            end
            local bilgi, _hata, tur = Api:kitapBilgisi(eksik[i])
            if bilgi and bilgi.adi ~= "" then
                adlar[eksik[i]] = bilgi.adi
                cozulen = cozulen + 1
            elseif tur == "ag" then
                durduruldu = true
            end
            UIManager:scheduleIn(Y.okuma_araligi, adim)
        end
        UIManager:scheduleIn(0.3, adim)
    end

    --- Kaydı yazar. Yalnızca okuma tamamlanınca çağrılır; eski kayıt bu noktaya kadar değişmez.
    function BinKitap:alintiKaydiYaz(alintilar, adlar, kalan)
        local kayit, sayi, kitaplar = {}, 0, {}
        for _i, a in ipairs(alintilar) do
            local kimlik = (a.id and a.id ~= "") and a.id or ("s" .. tostring(a.kitap_id or "") .. "|" .. tostring(a.soz or ""))
            if not kayit[kimlik] then
                kayit[kimlik] = {
                    id = kimlik, soz = a.soz, kitap_id = a.kitap_id or "",
                    kitap_sayfasi = a.kitap_sayfasi or "", zaman = a.zaman,
                }
                sayi = sayi + 1
                if (a.kitap_id or "") ~= "" then kitaplar[a.kitap_id] = true end
            end
        end
        local temiz, kitapSayisi = {}, 0
        for k in pairs(kitaplar) do
            kitapSayisi = kitapSayisi + 1
            temiz[k] = adlar[k]
        end
        local mevcut = depoAl()
        local favori = {}
        for kimlik in pairs(mevcut.favoriler) do
            if kayit[kimlik] then favori[kimlik] = true end
        end
        depoYaz({ alintilar = kayit, kitap_adlari = temiz, favoriler = favori, gorunum = mevcut.gorunum, kaydedildi = os.time() })
        local mesaj = T(_("%1 alıntı, %2 kitap kaydedildi. Çevrimdışıyken \"Kayıtlı alıntılarım\"dan bakabilirsin."), sayi, kitapSayisi)
        if kalan > 0 then
            mesaj = mesaj .. "\n\n" .. T(_("%1 kitabın adı alınamadı; sonra tekrar kaydedince tamamlanır."), kalan)
        end
        UIManager:show(InfoMessage:new{ text = mesaj, timeout = 10 })
    end

    --- "Alıntılarımı kaydet": okur, kitap adlarını tamamlar, cihaza yazar.
    function BinKitap:alintilariniKaydet()
        if not Api:kimlikVar() then return self:kimlikUyarisi() end
        local kadi = self.kullanici_adi
        if not kadi or kadi == "" then
            return self:hataGoster(_("Bunun için Ayarlar'da 1000Kitap kullanıcı adını gir (profil adresindeki ad)."))
        end
        NetworkMgr:runWhenOnline(function()
            self:alintilariOku(kadi, function(alintilar, hata, _ozet, durdu)
                if not alintilar then
                    if durdu then
                        return UIManager:show(InfoMessage:new{ text = _("Kayıt durduruldu. Önceki kayıt olduğu gibi duruyor."), timeout = 6 })
                    end
                    return self:hataGoster(T(_("Alıntılar okunamadı: %1\n\nÖnceki kayıt olduğu gibi duruyor."), hata))
                end
                self:kitapAdlariniTamamla(alintilar, function(adlar, kalan)
                    self:alintiKaydiYaz(alintilar, adlar, kalan)
                end)
            end, _("Alıntılar kaydediliyor…"))
        end)
    end

    --- Kayıtlı alıntılar: kitap listesi. İnternet gerekmez.
    function BinKitap:kayitliKitaplar()
        local d = depoAl()
        local gruplar, toplam = {}, 0
        for _kimlik, q in pairs(d.alintilar) do
            local k = q.kitap_id or ""
            if not gruplar[k] then gruplar[k] = { kitap_id = k, adi = kitapAdi(d, k), sayi = 0 } end
            gruplar[k].sayi = gruplar[k].sayi + 1
            toplam = toplam + 1
        end
        if toplam == 0 then
            return UIManager:show(InfoMessage:new{ text = _("Henüz kayıtlı alıntı yok. Önce \"Alıntılarımı kaydet\"e dokun."), timeout = 6 })
        end
        local sirali = {}
        for _k, g in pairs(gruplar) do sirali[#sirali + 1] = g end
        table.sort(sirali, function(a, b) return a.adi:lower() < b.adi:lower() end)
        local items = {}
        items[#items + 1] = { text = "⋮  " .. _("Tüm alıntılar · PDF"), mandatory = tostring(toplam), tumu = true }
        for _i, g in ipairs(sirali) do
            items[#items + 1] = { text = g.adi, mandatory = tostring(g.sayi), kitap_id = g.kitap_id }
        end
        local baslik = T(_("Kayıtlı alıntılar · %1 kitap, %2 alıntı"), #sirali, toplam)
        local kayitZamani = zamanMetni(d.kaydedildi)
        if kayitZamani then baslik = baslik .. "\n" .. T(_("Son kayıt: %1"), kayitZamani) end
        local menu
        menu = Menu:new{
            title = baslik,
            item_table = items,
            covers_fullscreen = true,
            is_borderless = true,
            is_popout = false,
            onMenuSelect = function(_m, item)
                if item.tumu then
                    self:alintiPdfPaylas(nil)
                    return true
                end
                self:alintiListesi(item.text, function(dd) return kitapinAlintilari(dd, item.kitap_id) end, false, item.kitap_id)
                return true
            end,
            close_callback = function() UIManager:close(menu) end,
        }
        UIManager:show(menu)
    end

    --- Alıntı listesi. secici(depo) kayıtları döndürür; kitapGoster: her satırda kitap adı yazılsın mı.
    --- kitapId verilirse listenin başında ⋮ satırı olur: kitap seçenekleri (QR) oradan açılır.
    function BinKitap:alintiListesi(baslik, secici, kitapGoster, kitapId)
        local menu
        local function ogeler()
            local d = depoAl()
            local liste = secici(d)
            table.sort(liste, idSirala)
            local items = {}
            if kitapId then
                items[#items + 1] = { text = "⋮  " .. _("Kitap seçenekleri · QR"), secenek = true }
            end
            for _i, q in ipairs(liste) do
                local onek = kitapGoster and (kitapAdi(d, q.kitap_id) .. " · ") or ""
                items[#items + 1] = {
                    text = onek .. kisalt(q.soz, kitapGoster and 80 or 110),
                    mandatory = d.favoriler[q.id] and "★" or "",
                    kayit = q,
                }
            end
            return items, #liste
        end
        local items, sayi = ogeler()
        if sayi == 0 then
            return UIManager:show(InfoMessage:new{ text = _("Gösterilecek alıntı yok."), timeout = 4 })
        end
        menu = Menu:new{
            title = baslik,
            item_table = items,
            covers_fullscreen = true,
            is_borderless = true,
            is_popout = false,
            onMenuSelect = function(_m, item)
                if item.secenek then
                    self:kitapSecenekleri(baslik, kitapId)
                    return true
                end
                -- Sıradaki alıntılar da listede olsun ki ekrandan önceki/sonraki ile gezilebilsin.
                local liste, indeks = {}, 1
                for _i, it in ipairs(menu.item_table) do
                    if it.kayit then
                        liste[#liste + 1] = it.kayit
                        if it == item then indeks = #liste end
                    end
                end
                self:alintiGoster(item.kayit, function()
                    if menu then menu:switchItemTable(baslik, (ogeler())) end
                end, liste, indeks, false)
                return true
            end,
            close_callback = function() UIManager:close(menu) end,
        }
        UIManager:show(menu)
    end

    --- Kitap seçenekleri (listenin başındaki ⋮): kitabın tüm alıntılarının QR'ı.
    function BinKitap:kitapSecenekleri(adi, kitapId)
        local d = depoAl()
        local sayi = #kitapinAlintilari(d, kitapId)
        local dlg
        local function kapat() UIManager:close(dlg) end
        dlg = ButtonDialog:new{
            title = adi,
            buttons = {
                { { text = T(_("Tüm alıntılar · QR (%1 alıntı)"), sayi), callback = function()
                    kapat()
                    self:kitapQrGoster(kitapId)
                end } },
                { { text = T(_("Tüm alıntılar · PDF (%1 alıntı)"), sayi), callback = function()
                    kapat()
                    self:alintiPdfPaylas(kitapId)
                end } },
                { { text = _("Vazgeç"), callback = kapat } },
            },
        }
        UIManager:show(dlg)
    end

    --- Bir kitabın tüm alıntıları sayfa sırasıyla tek metin olur; QR'a sığmayan kısım parçalara bölünür.
    function BinKitap:kitapQrGoster(kitapId)
        if not BinKitap.Qr then
            return UIManager:show(InfoMessage:new{ text = _("QR modülü yüklenemedi."), timeout = 6 })
        end
        local d = depoAl()
        local liste = kitapinAlintilari(d, kitapId)
        if #liste == 0 then
            return UIManager:show(InfoMessage:new{ text = _("Bu kitapta kayıtlı alıntı yok."), timeout = 6 })
        end
        table.sort(liste, sayfaSirala)
        local satirlar = { kitapAdi(d, kitapId) .. " · " .. T(_("%1 alıntı"), #liste) }
        for n, q in ipairs(liste) do
            local sayfa = (q.kitap_sayfasi and q.kitap_sayfasi ~= "") and T(_(" (s. %1)"), q.kitap_sayfasi) or ""
            satirlar[#satirlar + 1] = n .. ". " .. tostring(q.soz or "") .. sayfa
        end
        local parcalar = BinKitap.Qr.parcala(table.concat(satirlar, "\n\n"))
        local function goster() self:qrEkraniAc(parcalar, 1) end
        if #parcalar > 30 then
            UIManager:show(ConfirmBox:new{
                text = T(_("Bu kitap %1 QR'a bölünecek. Sırayla okutman gerekir. Devam edilsin mi?"), #parcalar),
                ok_text = _("Devam"),
                ok_callback = goster,
            })
        else
            goster()
        end
    end

    --- Tek alıntı, ayrı ekranda. liste/indeks: önceki-sonraki gezintisi için. tam: kırpılmış metin yerine tamamı.
    --- kapandi: ekranın son kapanışında (Kapat ya da X) çağrılır; favori ve gezinme ekranı yenilemez.
    function BinKitap:alintiGoster(q, kapandi, liste, indeks, tam)
        local d = depoAl()
        local g = gorunumAl(d)
        local kitap = kitapAdi(d, q.kitap_id)
        local sayfa = (q.kitap_sayfasi and q.kitap_sayfasi ~= "") and T(_("s. %1"), q.kitap_sayfasi) or nil
        local tarih = zamanMetni(q.zaman)
        local bilgi = {}
        if g.bilgi.kitap then bilgi[#bilgi + 1] = kitap end
        if g.bilgi.sayfa and sayfa then bilgi[#bilgi + 1] = sayfa end
        if g.bilgi.tarih and tarih then bilgi[#bilgi + 1] = tarih end
        local satir = #bilgi > 0 and table.concat(bilgi, " · ") or nil

        local tamMetin = tostring(q.soz or "")
        local uzun = #tamMetin > KIRPMA_BAYT
        local kirpik = g.metin == "bas" and uzun and not tam
        local soz = kirpik and kisalt(tamMetin, KIRPMA_BAYT) or tamMetin
        local govde = "“" .. soz .. "”"
        local metin = govde
        if satir then
            metin = g.baslik == "alt" and (govde .. "\n\n— " .. satir) or (satir .. "\n\n" .. govde)
        end

        local konum = (liste and #liste > 1 and indeks) and (" · " .. indeks .. "/" .. #liste) or ""
        local baslik = (g.bilgi.kitap and kitap or _("Alıntı")) .. konum
        local favori = d.favoriler[q.id] and true or false

        local ekran
        local function kapat()
            if ekran then UIManager:close(ekran); ekran = nil end
            if kapandi then kapandi() end
        end
        --- Aynı ekranı yeni içerikle yeniden açar (gezinme, favori, kırpma değişince). kapandi çağrılmaz.
        local function yeniden(yq, yi, yt)
            if ekran then UIManager:close(ekran); ekran = nil end
            self:alintiGoster(yq, kapandi, liste, yi, yt)
        end
        local function favoriDegis()
            local dd = depoAl()
            if dd.favoriler[q.id] then dd.favoriler[q.id] = nil else dd.favoriler[q.id] = true end
            depoYaz(dd)
            yeniden(q, indeks, tam)
        end

        local satirlar = { {
            { text = favori and _("★ Favoriden çıkar") or _("☆ Favoriye ekle"), callback = favoriDegis },
        } }
        if liste and #liste > 1 and indeks then
            local gezi = {}
            if indeks > 1 then
                gezi[#gezi + 1] = { text = _("◀ Önceki"), callback = function() yeniden(liste[indeks - 1], indeks - 1, false) end }
            end
            if indeks < #liste then
                gezi[#gezi + 1] = { text = _("Sonraki ▶"), callback = function() yeniden(liste[indeks + 1], indeks + 1, false) end }
            end
            satirlar[#satirlar + 1] = gezi
        end
        local alt = {}
        if g.metin == "bas" and uzun then
            alt[#alt + 1] = {
                text = tam and _("Kısalt") or _("Tamamını göster"),
                callback = function() yeniden(q, indeks, not tam) end,
            }
        end
        alt[#alt + 1] = { text = _("Kapat"), callback = kapat }
        satirlar[#satirlar + 1] = alt
        satirlar[#satirlar + 1] = { { text = _("Paylaş ›"), callback = function() self:alintiPaylas(q) end } }

        ekran = TextViewer:new{
            title = baslik,
            text = metin,
            buttons_table = satirlar,
            close_callback = kapandi,
        }
        UIManager:show(ekran)
    end

    --- QR için metin: söz ve kaynak (kitap, sayfa). Telefonda düz metin olarak görünür.
    local function qrMetni(d, q)
        local kaynak = kitapAdi(d, q.kitap_id)
        if q.kitap_sayfasi and q.kitap_sayfasi ~= "" then
            kaynak = kaynak .. T(_(", s. %1"), q.kitap_sayfasi)
        end
        return tostring(q.soz or "") .. "\n\n— " .. kaynak
    end

    --- Alıntı QR'ı. Uzun metin birkaç parçaya bölünür; her parça ayrı bir QR olur.
    function BinKitap:alintiQrGoster(q)
        if not BinKitap.Qr then
            return UIManager:show(InfoMessage:new{ text = _("QR modülü yüklenemedi."), timeout = 6 })
        end
        self:qrEkraniAc(BinKitap.Qr.parcala(qrMetni(depoAl(), q)), 1)
    end

    --- Paylaş: ayara göre metin (QR), görsel ya da her seferinde sorulur.
    function BinKitap:alintiPaylas(q)
        local tercih = gorunumAl(depoAl()).paylasim
        if tercih == "metin" then return self:alintiQrGoster(q) end
        if tercih == "gorsel" then return self:alintiGorselSor(q) end
        local dlg
        local function kapat() UIManager:close(dlg) end
        dlg = ButtonDialog:new{
            title = _("Nasıl paylaşılsın?"),
            buttons = {
                { { text = _("Metin (QR)"), callback = function() kapat(); self:alintiQrGoster(q) end } },
                { { text = _("Görsel"), callback = function() kapat(); self:alintiGorselSor(q) end } },
                { { text = _("Vazgeç"), callback = kapat } },
            },
        }
        UIManager:show(dlg)
    end

    --- Görsel paylaşımında arka plan (açık ya da koyu) sorulur.
    function BinKitap:alintiGorselSor(q)
        local dlg
        local function kapat() UIManager:close(dlg) end
        dlg = ButtonDialog:new{
            title = _("Arka plan"),
            buttons = {
                { { text = _("Açık"), callback = function() kapat(); self:alintiGorselPaylas(q, false) end },
                  { text = _("Koyu"), callback = function() kapat(); self:alintiGorselPaylas(q, true) end } },
                { { text = _("Vazgeç"), callback = kapat } },
            },
        }
        UIManager:show(dlg)
    end

    --- Alıntıdan estetik bir PNG kartı üretir ve telefona bağlantısını QR olarak verir.
    function BinKitap:alintiGorselPaylas(q, koyu)
        if not BinKitap.Gorsel then
            return UIManager:show(InfoMessage:new{ text = _("Görsel modülü yüklenemedi."), timeout = 6 })
        end
        local d = depoAl()
        local yol, hata = BinKitap.Gorsel.kartYaz({
            soz = q.soz,
            kitap = kitapAdi(d, q.kitap_id),
            sayfa = q.kitap_sayfasi,
            tarih = zamanMetni(q.zaman),
            koyu = koyu,
        })
        if not yol then
            return UIManager:show(InfoMessage:new{ text = T(_("Görsel hazırlanamadı: %1"), tostring(hata)), timeout = 8 })
        end
        self:gorselPaylasimBaslat(yol)
    end

    --- Alıntıları tek PDF dosyasına yazar (kitap kitap, sayfa sırasıyla) ve telefona geçici bağlantıyla verir.
    --- kitapId verilirse yalnız o kitabın alıntıları; verilmezse bütün kayıtlı alıntılar.
    function BinKitap:alintiPdfPaylas(kitapId)
        if not BinKitap.Pdf or not BinKitap.Gorsel then
            return UIManager:show(InfoMessage:new{ text = _("PDF modülü yüklenemedi."), timeout = 6 })
        end
        local d = depoAl()
        local liste = {}
        for _kimlik, q in pairs(d.alintilar) do
            if kitapId == nil or (q.kitap_id or "") == kitapId then liste[#liste + 1] = q end
        end
        if #liste == 0 then
            return UIManager:show(InfoMessage:new{ text = _("Paylaşılacak alıntı yok."), timeout = 6 })
        end
        table.sort(liste, function(a, b)
            local ka, kb = kitapAdi(d, a.kitap_id or ""):lower(), kitapAdi(d, b.kitap_id or ""):lower()
            if ka ~= kb then return ka < kb end
            if (a.kitap_id or "") ~= (b.kitap_id or "") then return (a.kitap_id or "") < (b.kitap_id or "") end
            return sayfaSirala(a, b)
        end)
        local girdi = {}
        for _i, q in ipairs(liste) do
            girdi[#girdi + 1] = {
                kitap = kitapAdi(d, q.kitap_id or ""),
                soz = q.soz,
                sayfa = q.kitap_sayfasi,
                tarih = zamanMetni(q.zaman),
            }
        end
        local bilgi = InfoMessage:new{ text = _("PDF hazırlanıyor…") }
        UIManager:show(bilgi)
        -- Büyük kitaplıkta yazım birkaç saniye sürebilir; bilgi önce gösterilsin diye bir sonraki turda yapılır.
        UIManager:scheduleIn(0.1, function()
            UIManager:close(bilgi)
            local yol = BinKitap.Gorsel.gecici(".pdf")
            local ok, sonuc, hata = pcall(BinKitap.Pdf.olustur, yol, girdi)
            if not ok or not sonuc then
                os.remove(yol)
                local neden = (not ok and tostring(sonuc)) or tostring(hata)
                return UIManager:show(InfoMessage:new{ text = T(_("PDF hazırlanamadı: %1"), neden), timeout = 8 })
            end
            self:dosyaPaylasimBaslat(yol, {
                icerik = "application/pdf",
                indirmeAdi = "alintilar.pdf",
                uzanti = ".pdf",
                baslik = _("Alıntılar PDF"),
                ipucu = _("Telefonun kamerasıyla okut; açılan bağlantıdan PDF'i indir. Telefon bu cihazla aynı Wi‑Fi'de olmalı. Kapatınca bağlantı geçersiz olur."),
                indirildi = _("PDF telefona indirildi."),
            })
        end)
    end

    --- Görseli (PNG) telefona geçici bağlantıyla verir.
    function BinKitap:gorselPaylasimBaslat(yol)
        return self:dosyaPaylasimBaslat(yol, {
            icerik = "image/png",
            indirmeAdi = "alinti.png",
            uzanti = ".png",
            baslik = _("Alıntı görseli"),
            ipucu = _("Telefonun kamerasıyla okut; açılan bağlantıdan görseli indir. Telefon bu cihazla aynı Wi‑Fi'de olmalı. Kapatınca bağlantı geçersiz olur."),
            indirildi = _("Görsel telefona indirildi."),
        })
    end

    --- Dosyayı telefona geçici bağlantıyla verir. Bağlantı QR olarak gösterilir; telefon indirince ya da
    --- ekran kapanınca sunucu durur ve dosya silinir. Wi-Fi kapalıysa geçici açılır, iş bitince kapanır.
    --- s: icerik (MIME), indirmeAdi, uzanti, baslik, ipucu, indirildi (metin).
    function BinKitap:dosyaPaylasimBaslat(yol, s)
        local G = BinKitap.Gorsel
        local wifiBizActi, oturum = false, nil
        local function wifiKapat()
            if wifiBizActi then
                wifiBizActi = false
                pcall(function() NetworkMgr:turnOffWifi() end)
            end
        end
        local function hazirla()
            local o, hata = G.paylasimBaslat({
                yol = yol,
                icerik = s.icerik,
                indirmeAdi = s.indirmeAdi,
                uzanti = s.uzanti,
                bitti = function(neden)
                    oturum = nil
                    wifiKapat()
                    if neden == "indirildi" then
                        UIManager:show(InfoMessage:new{ text = s.indirildi, timeout = 4 })
                    elseif neden == "zaman" then
                        UIManager:show(InfoMessage:new{ text = _("Paylaşım süresi doldu. Yeniden dene."), timeout = 5 })
                    end
                end,
            })
            if not o then
                wifiKapat()
                os.remove(yol)
                local mesaj = hata == "ip" and _("Cihazın ağ adresi alınamadı. Wi‑Fi bağlı mı?")
                    or _("Paylaşım sunucusu başlatılamadı.")
                return UIManager:show(InfoMessage:new{ text = mesaj, timeout = 8 })
            end
            oturum = o
            self:qrEkraniAc({ o.url }, 1, {
                baslik = s.baslik,
                ipucu = s.ipucu,
                kapandi = function() if oturum then oturum.kapat() end end,
            })
        end
        if NetworkMgr:isOnline() or not NetworkMgr.turnOnWifiAndWaitForConnection then
            return hazirla()
        end
        wifiBizActi = true
        local ok = pcall(function() NetworkMgr:turnOnWifiAndWaitForConnection(hazirla) end)
        if not ok then
            wifiBizActi = false
            os.remove(yol)
            UIManager:show(InfoMessage:new{ text = _("Wi‑Fi açılamadı."), timeout = 6 })
        end
    end

    --- QR ekranı: parcalar[i] QR olarak gösterilir. Telefonun kamerası okuyunca metni gösterir;
    --- sunucu ya da ağ gerekmez. Kapat ya da geri tuşu alıntı ekranına döner.
    --- Üretim ağır olabilir: önce bilgi gösterilir, iş bir sonraki çizim turunda yapılır; ekran donmuş görünmez.
    --- opts (isteğe bağlı): baslik, ipucu, kapandi (ekran kapanınca çağrılır).
    function BinKitap:qrEkraniAc(parcalar, i, opts)
        local bilgi = InfoMessage:new{ text = _("QR hazırlanıyor…") }
        UIManager:show(bilgi)
        UIManager:scheduleIn(0.1, function()
            UIManager:close(bilgi)
            self:qrEkraniCiz(parcalar, i, opts)
        end)
    end

    --- Ekran tam yenilenerek (flaş) çizilir: e-kağıtta kısmi yenileme eski QR'ın izini bırakır, QR okunmaz ya da yanlış görünür.
    function BinKitap:qrEkraniCiz(parcalar, i, opts)
        opts = opts or {}
        local bb
        local ok, hata = pcall(function()
            local Blitbuffer = require("ffi/blitbuffer")
            local ButtonTable = require("ui/widget/buttontable")
            local CenterContainer = require("ui/widget/container/centercontainer")
            local Device = require("device")
            local FrameContainer = require("ui/widget/container/framecontainer")
            local Font = require("ui/font")
            local Geom = require("ui/geometry")
            local ImageWidget = require("ui/widget/imagewidget")
            local InputContainer = require("ui/widget/container/inputcontainer")
            local Size = require("ui/size")
            local TextBoxWidget = require("ui/widget/textboxwidget")
            local VerticalGroup = require("ui/widget/verticalgroup")
            local Screen = Device.screen

            local kod = BinKitap.Qr.kodla(parcalar[i])
            if not kod then
                return UIManager:show(InfoMessage:new{ text = _("Bu metin QR'a sığmadı."), timeout = 6 })
            end
            local W, H = Screen:getWidth(), Screen:getHeight()
            local ic = Size.padding.large
            local kenar = math.floor(math.min(W, H) * 0.8)
            local N = kod.boyut + 8                      -- 4 modüllük sessiz alan her yanda
            local px = math.max(1, math.floor(kenar / N))
            local boy = N * px
            bb = Blitbuffer.new(boy, boy, Blitbuffer.TYPE_BB8)
            bb:fill(Blitbuffer.COLOR_WHITE)
            for r = 0, kod.boyut - 1 do
                for c = 0, kod.boyut - 1 do
                    if kod.modul[r * kod.boyut + c + 1] == 1 then
                        bb:paintRect((c + 4) * px, (r + 4) * px, px, px, Blitbuffer.COLOR_BLACK)
                    end
                end
            end

            -- Ekran, düğmeler oluşmadan önce kurulur ki düğmeler doğru ekrana bağlansın.
            local ekran = InputContainer:new{ covers_fullscreen = true, dimen = Geom:new{ x = 0, y = 0, w = W, h = H } }
            local function kapat()
                UIManager:close(ekran)
                if bb and bb.free then bb:free() end
                bb = nil
                UIManager:setDirty("all", "full")
                if opts.kapandi then opts.kapandi() end
            end
            local function gecis(j)
                kapat()
                self:qrEkraniAc(parcalar, j, opts)
            end
            local coklu = #parcalar > 1
            local baslik = opts.baslik or (coklu and T(_("Alıntı QR · %1/%2"), i, #parcalar) or _("Alıntı QR"))
            local ipucu = opts.ipucu or _("Telefonun kamerasıyla okut. Kamera metni gösterir; kopyalayıp kullanabilirsin.")
            if coklu then ipucu = ipucu .. "\n" .. _("Parçaları sırayla okut.") end

            local satirlar = {}
            if coklu then
                local gezi = {}
                if i > 1 then gezi[#gezi + 1] = { text = _("◀ Önceki"), callback = function() gecis(i - 1) end } end
                if i < #parcalar then gezi[#gezi + 1] = { text = _("Sonraki ▶"), callback = function() gecis(i + 1) end } end
                satirlar[#satirlar + 1] = gezi
            end
            satirlar[#satirlar + 1] = { { text = _("Kapat"), callback = kapat } }

            local grup = VerticalGroup:new{
                align = "center",
                TextBoxWidget:new{ text = baslik, face = Font:getFace("cfont", 18), width = W - 2 * ic, alignment = "center" },
                CenterContainer:new{
                    dimen = Geom:new{ w = W - 2 * ic, h = boy },
                    -- Bitmap'in sahibi bu ekran: kapanınca kapat() serbest bırakır, ImageWidget ikinci kez bırakmaz.
                    ImageWidget:new{ image = bb, width = boy, height = boy, scale_factor = 0, image_disposable = false },
                },
                TextBoxWidget:new{ text = ipucu, face = Font:getFace("cfont", 14), width = W - 2 * ic, alignment = "center" },
                ButtonTable:new{ width = W - 2 * ic, buttons = satirlar, zero_sep = true, show_parent = ekran },
            }

            ekran[1] = FrameContainer:new{
                width = W, height = H, background = Blitbuffer.COLOR_WHITE, bordersize = 0, padding = ic, grup,
            }
            function ekran:onClose()
                kapat()
                return true
            end
            if Device:hasKeys() and Device.input and Device.input.group then
                ekran.key_events = { Close = { { Device.input.group.Back } } }
            end
            UIManager:show(ekran, "full")
        end)
        if not ok then
            UIManager:show(InfoMessage:new{ text = T(_("QR gösterilemedi: %1"), tostring(hata)), timeout = 8 })
        end
    end

    --- Ekran görünümü ayarları: menüde onay kutusu ve seçenek satırları.
    function BinKitap:alintiGorunumMenusu()
        local function gorunumDegistir(fn)
            local d = depoAl()
            local g = gorunumAl(d)
            fn(g)
            d.gorunum = g
            depoYaz(d)
        end
        local function secim(anahtar, deger, metin)
            return {
                text = metin,
                keep_menu_open = true,
                checked_func = function() return gorunumAl(depoAl())[anahtar] == deger end,
                callback = function() gorunumDegistir(function(g) g[anahtar] = deger end) end,
            }
        end
        local function onay(anahtar, metin)
            return {
                text = metin,
                keep_menu_open = true,
                checked_func = function() return gorunumAl(depoAl()).bilgi[anahtar] end,
                callback = function() gorunumDegistir(function(g) g.bilgi[anahtar] = not g.bilgi[anahtar] end) end,
            }
        end
        return {
            secim("metin", "tam", _("Alıntının tamamı")),
            secim("metin", "bas", _("Sadece başı (devamı düğmeyle)")),
            onay("kitap", _("Kitap adını göster")),
            onay("sayfa", _("Sayfayı göster")),
            onay("tarih", _("Tarihi göster")),
            secim("baslik", "ust", _("Bilgi satırı metnin üstünde")),
            secim("baslik", "alt", _("Bilgi satırı metnin altında")),
            secim("paylasim", "metin", _("Paylaşım: metin (QR)")),
            secim("paylasim", "gorsel", _("Paylaşım: görsel")),
            secim("paylasim", "sor", _("Paylaşım: her seferinde sor")),
        }
    end

    --- Alıntıları kitap kitap metin dosyası olarak yazar. Klasör: ana klasördeki binkitap-alintilar.
    function BinKitap:alintilariDisaAktar()
        local d = depoAl()
        local gruplar, sirali = {}, {}
        for _kimlik, q in pairs(d.alintilar) do
            local k = q.kitap_id or ""
            if not gruplar[k] then
                gruplar[k] = { kitap_id = k, adi = kitapAdi(d, k), alintilar = {} }
                sirali[#sirali + 1] = gruplar[k]
            end
            table.insert(gruplar[k].alintilar, q)
        end
        if #sirali == 0 then
            return UIManager:show(InfoMessage:new{ text = _("Dışa aktarılacak kayıt yok. Önce \"Alıntılarımı kaydet\"e dokun."), timeout = 6 })
        end
        local kok = (G_reader_settings and G_reader_settings:readSetting("home_dir")) or "/tmp"
        local klasor = kok .. "/binkitap-alintilar"
        if okLfs and lfs and lfs.attributes and lfs.attributes(klasor, "mode") ~= "directory" then
            pcall(lfs.mkdir, klasor)
        end
        local kullanilan, yazilan, hatalar = {}, 0, 0
        table.sort(sirali, function(a, b) return a.adi:lower() < b.adi:lower() end)
        for _i, g in ipairs(sirali) do
            table.sort(g.alintilar, idSirala)
            local ad = dosyaAdi(g.adi)
            if kullanilan[ad:lower()] then ad = ad .. " " .. g.kitap_id end
            kullanilan[ad:lower()] = true
            local satirlar = { g.adi, T(_("%1 alıntı · 1000Kitap"), #g.alintilar), "" }
            for n, q in ipairs(g.alintilar) do
                local bilgi = {}
                if q.kitap_sayfasi and q.kitap_sayfasi ~= "" then bilgi[#bilgi + 1] = T(_("s. %1"), q.kitap_sayfasi) end
                local tarih = zamanMetni(q.zaman)
                if tarih then bilgi[#bilgi + 1] = tarih end
                satirlar[#satirlar + 1] = n .. ". “" .. tostring(q.soz or "") .. "”"
                if #bilgi > 0 then satirlar[#satirlar + 1] = "   " .. table.concat(bilgi, " · ") end
                satirlar[#satirlar + 1] = ""
            end
            local f = io.open(klasor .. "/" .. ad .. ".txt", "w")
            if f then
                f:write(table.concat(satirlar, "\n"))
                f:close()
                yazilan = yazilan + 1
            else
                hatalar = hatalar + 1
            end
        end
        local sonuc = T(_("%1 kitap dışa aktarıldı.\nKlasör: %2"), yazilan, klasor)
        if hatalar > 0 then sonuc = sonuc .. "\n" .. T(_("%1 dosya yazılamadı."), hatalar) end
        UIManager:show(InfoMessage:new{ text = sonuc, timeout = 12 })
    end

    --- Favori alıntılar: yalnızca bu cihazdaki favoriler, kitap adıyla.
    function BinKitap:favoriAlintilar()
        self:alintiListesi(_("Favori alıntılar"), favoriAlintilarI, true)
    end
end
