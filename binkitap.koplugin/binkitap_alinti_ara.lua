--[[
1000Kitap eklentisi: alıntılarda arama.

- Tüm alıntılarımda ara: profilindeki bütün alıntılar sayfa sayfa çekilir, kelimeyle aranır.
- Bu kitabın alıntılarında ara: yalnızca açık kitabın alıntıları.
Çekilen liste 10 dakika saklanır; bu sürede yapılan yeni aramalar hemen sonuç verir.
]]

local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Menu = require("ui/widget/menu")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local T = require("ffi/util").template

local ONBELLEK_OMRU = 10 * 60   -- saniye; çekilen alıntı listesi bu kadar süre saklanır
local EN_FAZLA_SAYFA = 200      -- en çok bu kadar sayfa çekilir
local SONUC_SINIRI = 100        -- sonuç listesinde en çok bu kadar alıntı gösterilir

return function(BinKitap)
    local Api, Y = BinKitap.Api, BinKitap.Y
    local onbellek = {}   -- kapsam anahtarı -> { zaman, liste }

    function BinKitap:alintiAramaMenusu()
        return {
            {
                text = _("Tüm alıntılarımda ara"),
                help_text = _("Profilindeki bütün alıntılar çekilir ve kelimeyle aranır. Liste 10 dakika saklanır; bu sürede tekrar aramak hemen sonuç verir."),
                callback = function() self:alintiAraSor("tum") end,
            },
            {
                text = _("Bu kitabın alıntılarında ara"),
                enabled_func = function() return self:kitapBilgisi() ~= nil end,
                callback = function() self:alintiAraSor("kitap") end,
            },
        }
    end

    --- Arama kutusunu açar; kapsam "tum" ya da "kitap".
    function BinKitap:alintiAraSor(kapsam)
        if not self:kullaniciAdiGerekli() then return end
        local kitap_id
        if kapsam == "kitap" then
            local k = self:kitapBilgisi()
            if not k then return self:bildir(_("Önce kitabı 1000Kitap'ta eşleştir.")) end
            kitap_id = k.id
        end
        local dialog
        dialog = InputDialog:new{
            title = kapsam == "kitap" and _("Bu kitabın alıntılarında ara") or _("Tüm alıntılarımda ara"),
            buttons = {{
                { text = _("Vazgeç"), id = "close", callback = function() UIManager:close(dialog) end },
                {
                    text = _("Ara"), is_enter_default = true,
                    callback = function()
                        local q = Y.kirp(dialog:getInputText())
                        UIManager:close(dialog)
                        if q ~= "" then self:alintiAra(kapsam, kitap_id, q) end
                    end,
                },
            }},
        }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end

    --- Önbellekteki listeyi kullanır; yoksa ya da eskiyse çeker, sonra arar.
    function BinKitap:alintiAra(kapsam, kitap_id, sorgu)
        local kadi = self:kullaniciAdiGerekli()
        if not kadi then return end
        local anahtar = kapsam == "kitap" and ("kitap:" .. tostring(kitap_id)) or "tum"
        local on = onbellek[anahtar]
        if on and os.time() - on.zaman < ONBELLEK_OMRU then
            return self:alintiSonuclari(sorgu, on.liste)
        end
        self:alintilariCek(kadi, kitap_id, function(liste, ozet)
            onbellek[anahtar] = { zaman = os.time(), liste = liste }
            self:alintiSonuclari(sorgu, liste, ozet)
        end)
    end

    --- Alıntıları sayfa sayfa çeker; ilerlemeyi gösterir, dokununca durur (o zaman cb çağrılmaz).
    function BinKitap:alintilariCek(kadi, kitap_id, cb)
        NetworkMgr:runWhenOnline(function()
            local hepsi, sayfalama, sayfa, iptal = {}, nil, 0, false
            local ozetler = {}
            local kutu, kapatiyorum
            local function kapat()
                if kutu then
                    kapatiyorum = true
                    UIManager:close(kutu)
                    kutu = nil
                    kapatiyorum = false
                end
            end
            local function goster()
                kapat()
                local k
                k = InfoMessage:new{
                    text = T(_("Alıntıların çekiliyor…\n\n%1 alıntı\n\nDurdurmak için dokun."), #hepsi),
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
            local adim
            adim = function()
                if iptal then kapat(); return end
                sayfa = sayfa + 1
                local liste, sonraki_veya_err, _tur, bilgi = Api:okurAlintilari(kadi, sayfalama, kitap_id)
                if not liste then
                    kapat()
                    return self:hataGoster(sonraki_veya_err)
                end
                ozetler[#ozetler + 1] = string.format("%d. sayfa: %d alıntı · %s", sayfa, #liste, bilgi and bilgi.ozet or "-")
                for _i, a in ipairs(liste) do hepsi[#hepsi + 1] = a end
                sayfalama = sonraki_veya_err
                if not sayfalama or sayfa >= EN_FAZLA_SAYFA then
                    kapat()
                    return cb(hepsi, table.concat(ozetler, "\n"))
                end
                if sayfa % 3 == 0 then goster() end
                UIManager:scheduleIn(self:topluBekleme(0.3, 0.05), adim)
            end
            goster()
            adim()
        end)
    end

    --- Listeyi sözcük/cümle araması ile süzer ve sonuçları bir listede gösterir.
    function BinKitap:alintiSonuclari(sorgu, liste, ozet)
        local aranan = Y.normal(sorgu)
        local bulunan = {}
        for _i, a in ipairs(liste) do
            if Y.normal(a.soz or ""):find(aranan, 1, true) then bulunan[#bulunan + 1] = a end
        end
        if #bulunan == 0 then
            return self:bildir(T(_("\"%1\" için alıntı yok (%2 alıntı tarandı)."), sorgu, #liste) .. (ozet and ("\n\n" .. ozet) or ""), ozet and 20 or nil)
        end
        table.sort(bulunan, function(x, y) return (x.zaman or 0) > (y.zaman or 0) end)
        local ogeler = {}
        for i, a in ipairs(bulunan) do
            if i > SONUC_SINIRI then break end
            local tek = (a.soz or ""):gsub("%s+", " ")
            ogeler[#ogeler + 1] = { text = Y.kisalt(tek, 120), soz = a.soz }
        end
        local menu
        menu = Menu:new{
            title = T(_("\"%1\": %2 alıntı"), sorgu, #bulunan),
            item_table = ogeler,
            is_borderless = true,
            is_popout = false,
            onMenuSelect = function(_m, item)
                UIManager:show(InfoMessage:new{ text = item.soz or "" })
                return true
            end,
            close_callback = function() UIManager:close(menu) end,
        }
        UIManager:show(menu)
    end
end
