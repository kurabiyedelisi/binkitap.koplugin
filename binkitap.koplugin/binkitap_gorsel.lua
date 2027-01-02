-- 1000Kitap eklentisi: alıntıyı ve okuma durumunu estetik bir PNG kartı olarak üretir; telefona geçici bir bağlantıyla verir.
-- QR yalnızca bağlantıyı taşır (kısa); görsel cihazdan telefona aynı Wi-Fi üzerinden iner.
-- Sunucu tek bir rastgele adreste tek dosyayı sunar; indirilince ya da süre dolunca kapanır ve dosya silinir.
local _ = require("gettext")
local T = require("ffi/util").template
local G = {}

G.GENISLIK = 1080
G.YUKSEKLIK = 1350
G.KENAR = 110
G.PORTLAR = { 8765, 8766, 8767, 8768, 8769 }
G.SURE = 120          -- saniye; kimse indirmezse bağlantı bu süreden sonra kapanır
G.SOZ_EN_FAZLA = 1500 -- bayt; bundan uzun alıntı önce kısaltılır (sonra yazı küçülür, sığmazsa sona "…" konur)
G.METIN_YUKSEKLIGI = 740
G.METIN_YUKSEKLIGI_KAPAKLI = 620 -- kapak varken alıntı alanı; kapak ve kaynak satırı altta yer alır
G.KAPAK_KUTU = { genislik = 160, yukseklik = 240 } -- kapak bu kutuya sığacak şekilde küçülür (oran korunur)
G.BASLIK_YUKSEKLIGI = 560 -- okuma kartında kitap ya da seri adının en çok kaplayacağı yükseklik
G.BOYLAR = { 54, 46, 40, 34, 30 } -- ana metin için denenen yazı boyutları, büyükten küçüğe
G.GITHUB_ADRESI = "github.com/kurabiyedelisi/binkitap.koplugin"

--- Rastgele onaltılık dizi (adres için). /dev/urandom yoksa matematiksel rastgeleye düşer.
local function rastgele(bayt)
    local f = io.open("/dev/urandom", "rb")
    local veri = f and f:read(bayt) or ""
    if f then f:close() end
    local t = {}
    for i = 1, bayt do
        t[i] = string.format("%02x", veri:byte(i) or math.random(0, 255))
    end
    return table.concat(t)
end

--- UTF-8 karakter sınırında kırpar; kırpılırsa sona "…" ekler.
local function utf8Kes(s, n)
    if #s <= n then return s end
    local k = n
    while k > 0 do
        local b = s:byte(k + 1) or 0
        if b < 0x80 or b >= 0xC0 then break end
        k = k - 1
    end
    return s:sub(1, k) .. "…"
end

--- Satır aralığı: yazı boyunun yaklaşık 1.4 katı.
local function satirAraligi(boy)
    return math.floor(boy * 1.4 + 0.5)
end

--- Metnin piksel genişliği (tek satır, sarmalama yok).
local function genislikOlc(yuz, metin)
    local RenderText = require("ui/rendertext")
    return RenderText:sizeUtf8Text(0, 100000, yuz, metin, true).x
end

--- UTF-8 metni karakter listesine böler.
local function karakterler(s)
    local liste = {}
    for ch in s:gmatch("[\1-\127\194-\244][\128-\191]*") do liste[#liste + 1] = ch end
    return liste
end

--- Metni genişliğe göre satırlara böler; tek kelime sığmazsa karakter karakter böler.
local function sarmala(metin, yuz, genislik)
    local satirlar, satir = {}, ""
    for kelime in metin:gmatch("%S+") do
        local aday = satir == "" and kelime or (satir .. " " .. kelime)
        if genislikOlc(yuz, aday) <= genislik then
            satir = aday
        else
            if satir ~= "" then
                satirlar[#satirlar + 1] = satir
                satir = ""
            end
            if genislikOlc(yuz, kelime) <= genislik then
                satir = kelime
            else
                local parca = ""
                for _i, ch in ipairs(karakterler(kelime)) do
                    if parca ~= "" and genislikOlc(yuz, parca .. ch) > genislik then
                        satirlar[#satirlar + 1] = parca
                        parca = ch
                    else
                        parca = parca .. ch
                    end
                end
                satir = parca
            end
        end
    end
    if satir ~= "" then satirlar[#satirlar + 1] = satir end
    return satirlar
end

--- Satırın sonunu, "…" ile birlikte genişliğe sığacak kadar keser.
local function sonaNokta(satir, yuz, genislik)
    local ch = karakterler(satir)
    while #ch > 0 and genislikOlc(yuz, (table.concat(ch):gsub("%s+$", "")) .. "…") > genislik do
        table.remove(ch)
    end
    return (table.concat(ch):gsub("%s+$", "")) .. "…"
end

--- Tek satırlık metin: sığmazsa sonundan kesilir.
local function tekSatir(metin, yuz, genislik)
    if genislikOlc(yuz, metin) <= genislik then return metin end
    return sonaNokta(metin, yuz, genislik)
end

--- Kartın üzerine tek satır yazı çizer (kart zemini önceden doldurulmuş olmalı).
local function yazi(bb, metin, boy, x, y, renk)
    local TextWidget = require("ui/widget/textwidget")
    local Font = require("ui/font")
    local w = TextWidget:new{ text = metin, face = Font:getFace("cfont", boy), fgcolor = renk }
    w:paintTo(bb, x, y)
    if w.free then w:free() end
end

--- Metni, alana sığacak en büyük yazı boyuyla satırlara böler; en küçükte de sığmazsa son satırı "…" ile keser.
--- Dönüş: {boy, yuz, aralik, satirlar, kirpildi}
local function yerlestir(metin, genislik, yukseklik)
    local Font = require("ui/font")
    local boy, yuz, satirlar
    for _, aday in ipairs(G.BOYLAR) do
        boy = aday
        yuz = Font:getFace("cfont", aday)
        satirlar = sarmala(metin, yuz, genislik)
        if #satirlar * satirAraligi(aday) <= yukseklik then break end
    end
    local aralik = satirAraligi(boy)
    local azami = math.floor(yukseklik / aralik)
    local kirpildi = false
    if #satirlar > azami then
        kirpildi = true
        local kesik = {}
        for i = 1, azami do kesik[i] = satirlar[i] end
        kesik[azami] = sonaNokta(kesik[azami], yuz, genislik)
        satirlar = kesik
    end
    return { boy = boy, yuz = yuz, aralik = aralik, satirlar = satirlar, kirpildi = kirpildi }
end

--- Satırları çizer; ortala açıksa her satır genişlik içinde ortalanır.
local function satirlariCiz(bb, yer, x0, y0, genislik, ortala, renk)
    for i, satir in ipairs(yer.satirlar) do
        local x = x0
        if ortala then x = x0 + math.floor((genislik - genislikOlc(yer.yuz, satir)) / 2) end
        yazi(bb, satir, yer.boy, x, y0 + (i - 1) * yer.aralik, renk)
    end
end

--- Tek satırlık yardımcı metin (kaynak, yazar, seri); ortala açıksa ortalanır.
local function tekSatirCiz(bb, metin, boy, x0, y, genislik, ortala, renk)
    local Font = require("ui/font")
    local yuz = Font:getFace("cfont", boy)
    local satir = tekSatir(metin, yuz, genislik)
    local x = x0
    if ortala then x = x0 + math.floor((genislik - genislikOlc(yuz, satir)) / 2) end
    yazi(bb, satir, boy, x, y, renk)
end

--- Kapak görselini yükler: {file = yol} ya da {bb = bitmap}. Yüklenemezse ya da boyutu yoksa nil.
--- Dönüş: widget (getSize ve paintTo ile), nil ise kapaksız çizilir.
local function kapakYukle(kapak)
    if type(kapak) ~= "table" then return nil end
    local ok, ImageWidget = pcall(require, "ui/widget/imagewidget")
    if not ok or type(ImageWidget) ~= "table" then return nil end
    local ayar = { width = G.KAPAK_KUTU.genislik, height = G.KAPAK_KUTU.yukseklik, scale_factor = 0 }
    if kapak.bb then
        ayar.image = kapak.bb
        ayar.image_disposable = false
    elseif kapak.file then
        ayar.file = kapak.file
        ayar.file_do_cache = false
    else
        return nil
    end
    local ok2, w = pcall(function() return ImageWidget:new(ayar) end)
    if not ok2 or not w then return nil end
    local ok3, boyut = pcall(function() return w:getSize() end)
    if not ok3 or type(boyut) ~= "table" or not boyut.w or not boyut.h or boyut.w <= 0 or boyut.h <= 0 then
        if w.free then pcall(w.free, w) end
        return nil
    end
    return w
end

--- Alt bilgi: tarih sol altta, isteğe bağlı 1000Kitap filigranı sağ altta.
local function altBilgi(bb, p, W, H, kenar, soluk)
    local Font = require("ui/font")
    if p.tarih and p.tarih ~= "" then
        yazi(bb, tostring(p.tarih), 26, kenar, H - kenar - 30, soluk)
    end
    if p.filigran then
        local filigran = "1000Kitap"
        local x = W - kenar - genislikOlc(Font:getFace("cfont", 26), filigran)
        yazi(bb, filigran, 26, x, H - kenar - 30, soluk)
    end
    -- İsteğe bağlı küçük satır: eklentinin GitHub adresi, en altta ortalı.
    if p.github then
        local adres = G.GITHUB_ADRESI
        local x = math.floor((W - genislikOlc(Font:getFace("cfont", 22), adres)) / 2)
        yazi(bb, adres, 22, x, H - kenar + 10, soluk)
    end
end

--- Hazırlanan kartı PNG olarak önbelleğe yazar. Dönüş: yol ya da nil, hata metni.
local function pngYaz(bb)
    local DataStorage = require("datastorage")
    local yol = DataStorage:getDataDir() .. "/cache/binkitap-" .. rastgele(8) .. ".png"
    local ok, hata = pcall(bb.writePNG, bb, yol)
    if bb.free then bb:free() end
    if not ok then return nil, tostring(hata) end
    return yol
end

--- Renk çifti: koyu ya da açık arka plana göre zemin, ana yazı ve soluk yazı.
local function renkler(koyu)
    local Blitbuffer = require("ffi/blitbuffer")
    if koyu then
        return Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_DARK_GRAY
    end
    return Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_DARK_GRAY
end

--- Kapağı sol tarafa koyar; kaynak satırı kapağın sağında, kapağın üst hizasından başlayarak sarılır.
local function kapakliKaynak(bb, kapak, kaynak, kenar, y, genislik, ortala, renk)
    local Font = require("ui/font")
    local boyut = kapak:getSize()
    local kw, kh = boyut.w, boyut.h
    kapak:paintTo(bb, kenar, y)
    if kaynak == "" then return end
    local aralik = satirAraligi(34)
    local metinGen = genislik - kw - 40
    local yuz = Font:getFace("cfont", 34)
    local satirlar = sarmala(kaynak, yuz, metinGen)
    local azami = math.max(1, math.floor(kh / aralik))
    if #satirlar > azami then
        for i = azami + 1, #satirlar do satirlar[i] = nil end
        satirlar[azami] = sonaNokta(satirlar[azami], yuz, metinGen)
    end
    satirlariCiz(bb, { boy = 34, yuz = yuz, aralik = aralik, satirlar = satirlar }, kenar + kw + 40, y, metinGen, ortala, renk)
end

--- Alıntı kartını PNG olarak önbelleğe yazar.
--- p: soz, kitap, yazar (isteğe bağlı), sayfa, tarih, koyu, hizalama ("sol" ya da "orta"), filigran, github,
---    kapak (isteğe bağlı: {file = yol} ya da {bb = bitmap}).
--- Dönüş: dosya yolu, nil, kirpildi (alıntı kısaltıldıysa), kapakYok (kapak istendi ama çizilemedi) ya da nil, hata metni.
function G.kartYaz(p)
    local Blitbuffer = require("ffi/blitbuffer")
    local W, H, kenar = G.GENISLIK, G.YUKSEKLIK, G.KENAR
    local zemin, ana, soluk = renkler(p.koyu and true or false)
    local genislik = W - 2 * kenar
    local ortala = p.hizalama == "orta"

    local kapak = kapakYukle(p.kapak)
    local kapakli = kapak ~= nil
    local kapakYok = p.kapak ~= nil and not kapakli

    local metin = (tostring(p.soz or ""):gsub("%s+", " "))
    local kirpildi = false
    if #metin > G.SOZ_EN_FAZLA then
        metin = utf8Kes(metin, G.SOZ_EN_FAZLA)
        kirpildi = true
    end
    local yer = yerlestir(metin, genislik, kapakli and G.METIN_YUKSEKLIGI_KAPAKLI or G.METIN_YUKSEKLIGI)
    if yer.kirpildi then kirpildi = true end

    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:fill(zemin)
    yazi(bb, "“", 150, kenar, kenar - 30, soluk)
    local ust = kenar + 120
    satirlariCiz(bb, yer, kenar, ust, genislik, ortala, ana)
    local cizgiY = ust + #yer.satirlar * yer.aralik + 50
    bb:paintRect(kenar, cizgiY, 120, 4, soluk)

    -- Kaynak satırı: "Kitap — Yazar, s. N"
    local kaynak = tostring(p.kitap or "")
    if p.yazar and p.yazar ~= "" then
        kaynak = (kaynak ~= "" and (kaynak .. " — ") or "") .. tostring(p.yazar)
    end
    if p.sayfa and p.sayfa ~= "" then
        kaynak = (kaynak ~= "" and (kaynak .. ", ") or "") .. "s. " .. tostring(p.sayfa)
    end
    if kapakli then
        local ok = pcall(kapakliKaynak, bb, kapak, kaynak, kenar, cizgiY + 40, genislik, ortala, ana)
        if kapak.free then pcall(kapak.free, kapak) end
        if not ok then
            -- Kapak çizimi beklenmedik biçimde düşerse kart kapaksız, en baştan üretilir.
            if bb.free then bb:free() end
            local kapaksiz = {}
            for anahtar, deger in pairs(p) do kapaksiz[anahtar] = deger end
            kapaksiz.kapak = nil
            local yol, hata, kirpildi2 = G.kartYaz(kapaksiz)
            return yol, hata, kirpildi2, true
        end
    elseif kaynak ~= "" then
        tekSatirCiz(bb, kaynak, 34, kenar, cizgiY + 40, genislik, ortala, ana)
    end
    altBilgi(bb, p, W, H, kenar, soluk)

    local yol, hata = pngYaz(bb)
    if not yol then return nil, hata end
    return yol, nil, kirpildi, kapakYok
end

--- Okuma durumu kartı: etiket, başlık (kitap ya da seri), yazar, ilerleme çubuğu ve isteğe bağlı seri satırı.
--- p: etiket, baslik, yazar, yuzde (0-100), seri (metin), tarih, koyu, hizalama, filigran.
--- Dönüş: dosya yolu, nil, kirpildi (başlık kısaltıldıysa) ya da nil, hata metni.
function G.durumKartiYaz(p)
    local Blitbuffer = require("ffi/blitbuffer")
    local Font = require("ui/font")
    local W, H, kenar = G.GENISLIK, G.YUKSEKLIK, G.KENAR
    local zemin, ana, soluk = renkler(p.koyu and true or false)
    local genislik = W - 2 * kenar
    local ortala = p.hizalama == "orta"

    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:fill(zemin)
    yazi(bb, tostring(p.etiket or ""), 30, kenar, kenar, soluk)

    local baslik = (tostring(p.baslik or ""):gsub("%s+", " "))
    local yer = yerlestir(baslik, genislik, G.BASLIK_YUKSEKLIGI)
    local y = kenar + 80
    satirlariCiz(bb, yer, kenar, y, genislik, ortala, ana)
    y = y + #yer.satirlar * yer.aralik + 40

    local yazar = tostring(p.yazar or "")
    if yazar ~= "" then
        tekSatirCiz(bb, yazar, 34, kenar, y, genislik, ortala, ana)
        y = y + satirAraligi(34) + 50
    end

    if p.yuzde then
        local yuzde = math.max(0, math.min(100, math.floor(tonumber(p.yuzde) + 0.5)))
        bb:paintRect(kenar, y, genislik, 16, Blitbuffer.COLOR_LIGHT_GRAY)
        bb:paintRect(kenar, y, math.floor(genislik * yuzde / 100), 16, ana)
        y = y + 16 + 30
        tekSatirCiz(bb, T(_("%1 okundu"), tostring(yuzde) .. "%"), 34, kenar, y, genislik, ortala, ana)
        y = y + satirAraligi(34) + 50
    end

    local seri = tostring(p.seri or "")
    if seri ~= "" then
        tekSatirCiz(bb, seri, 34, kenar, y, genislik, ortala, soluk)
    end
    altBilgi(bb, p, W, H, kenar, soluk)

    local yol, hata = pngYaz(bb)
    if not yol then return nil, hata end
    return yol, nil, yer.kirpildi
end

--- Cihazın yerel IP adresi. UDP soketi dış adrese "bağlanır" ama paket göndermez; yalnızca yerel adres okunur.
function G.cihazIp()
    local ok, socket = pcall(require, "socket")
    if not ok or not socket or not socket.udp then return nil end
    local udp = socket.udp()
    if not udp then return nil end
    local ip
    if udp:setpeername("8.8.8.8", 80) then
        ip = udp:getsockname()
    end
    udp:close()
    if ip and ip ~= "0.0.0.0" then return ip end
    return nil
end

--- Yanıtı tamamen gönderir; büyük dosyalarda kısmi gönderimi tamamlar.
local function tamGonder(client, veri)
    local gonderilen = 0
    while gonderilen < #veri do
        local n, _, son = client:send(veri, gonderilen + 1)
        if n then
            gonderilen = n
        elseif son and son > gonderilen then
            gonderilen = son
        else
            break
        end
    end
    client:close()
end

--- Önbellekte rastgele adlı geçici dosya yolu (görsel ya da PDF için uzantıyla).
function G.gecici(uzanti)
    local DataStorage = require("datastorage")
    return DataStorage:getDataDir() .. "/cache/binkitap-" .. rastgele(8) .. uzanti
end

--- Geçici paylaşım sunucusu. p: yol; isteğe bağlı icerik (MIME), indirmeAdi, uzanti (PNG varsayılan); bitti(neden) geri çağrısı.
--- neden: "indirildi", "kapatildi" ya da "zaman". Dönüş: {url, kapat} ya da nil, hata kodu.
function G.paylasimBaslat(p)
    local UIManager = require("ui/uimanager")
    local ip = G.cihazIp()
    if not ip then return nil, "ip" end
    local ok, ServerClass = pcall(require, "ui/message/simpletcpserver")
    if not ok or not ServerClass then return nil, "sunucu" end

    local uzanti = p.uzanti or ".png"
    local icerik = p.icerik or "image/png"
    local indirmeAdi = p.indirmeAdi or "alinti.png"
    local adres = rastgele(12) .. uzanti
    local bitti = false
    local srv, mq, port
    local zamanAsimi

    local function kapat(neden)
        if bitti then return end
        bitti = true
        UIManager:unschedule(zamanAsimi)
        os.remove(p.yol)
        -- Sunucuyu kendi istek geri çağrısının dışında durdururuz.
        UIManager:nextTick(function()
            if srv then pcall(function() srv:stop() end) end
            if mq then UIManager:removeZMQ(mq) end
        end)
        if p.bitti then p.bitti(neden) end
    end

    local function istek(data, client)
        local satir = data:match("^([^\r\n]*)") or ""
        local _, yolIstek = satir:match("^(%S+)%s+(%S+)")
        if not bitti and yolIstek == "/" .. adres then
            local f = io.open(p.yol, "rb")
            local govde = f and f:read("*a")
            if f then f:close() end
            if govde and #govde > 0 then
                tamGonder(client, "HTTP/1.0 200 OK\r\nContent-Type: " .. icerik .. "\r\n"
                    .. "Content-Length: " .. #govde .. "\r\n"
                    .. "Content-Disposition: attachment; filename=\"" .. indirmeAdi .. "\"\r\n"
                    .. "Connection: close\r\n\r\n" .. govde)
                return kapat("indirildi")
            end
        end
        tamGonder(client, "HTTP/1.0 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
    end

    for _, aday in ipairs(G.PORTLAR) do
        local s = ServerClass:new{ host = "*", port = aday, receiveCallback = istek }
        if s:start() then
            srv, port = s, aday
            mq = UIManager:insertZMQ(s)
            break
        end
    end
    if not srv then return nil, "port" end

    zamanAsimi = function() kapat("zaman") end
    UIManager:scheduleIn(G.SURE, zamanAsimi)
    return {
        url = "http://" .. ip .. ":" .. port .. "/" .. adres,
        kapat = function() kapat("kapatildi") end,
    }
end

return G
