--[[
1000Kitap eklentisi: alıntılarımı kaydetme, kitap kitap bakma, favoriler ve alıntı ekranı.

- "Alıntılarımı kaydet": profildeki alıntılar okunur (Durdur ile durdurulabilir) ve cihazda
  adı henüz olmayan kitapların adları çekilir. Sonuç bu cihazda saklanır. Okuma yarıda kalırsa
  ya da hata olursa önceki kayıt olduğu gibi kalır.
- Kayıtlara internet olmadan bakılır: kitap listesi, bir kitabın alıntıları, favoriler.
- Favoriler yalnızca bu cihazda tutulur; 1000Kitap hesabına hiçbir şey yazılmaz.
- Her alıntı ayrı bir ekranda açılır; orada favoriye eklenir ya da çıkarılır.
- Veriler ayar dosyasında (binkitap_alintilarim.lua) durur. Oturum kodu burada tutulmaz.
]]

local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local Menu = require("ui/widget/menu")
local NetworkMgr = require("ui/network/manager")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local T = require("ffi/util").template

local ayar_nesne

--- Ayar dosyası: alintilar (kimlik → kayıt), kitap_adlari (kitap_id → ad), favoriler (kimlik → true).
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
        kaydedildi = a:readSetting("kaydedildi"),
    }
end

local function depoYaz(d)
    local a = ayar()
    a:saveSetting("alintilar", d.alintilar)
    a:saveSetting("kitap_adlari", d.kitap_adlari)
    a:saveSetting("favoriler", d.favoriler)
    a:saveSetting("kaydedildi", d.kaydedildi)
    a:flush()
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

local function favoriAlintilarI(d)
    local liste = {}
    for kimlik in pairs(d.favoriler) do
        if d.alintilar[kimlik] then liste[#liste + 1] = d.alintilar[kimlik] end
    end
    return liste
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
        local favori = {}
        for kimlik in pairs(depoAl().favoriler) do
            if kayit[kimlik] then favori[kimlik] = true end
        end
        depoYaz({ alintilar = kayit, kitap_adlari = temiz, favoriler = favori, kaydedildi = os.time() })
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
                self:alintiListesi(item.text, function(dd) return kitapinAlintilari(dd, item.kitap_id) end, false)
                return true
            end,
            close_callback = function() UIManager:close(menu) end,
        }
        UIManager:show(menu)
    end

    --- Alıntı listesi. secici(depo) kayıtları döndürür; kitapGoster: her satırda kitap adı yazılsın mı.
    function BinKitap:alintiListesi(baslik, secici, kitapGoster)
        local menu
        local function ogeler()
            local d = depoAl()
            local liste = secici(d)
            table.sort(liste, idSirala)
            local items = {}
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
                self:alintiGoster(item.kayit, function()
                    if menu then menu:switchItemTable(baslik, (ogeler())) end
                end)
                return true
            end,
            close_callback = function() UIManager:close(menu) end,
        }
        UIManager:show(menu)
    end

    --- Tek alıntı, ayrı ekranda. Favoriye eklenir ya da çıkarılır. kapandi: ekran kapanınca çağrılır.
    function BinKitap:alintiGoster(q, kapandi)
        local d = depoAl()
        local kitap = kitapAdi(d, q.kitap_id)
        local bilgi = {}
        if q.kitap_sayfasi and q.kitap_sayfasi ~= "" then bilgi[#bilgi + 1] = T(_("s. %1"), q.kitap_sayfasi) end
        local tarih = zamanMetni(q.zaman)
        if tarih then bilgi[#bilgi + 1] = tarih end
        local metin = q.soz .. "\n\n— " .. kitap .. (#bilgi > 0 and ("\n" .. table.concat(bilgi, " · ")) or "")
        local favori = d.favoriler[q.id] and true or false
        local ekran
        local function kapat()
            if ekran then UIManager:close(ekran); ekran = nil end
            if kapandi then kapandi() end
        end
        ekran = TextViewer:new{
            title = kitap,
            text = metin,
            buttons_table = {{
                {
                    text = favori and _("★ Favoriden çıkar") or _("☆ Favoriye ekle"),
                    callback = function()
                        local dd = depoAl()
                        if dd.favoriler[q.id] then dd.favoriler[q.id] = nil else dd.favoriler[q.id] = true end
                        depoYaz(dd)
                        kapat()
                    end,
                },
                { text = _("Kapat"), callback = kapat },
            }},
            close_callback = kapandi,
        }
        UIManager:show(ekran)
    end

    --- Favori alıntılar: yalnızca bu cihazdaki favoriler, kitap adıyla.
    function BinKitap:favoriAlintilar()
        self:alintiListesi(_("Favori alıntılar"), favoriAlintilarI, true)
    end
end
