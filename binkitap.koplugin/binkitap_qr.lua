-- QR kodu üretici: bayt kipi, UTF-8 (ECI 26), düzeltme seviyesi M, sürüm 1–10.
-- Saf Lua; bit işlemi kütüphanesi gerekmez. KOReader'ın LuaJIT'i ve test ortamındaki Lua 5.3 aynı kodu çalıştırır.
--
-- Qr.kodla(metin)   → { boyut = N, surum = v, modul = {0|1, ...} } ya da nil (metin sığmıyor).
--                     modul[satir * N + sutun + 1] satır-major, 0 ayrıklı açık, 1 koyu modül.
-- Qr.parcala(metin) → metni QR'a sığacak parçalara böler (kelime sınırında, UTF-8 bozulmadan).

local Qr = {}

-- Parça başına en fazla bayt. Sürüm 10-M'de 212 bayta kadar sığar.
Qr.PARCA_BAYT = 200

-- Sürüm başına (seviye M): veri kod sözcüğü sayısı, blok tablosu {blok_sayisi, veri/blok, ec/blok}, hizalama merkezleri.
local SURUMLER = {
    [1]  = { veri = 16,  bloklar = { { 1, 16, 10 } },                 hiz = {} },
    [2]  = { veri = 28,  bloklar = { { 1, 28, 16 } },                 hiz = { 6, 18 } },
    [3]  = { veri = 44,  bloklar = { { 1, 44, 26 } },                 hiz = { 6, 22 } },
    [4]  = { veri = 64,  bloklar = { { 2, 32, 18 } },                 hiz = { 6, 26 } },
    [5]  = { veri = 86,  bloklar = { { 2, 43, 24 } },                 hiz = { 6, 30 } },
    [6]  = { veri = 108, bloklar = { { 4, 27, 16 } },                 hiz = { 6, 34 } },
    [7]  = { veri = 124, bloklar = { { 4, 31, 18 } },                 hiz = { 6, 22, 38 } },
    [8]  = { veri = 154, bloklar = { { 2, 38, 22 }, { 2, 39, 22 } },  hiz = { 6, 24, 42 } },
    [9]  = { veri = 182, bloklar = { { 3, 36, 22 }, { 2, 37, 22 } },  hiz = { 6, 26, 46 } },
    [10] = { veri = 216, bloklar = { { 4, 43, 26 }, { 1, 44, 26 } },  hiz = { 6, 28, 50 } },
}

-- Bulucu örüntüsü kontrolleri (1 = koyu) ve maske işlevleri (satır, sütun 0 tabanlı).
local P1 = { 1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0 }
local P2 = { 0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1 }
local MASKE = {
    function(r, c) return (r + c) % 2 == 0 end,
    function(r, c) return r % 2 == 0 end,
    function(r, c) return c % 3 == 0 end,
    function(r, c) return (r + c) % 3 == 0 end,
    function(r, c) return (math.floor(r / 2) + math.floor(c / 3)) % 2 == 0 end,
    function(r, c) return (r * c) % 2 + (r * c) % 3 == 0 end,
    function(r, c) return ((r * c) % 2 + (r * c) % 3) % 2 == 0 end,
    function(r, c) return ((r + c) % 2 + (r * c) % 3) % 2 == 0 end,
}

-- İkili xor (tamsayılar için). Bit kütüphanesi kullanılmaz.
local function xor(a, b)
    local r, bit = 0, 1
    while a > 0 or b > 0 do
        local x, y = a % 2, b % 2
        if x ~= y then r = r + bit end
        a, b = math.floor(a / 2), math.floor(b / 2)
        bit = bit * 2
    end
    return r
end

-- GF(256), ilkel polinom 0x11D.
local EXP, LOG = {}, {}
do
    local x = 1
    for i = 0, 254 do
        EXP[i] = x
        LOG[x] = i
        x = x * 2
        if x >= 256 then x = xor(x - 256, 29) end
    end
end

local function carp(x, y)
    if x == 0 or y == 0 then return 0 end
    return EXP[(LOG[x] + LOG[y]) % 255]
end

-- Reed-Solomon üretici polinomu (n düzeltme sözcüğü için). Katsayılar en yüksek dereceden başlar.
local function rsUretici(n)
    local g = { 1 }
    for i = 0, n - 1 do
        local yeni = {}
        for j = 1, #g + 1 do yeni[j] = 0 end
        for j = 1, #g do
            yeni[j] = xor(yeni[j], g[j])
            yeni[j + 1] = xor(yeni[j + 1], carp(g[j], EXP[i]))
        end
        g = yeni
    end
    return g
end

-- Bir bloğun düzeltme sözcükleri.
local function rsEc(veri, n)
    local g = rsUretici(n)
    local kalan = {}
    for i = 1, #veri + n do kalan[i] = 0 end
    for i = 1, #veri do kalan[i] = veri[i] end
    for i = 1, #veri do
        local katsayi = kalan[i]
        if katsayi ~= 0 then
            for j = 1, #g do
                kalan[i + j - 1] = xor(kalan[i + j - 1], carp(g[j], katsayi))
            end
        end
    end
    local ec = {}
    for i = 1, n do ec[i] = kalan[#veri + i] end
    return ec
end

-- Sürüm seçimi: ECI (12 bit) + bayt kipi (4 bit) + sayaç + veri, kapasiteye sığmalı.
local function surumSec(baytSayisi)
    for v = 1, 10 do
        local sayac = v <= 9 and 8 or 16
        if 12 + 4 + sayac + 8 * baytSayisi <= SURUMLER[v].veri * 8 then return v end
    end
    return nil
end

-- Veri kod sözcüklerini üretir (ECI UTF-8, bayt kipi, sonlandırıcı, dolgu).
local function veriSozcukleri(bayt, v)
    local bitler = {}
    local function yaz(deger, n)
        for i = n - 1, 0, -1 do
            bitler[#bitler + 1] = math.floor(deger / 2 ^ i) % 2
        end
    end
    local kapasite = SURUMLER[v].veri * 8
    yaz(7, 4)                                   -- ECI kipi
    yaz(26, 8)                                  -- ECI 26: UTF-8
    yaz(4, 4)                                   -- bayt kipi
    yaz(#bayt, v <= 9 and 8 or 16)              -- karakter sayısı
    for _, b in ipairs(bayt) do yaz(b, 8) end
    yaz(0, math.min(4, kapasite - #bitler))     -- sonlandırıcı
    while #bitler % 8 ~= 0 do bitler[#bitler + 1] = 0 end
    local dolgu, sira = { 236, 17 }, 1          -- 0xEC, 0x11 dönüşümlü
    while #bitler < kapasite do
        yaz(dolgu[sira], 8)
        sira = 3 - sira
    end
    local sozcukler = {}
    for i = 1, #bitler, 8 do
        local s = 0
        for j = 0, 7 do s = s * 2 + bitler[i + j] end
        sozcukler[#sozcukler + 1] = s
    end
    return sozcukler
end

-- Blokları böler, düzeltme sözcüklerini ekler ve birleştirir (blok sırasıyla serpiştirilmiş).
local function kodSozcukleri(veri, v)
    local bloklar, konum = {}, 1
    for _, tanim in ipairs(SURUMLER[v].bloklar) do
        for _ = 1, tanim[1] do
            local d = {}
            for i = 1, tanim[2] do
                d[i] = veri[konum]
                konum = konum + 1
            end
            bloklar[#bloklar + 1] = { veri = d, ec = rsEc(d, tanim[3]) }
        end
    end
    local sonuc, enVeri, enEc = {}, 0, 0
    for _, b in ipairs(bloklar) do
        if #b.veri > enVeri then enVeri = #b.veri end
        if #b.ec > enEc then enEc = #b.ec end
    end
    for i = 1, enVeri do
        for _, b in ipairs(bloklar) do
            if b.veri[i] then sonuc[#sonuc + 1] = b.veri[i] end
        end
    end
    for i = 1, enEc do
        for _, b in ipairs(bloklar) do
            if b.ec[i] then sonuc[#sonuc + 1] = b.ec[i] end
        end
    end
    return sonuc
end

-- Fonksiyon örüntüleri: bulucular, zamanlama, hizalama, koyu modül, ayrılmış biçim ve sürüm alanları.
-- Döner: m (değerler), f (true = işlev modülü, veri yerleştirilmez).
local function iskeletKur(v, n)
    local m, f = {}, {}
    for i = 1, n * n do
        m[i] = 0
        f[i] = false
    end
    local function yaz(r, c, koyu)
        local i = r * n + c + 1
        m[i] = koyu and 1 or 0
        f[i] = true
    end
    local function bulucu(r0, c0)
        for dr = -1, 7 do
            for dc = -1, 7 do
                local r, c = r0 + dr, c0 + dc
                if r >= 0 and r < n and c >= 0 and c < n then
                    local icinde = dr >= 0 and dr <= 6 and dc >= 0 and dc <= 6
                    local koyu = icinde and (dr == 0 or dr == 6 or dc == 0 or dc == 6
                        or (dr >= 2 and dr <= 4 and dc >= 2 and dc <= 4))
                    yaz(r, c, koyu)
                end
            end
        end
    end
    bulucu(0, 0)
    bulucu(0, n - 7)
    bulucu(n - 7, 0)
    for i = 8, n - 9 do
        yaz(6, i, i % 2 == 0)
        yaz(i, 6, i % 2 == 0)
    end
    local hiz = SURUMLER[v].hiz
    local son = hiz[#hiz]
    for _, ri in ipairs(hiz) do
        for _, ci in ipairs(hiz) do
            local bulucuyla = (ri == 6 and ci == 6) or (ri == 6 and ci == son) or (ri == son and ci == 6)
            if not bulucuyla then
                for dr = -2, 2 do
                    for dc = -2, 2 do
                        yaz(ri + dr, ci + dc, math.max(math.abs(dr), math.abs(dc)) ~= 1)
                    end
                end
            end
        end
    end
    yaz(n - 8, 8, true)
    for _, i in ipairs({ 0, 1, 2, 3, 4, 5, 7, 8 }) do
        yaz(8, i, false)
        yaz(i, 8, false)
    end
    for i = 0, 7 do yaz(8, n - 1 - i, false) end
    for i = 0, 6 do yaz(n - 1 - i, 8, false) end
    if v >= 7 then
        for i = 0, 17 do
            local a = n - 11 + i % 3
            local b = math.floor(i / 3)
            yaz(b, a, false)
            yaz(a, b, false)
        end
    end
    return m, f
end

-- Veri bitlerini sağ alttan zikzakla yerleştirir. Döner: yerleştirilen modüllerin indeksleri.
local function veriYerlestir(m, f, n, sozcukler)
    local bitler = {}
    for _, s in ipairs(sozcukler) do
        for j = 7, 0, -1 do bitler[#bitler + 1] = math.floor(s / 2 ^ j) % 2 end
    end
    local pozlar = {}
    local k, yukari, col = 1, true, n - 1
    while col > 0 do
        if col == 6 then col = 5 end
        for s = 0, n - 1 do
            local r = yukari and (n - 1 - s) or s
            for dc = 0, 1 do
                local i = r * n + (col - dc) + 1
                if not f[i] then
                    m[i] = bitler[k] or 0
                    pozlar[#pozlar + 1] = i
                    k = k + 1
                end
            end
        end
        yukari = not yukari
        col = col - 2
    end
    return pozlar
end

-- BCH(15,5) biçim bitleri, seviye M (00) ve maske numarası. XOR 0x5412 ile maskelenir.
local function bicimBitleri(maske)
    local kalan = maske * 1024
    for i = 14, 10, -1 do
        if math.floor(kalan / 2 ^ i) % 2 == 1 then
            kalan = xor(kalan, 0x537 * 2 ^ (i - 10))
        end
    end
    return xor(maske * 1024 + kalan, 0x5412)
end

-- BCH(18,6) sürüm bitleri (sürüm ≥ 7).
local function surumBitleri(v)
    local kalan = v * 4096
    for i = 17, 12, -1 do
        if math.floor(kalan / 2 ^ i) % 2 == 1 then
            kalan = xor(kalan, 0x1F25 * 2 ^ (i - 12))
        end
    end
    return v * 4096 + kalan
end

-- Ham matrisin bir maskelenmiş kopyasını ve biçim/sürüm bitlerini üretir.
local function maskeliKopya(ham, pozlar, n, v, mk)
    local m = {}
    for i = 1, #ham do m[i] = ham[i] end
    local fn = MASKE[mk + 1]
    for _, i in ipairs(pozlar) do
        local r = math.floor((i - 1) / n)
        local c = (i - 1) % n
        if fn(r, c) then m[i] = 1 - m[i] end
    end
    local function koy(r, c, b) m[r * n + c + 1] = b end
    local fb = bicimBitleri(mk)
    local function bit(i) return math.floor(fb / 2 ^ i) % 2 end
    for i = 0, 5 do koy(i, 8, bit(i)) end
    koy(7, 8, bit(6))
    koy(8, 8, bit(7))
    koy(8, 7, bit(8))
    for i = 9, 14 do koy(8, 14 - i, bit(i)) end
    for i = 0, 7 do koy(8, n - 1 - i, bit(i)) end
    for i = 8, 14 do koy(n - 15 + i, 8, bit(i)) end
    if v >= 7 then
        local vb = surumBitleri(v)
        for i = 0, 17 do
            local b = math.floor(vb / 2 ^ i) % 2
            local a = n - 11 + i % 3
            local satir = math.floor(i / 3)
            koy(satir, a, b)
            koy(a, satir, b)
        end
    end
    return m
end

-- Maske değerlendirmesi (ISO 18004 ceza puanı). Düz dizi indeksleriyle çalışır;
-- satır/sütun için tablo ayrılmaz. Kurallar: uzun koşular, 2x2 bloklar, bulucu benzeri örüntüler, koyu oranı.
local function ceza(m, n)
    local puan = 0
    -- Kural 1 ve 3: satırlar (adim = 1) ve sütunlar (adim = n)
    for yon = 0, 1 do
        local adim = yon == 0 and 1 or n
        for a = 0, n - 1 do
            local taban = yon == 0 and (a * n + 1) or (a + 1)
            local onceki, kosu = m[taban], 1
            for b = 1, n - 1 do
                local d = m[taban + b * adim]
                if d == onceki then
                    kosu = kosu + 1
                else
                    if kosu >= 5 then puan = puan + 3 + (kosu - 5) end
                    kosu = 1
                    onceki = d
                end
            end
            if kosu >= 5 then puan = puan + 3 + (kosu - 5) end
            for b = 0, n - 11 do
                local p1ok, p2ok = true, true
                for k = 0, 10 do
                    local d = m[taban + (b + k) * adim]
                    if d ~= P1[k + 1] then p1ok = false end
                    if d ~= P2[k + 1] then p2ok = false end
                    if not p1ok and not p2ok then break end
                end
                if p1ok or p2ok then puan = puan + 40 end
            end
        end
    end
    -- Kural 2: aynı renkli 2x2 bloklar
    for r = 0, n - 2 do
        local taban = r * n + 1
        for c = 0, n - 2 do
            local i = taban + c
            local d = m[i]
            if d == m[i + 1] and d == m[i + n] and d == m[i + n + 1] then puan = puan + 3 end
        end
    end
    -- Kural 4: koyu oranı
    local koyu = 0
    for i = 1, n * n do koyu = koyu + m[i] end
    local sapma = math.abs(koyu * 100 / (n * n) - 50)
    puan = puan + math.floor(sapma / 5) * 10
    return puan
end

--- Metni QR modül matrisine çevirir. Sığmazsa nil döner.
function Qr.kodla(metin)
    local bayt = {}
    for i = 1, #metin do bayt[i] = metin:byte(i) end
    local v = surumSec(#bayt)
    if not v then return nil end
    local sozcukler = kodSozcukleri(veriSozcukleri(bayt, v), v)
    local n = 17 + 4 * v
    local ham, f = iskeletKur(v, n)
    local pozlar = veriYerlestir(ham, f, n, sozcukler)
    local en, secilen = nil, nil
    for mk = 0, 7 do
        local aday = maskeliKopya(ham, pozlar, n, v, mk)
        local p = ceza(aday, n)
        if en == nil or p < en then
            en, secilen = p, aday
        end
    end
    return { boyut = n, surum = v, modul = secilen }
end

--- Uzun metni, her parçası QR'a sığacak şekilde böler. Parçaların birleşimi özgün metni verir.
--- Kesim boşluk ya da satır sonundan yapılır; UTF-8 karakter ortadan bölünmez.
function Qr.parcala(metin, sinir)
    sinir = sinir or Qr.PARCA_BAYT
    local parcalar, bas, uzunluk = {}, 1, #metin
    while bas <= uzunluk do
        local son = math.min(uzunluk, bas + sinir - 1)
        if son < uzunluk then
            while son > bas and metin:byte(son + 1) >= 0x80 and metin:byte(son + 1) < 0xC0 do
                son = son - 1
            end
            for p = son, bas + math.floor(sinir / 2), -1 do
                local b = metin:byte(p)
                if b == 32 or b == 10 then
                    son = p
                    break
                end
            end
        end
        parcalar[#parcalar + 1] = metin:sub(bas, son)
        bas = son + 1
    end
    return parcalar
end

return Qr
