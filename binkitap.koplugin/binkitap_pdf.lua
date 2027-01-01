-- 1000Kitap eklentisi: alıntıları tek bir PDF dosyasına yazar.
-- Metin seçilebilir ve aranabilir kalır: KOReader'ın NotoSans yazı tipi PDF'e gömülür,
-- ToUnicode tablosu kopyalamayı ve aramayı sağlar. Sayfa düzeni A5 dikey.
local P = {}

P.SAYFA_G = 420
P.SAYFA_Y = 595
P.KENAR = 44
P.ALT_BOSLUK = 48
P.YAZI_DOSYASI = "NotoSans-Regular.ttf"

--- Yazı tipi dosyasının yolu: önce KOReader'ın yerleşik yazı tipi klasörü, yoksa yazı tipi listesinde arama.
function P.fontYolu()
    local ok, FontList = pcall(require, "fontlist")
    local ad = P.YAZI_DOSYASI
    local dizin = (ok and FontList and FontList.fontdir) or "./fonts"
    local dogrudan = dizin .. "/" .. ad
    local f = io.open(dogrudan, "rb")
    if f then f:close(); return dogrudan end
    if ok and FontList and FontList.getFontList then
        for _i, yol in ipairs(FontList:getFontList() or {}) do
            if yol:sub(-#ad) == ad then return yol end
        end
    end
    return dogrudan
end

-- Büyük-endian okuyucular (LuaJIT ve Lua 5.3 ortak)
local function u16(s, i) local a, b = s:byte(i, i + 1); return a * 256 + b end
local function i16(s, i) local v = u16(s, i); if v >= 32768 then v = v - 65536 end; return v end
local function u32(s, i)
    local a, b, c, d = s:byte(i, i + 3)
    return ((a * 256 + b) * 256 + c) * 256 + d
end

--- TTF dosyasından gerekli tabloları okur: birim, sınır kutusu, yükseklikler, genişlikler, cmap.
local function ttfOku(veri)
    local tablolar = {}
    for k = 0, u16(veri, 5) - 1 do
        local kay = 13 + 16 * k
        tablolar[veri:sub(kay, kay + 3)] = { bas = u32(veri, kay + 8) + 1, len = u32(veri, kay + 12) }
    end
    local function tablo(ad)
        local t = tablolar[ad]
        if not t then error("TTF tablosu yok: " .. ad) end
        return t.bas
    end

    local hb = tablo("head")
    local upem = u16(veri, hb + 18)
    local sinir = { i16(veri, hb + 36), i16(veri, hb + 38), i16(veri, hb + 40), i16(veri, hb + 42) }

    local hh = tablo("hhea")
    local asc, desc, nHM = i16(veri, hh + 4), i16(veri, hh + 6), u16(veri, hh + 34)
    local hm = tablo("hmtx")
    local function advans(gid)
        local idx = gid < nHM and gid or (nHM - 1)
        return u16(veri, hm + 4 * idx)
    end

    -- cmap: Unicode (3,1) tercih edilir; yoksa (0,*)
    local cm = tablo("cmap")
    local alt
    for k = 0, u16(veri, cm + 2) - 1 do
        local pid, eid = u16(veri, cm + 4 + 8 * k), u16(veri, cm + 6 + 8 * k)
        local off = u32(veri, cm + 8 + 8 * k) + cm
        -- Yalnızca biçim 4 (BMP) altablosu kullanılır; (3,1) tercih edilir.
        if u16(veri, off) == 4 then
            if pid == 0 then alt = alt or off end
            if pid == 3 and eid == 1 then alt = off end
        end
    end
    if not alt then error("cmap bulunamadı") end
    local segX2 = u16(veri, alt + 6)
    local seg = math.floor(segX2 / 2)
    local endB = alt + 14
    local startB = endB + segX2 + 2
    local deltaB = startB + segX2
    local rangeB = deltaB + segX2
    local harita = {}
    for s = 0, seg - 1 do
        local son, bas = u16(veri, endB + 2 * s), u16(veri, startB + 2 * s)
        local delta, ro = i16(veri, deltaB + 2 * s), u16(veri, rangeB + 2 * s)
        for c = bas, son do
            if c ~= 0xFFFF then
                local gid
                if ro == 0 then
                    gid = (c + delta) % 65536
                else
                    gid = u16(veri, rangeB + 2 * s + ro + 2 * (c - bas))
                    if gid ~= 0 then gid = (gid + delta) % 65536 end
                end
                if gid ~= 0 then harita[c] = gid end
            end
        end
    end

    local f = { upem = upem, sinir = sinir, asc = asc, desc = desc, veri = veri }
    --- Kod noktası → glif. Bulunamazsa "?" glifi; ikinci dönüş: gerçek eşleşme var mı.
    function f.gid(cp)
        if harita[cp] then return harita[cp], true end
        return harita[63] or 0, false
    end
    --- Kod noktasının genişliği (1000 birimlik ölçekte).
    function f.genislik1000(cp)
        local gid = f.gid(cp)
        return math.floor(advans(gid) * 1000 / upem + 0.5)
    end
    function f.genislik(cp, boy)
        return advans((f.gid(cp))) * boy / upem
    end
    return f
end

--- UTF-8 → kod noktaları.
local function kodlar(s)
    local out, i, n = {}, 1, #s
    while i <= n do
        local b = s:byte(i)
        local cp, len
        if b < 0x80 then cp, len = b, 1
        elseif b >= 0xF0 then cp, len = b % 8, 4
        elseif b >= 0xE0 then cp, len = b % 16, 3
        elseif b >= 0xC0 then cp, len = b % 32, 2
        else cp, len = 0xFFFD, 1 end
        for k = 1, len - 1 do
            cp = cp * 64 + ((s:byte(i + k) or 0x80) % 64)
        end
        out[#out + 1] = cp
        i = i + len
    end
    return out
end

local function genislikCps(f, cps, boy)
    local t = 0
    for _, cp in ipairs(cps) do t = t + f.genislik(cp, boy) end
    return t
end

--- Metni belirli genişliğe göre satırlara böler (kelime sınırı; uzun kelimede karakter).
local function satirlar(f, metin, boy, enFazla)
    local sonuc = {}
    local paragraflar = {}
    for parca in (tostring(metin or "") .. "\n"):gmatch("(.-)\n") do paragraflar[#paragraflar + 1] = parca end
    for _, paragraf in ipairs(paragraflar) do
        local kelimeler, kel = {}, {}
        for _, cp in ipairs(kodlar(paragraf)) do
            if cp == 32 or cp == 9 or cp == 13 then
                if #kel > 0 then kelimeler[#kelimeler + 1] = kel; kel = {} end
            else
                kel[#kel + 1] = cp
            end
        end
        if #kel > 0 then kelimeler[#kelimeler + 1] = kel end
        if #kelimeler == 0 then
            sonuc[#sonuc + 1] = {}
        else
            local satir, genis = {}, 0
            local function bitir() sonuc[#sonuc + 1] = satir; satir, genis = {}, 0 end
            for _, k in ipairs(kelimeler) do
                local kw = genislikCps(f, k, boy)
                local bosluk = f.genislik(32, boy)
                if #satir > 0 and genis + bosluk + kw <= enFazla then
                    satir[#satir + 1] = 32
                    for _, cp in ipairs(k) do satir[#satir + 1] = cp end
                    genis = genis + bosluk + kw
                else
                    if #satir > 0 then bitir() end
                    if kw <= enFazla then
                        for _, cp in ipairs(k) do satir[#satir + 1] = cp end
                        genis = kw
                    else
                        for _, cp in ipairs(k) do
                            local w = f.genislik(cp, boy)
                            if genis + w > enFazla and #satir > 0 then bitir() end
                            satir[#satir + 1] = cp
                            genis = genis + w
                        end
                    end
                end
            end
            if #satir > 0 then sonuc[#sonuc + 1] = satir end
        end
    end
    return sonuc
end

local function pdfSayi(n) return string.format("%.2f", n) end

--- UTF-16BE onaltılık dizi (başlık için).
local function utf16Hex(s)
    local out = { "FEFF" }
    for _, cp in ipairs(kodlar(s)) do
        if cp > 0xFFFF then cp = 0xFFFD end
        out[#out + 1] = string.format("%04X", cp)
    end
    return table.concat(out)
end

--- PDF yazar. girdi: sırayla {kitap, soz, sayfa, tarih} listesi; kitap değişince başlık yazılır.
--- Dönüş: yol, ya da nil ve hata metni.
function P.olustur(yol, girdi, fontYolu)
    local dosya = io.open(fontYolu or P.fontYolu(), "rb")
    if not dosya then return nil, "yazı tipi bulunamadı" end
    local ttf = dosya:read("*a")
    dosya:close()
    local f = ttfOku(ttf)

    local kullanilan = {}          -- glif → kod noktası (ToUnicode ve genişlikler için)
    local sayfalar = {}
    local sayfa, y
    local altSinir = P.SAYFA_Y - P.ALT_BOSLUK
    local enFazla = P.SAYFA_G - 2 * P.KENAR

    local function yeniSayfa()
        sayfa = {}
        sayfalar[#sayfalar + 1] = sayfa
        y = P.KENAR
    end
    yeniSayfa()

    local function yerAc(h)
        if y + h > altSinir and #sayfa > 0 then yeniSayfa() end
        local taban = y
        y = y + h
        return taban
    end

    local function kaydet(cps)
        for _, cp in ipairs(cps) do
            local gid, gercek = f.gid(cp)
            kullanilan[gid] = kullanilan[gid] or (gercek and cp or 63)
        end
    end

    local function satirEkle(cps, boy, gri, x, taban)
        sayfa[#sayfa + 1] = { cps = cps, boy = boy, gri = gri, x = x, taban = taban }
        kaydet(cps)
    end

    local function yaz(metin, boy, gri, bosluk)
        for _, sat in ipairs(satirlar(f, metin, boy, enFazla)) do
            local taban = yerAc(boy * 1.45)
            satirEkle(sat, boy, gri, P.KENAR, taban + boy * 0.9)
        end
        y = y + (bosluk or 0)
    end

    local onceki
    for _, g in ipairs(girdi) do
        if g.kitap ~= onceki then
            if onceki ~= nil then y = y + 14 end
            onceki = g.kitap
            yaz(g.kitap, 13, 0, 4)
        end
        yaz(g.soz, 11, 0, 0)
        local kaynak = {}
        if g.sayfa and g.sayfa ~= "" then kaynak[#kaynak + 1] = "s. " .. tostring(g.sayfa) end
        if g.tarih and g.tarih ~= "" then kaynak[#kaynak + 1] = tostring(g.tarih) end
        if #kaynak > 0 then yaz("— " .. table.concat(kaynak, " · "), 8.5, 0.45, 0) end
        y = y + 12
    end

    -- Sayfa numaraları (alt orta): her sayfa kendi numarasını taşır
    for n, s in ipairs(sayfalar) do
        local cps = kodlar(tostring(n))
        local genis = genislikCps(f, cps, 8)
        s[#s + 1] = { cps = cps, boy = 8, gri = 0.45, x = (P.SAYFA_G - genis) / 2, taban = P.SAYFA_Y - 26 }
        kaydet(cps)
    end

    -- Nesneler: 1 katalog, 2 sayfalar, 3 Type0, 4 CIDFont, 5 tanımlayıcı, 6 yazı dosyası, 7 ToUnicode, 8 bilgi
    local nesne = {}
    for i = 1, 8 do nesne[i] = false end
    local sayfaIdleri = {}
    for n = 1, #sayfalar do
        local ps = #nesne + 1
        nesne[ps] = false
        nesne[ps + 1] = false
        sayfaIdleri[n] = ps
    end

    local kidler = {}
    for n = 1, #sayfalar do kidler[n] = sayfaIdleri[n] .. " 0 R" end
    nesne[1] = "<< /Type /Catalog /Pages 2 0 R >>"
    nesne[2] = "<< /Type /Pages /Kids [" .. table.concat(kidler, " ") .. "] /Count " .. #sayfalar .. " >>"

    local olcek = 1000 / f.upem
    local gidler = {}
    for gid in pairs(kullanilan) do gidler[#gidler + 1] = gid end
    table.sort(gidler)
    local wParcalari = {}
    for _, gid in ipairs(gidler) do
        wParcalari[#wParcalari + 1] = gid .. " [" .. f.genislik1000(kullanilan[gid]) .. "]"
    end

    nesne[3] = "<< /Type /Font /Subtype /Type0 /BaseFont /NotoSans /Encoding /Identity-H /DescendantFonts [4 0 R] /ToUnicode 7 0 R >>"
    nesne[4] = "<< /Type /Font /Subtype /CIDFontType2 /BaseFont /NotoSans /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /FontDescriptor 5 0 R /DW 1000 /W [" .. table.concat(wParcalari, " ") .. "] /CIDToGIDMap /Identity >>"
    nesne[5] = string.format("<< /Type /FontDescriptor /FontName /NotoSans /Flags 32 /FontBBox [%d %d %d %d] /ItalicAngle 0 /Ascent %d /Descent %d /CapHeight 700 /StemV 80 /FontFile2 6 0 R >>",
        math.floor(f.sinir[1] * olcek), math.floor(f.sinir[2] * olcek), math.floor(f.sinir[3] * olcek), math.floor(f.sinir[4] * olcek),
        math.floor(f.asc * olcek), math.floor(f.desc * olcek))
    nesne[6] = "<< /Length " .. #ttf .. " /Length1 " .. #ttf .. " >>\nstream\n" .. ttf .. "\nendstream"

    -- ToUnicode: glif → Unicode (kopyalama ve arama için)
    local tu = {
        "/CIDInit /ProcSet findresource begin", "12 dict begin", "begincmap",
        "/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def",
        "/CMapName /Adobe-Identity-UCS def", "/CMapType 2 def",
        "1 begincodespacerange", "<0000> <FFFF>", "endcodespacerange",
    }
    for i = 1, #gidler, 100 do
        local blok = math.min(100, #gidler - i + 1)
        tu[#tu + 1] = blok .. " beginbfchar"
        for k = i, i + blok - 1 do
            tu[#tu + 1] = string.format("<%04X> <%04X>", gidler[k], kullanilan[gidler[k]])
        end
        tu[#tu + 1] = "endbfchar"
    end
    tu[#tu + 1] = "endcmap"
    tu[#tu + 1] = "CMapName currentdict /CMap defineresource pop"
    tu[#tu + 1] = "end"
    tu[#tu + 1] = "end"
    local tuVeri = table.concat(tu, "\n")
    nesne[7] = "<< /Length " .. #tuVeri .. " >>\nstream\n" .. tuVeri .. "\nendstream"
    nesne[8] = "<< /Title <" .. utf16Hex("Alıntılar") .. "> /Producer (binkitap) >>"

    -- Sayfa içerikleri
    for n, s in ipairs(sayfalar) do
        local satirMetin = {}
        for _, sat in ipairs(s) do
            local hex = {}
            for _, cp in ipairs(sat.cps) do hex[#hex + 1] = string.format("%04X", (f.gid(cp))) end
            satirMetin[#satirMetin + 1] = string.format("BT /F1 %s Tf %s g 1 0 0 1 %s %s Tm <%s> Tj ET",
                pdfSayi(sat.boy), pdfSayi(sat.gri), pdfSayi(sat.x), pdfSayi(P.SAYFA_Y - sat.taban), table.concat(hex))
        end
        local icerik = table.concat(satirMetin, "\n")
        local cid = sayfaIdleri[n] + 1
        nesne[sayfaIdleri[n]] = "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 " .. P.SAYFA_G .. " " .. P.SAYFA_Y
            .. "] /Resources << /Font << /F1 3 0 R >> >> /Contents " .. cid .. " 0 R >>"
        nesne[cid] = "<< /Length " .. #icerik .. " >>\nstream\n" .. icerik .. "\nendstream"
    end

    -- Dosyayı yaz: başlık, nesneler, çapraz başvuru tablosu
    local parcalar = { "%PDF-1.4\n%\226\227\207\211\n" }
    local konum = {}
    local uzunluk = #parcalar[1]
    for id = 1, #nesne do
        konum[id] = uzunluk
        local s = id .. " 0 obj\n" .. nesne[id] .. "\nendobj\n"
        parcalar[#parcalar + 1] = s
        uzunluk = uzunluk + #s
    end
    local xrefKonumu = uzunluk
    local xref = { "xref\n0 " .. (#nesne + 1) .. "\n", "0000000000 65535 f \n" }
    for id = 1, #nesne do xref[#xref + 1] = string.format("%010d 00000 n \n", konum[id]) end
    parcalar[#parcalar + 1] = table.concat(xref)
    parcalar[#parcalar + 1] = "trailer\n<< /Size " .. (#nesne + 1) .. " /Root 1 0 R /Info 8 0 R >>\nstartxref\n"
        .. xrefKonumu .. "\n%%EOF\n"

    local cikti = io.open(yol, "wb")
    if not cikti then return nil, "dosya yazılamadı" end
    cikti:write(table.concat(parcalar))
    cikti:close()
    return yol, #sayfalar
end

return P
