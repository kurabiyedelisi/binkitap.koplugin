-- 1000Kitap eklentisi: alıntıyı estetik bir PNG kartı olarak üretir ve telefona geçici bir bağlantıyla verir.
-- QR yalnızca bağlantıyı taşır (kısa); görsel cihazdan telefona aynı Wi-Fi üzerinden iner.
-- Sunucu tek bir rastgele adreste tek dosyayı sunar; indirilince ya da süre dolunca kapanır ve dosya silinir.
local G = {}

G.GENISLIK = 1080
G.YUKSEKLIK = 1350
G.KENAR = 110
G.PORTLAR = { 8765, 8766, 8767, 8768, 8769 }
G.SURE = 120          -- saniye; kimse indirmezse bağlantı bu süreden sonra kapanır
G.SOZ_EN_FAZLA = 700  -- bayt; kart sığsın diye bundan uzun alıntı kısaltılır
G.METIN_YUKSEKLIGI = 740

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

local function metinKutusu(metin, yazi, genislik, renk, zemin)
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local Font = require("ui/font")
    return TextBoxWidget:new{
        text = metin,
        face = Font:getFace("cfont", yazi),
        width = genislik,
        alignment = "left",
        fgcolor = renk,
        bgcolor = zemin,
    }
end

local function yukseklik(kutu)
    local boyut = kutu.getSize and kutu:getSize()
    return boyut and boyut.h or 0
end

--- Alıntı kartını PNG olarak önbelleğe yazar. p: soz, kitap, sayfa, tarih, koyu.
--- Dönüş: dosya yolu ya da nil, hata metni.
function G.kartYaz(p)
    local Blitbuffer = require("ffi/blitbuffer")
    local DataStorage = require("datastorage")
    local W, H, kenar = G.GENISLIK, G.YUKSEKLIK, G.KENAR
    local koyu = p.koyu and true or false
    local zemin = koyu and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE
    local ana = koyu and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
    local soluk = Blitbuffer.COLOR_DARK_GRAY
    local genislik = W - 2 * kenar
    local soz = utf8Kes(tostring(p.soz or ""), G.SOZ_EN_FAZLA)

    -- Metin, alana sığan en büyük yazı boyutuyla seçilir.
    local secilen
    for _, boy in ipairs({ 54, 46, 40, 34, 30 }) do
        local kutu = metinKutusu(soz, boy, genislik, ana, zemin)
        local h = yukseklik(kutu)
        secilen = { kutu = kutu, h = h }
        if h <= G.METIN_YUKSEKLIGI or boy == 30 then break end
        if kutu.free then kutu:free() end
    end

    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:fill(zemin)
    local tirnak = metinKutusu("“", 150, genislik, soluk, zemin)
    tirnak:paintTo(bb, kenar, kenar - 30)
    local ust = kenar + 120
    secilen.kutu:paintTo(bb, kenar, ust)
    local cizgiY = ust + secilen.h + 50
    bb:paintRect(kenar, cizgiY, 120, 4, soluk)

    local kaynak = tostring(p.kitap or "")
    if p.sayfa and p.sayfa ~= "" then kaynak = kaynak .. ", s. " .. tostring(p.sayfa) end
    if kaynak ~= "" then
        metinKutusu(kaynak, 34, genislik, ana, zemin):paintTo(bb, kenar, cizgiY + 40)
    end
    if p.tarih and p.tarih ~= "" then
        metinKutusu(tostring(p.tarih), 26, genislik, soluk, zemin):paintTo(bb, kenar, H - kenar - 30)
    end

    local yol = DataStorage:getDataDir() .. "/cache/binkitap-" .. rastgele(8) .. ".png"
    local ok, hata = pcall(bb.writePNG, bb, yol)
    if bb.free then bb:free() end
    if not ok then return nil, tostring(hata) end
    return yol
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
