--[[ koshim/infomessage.lua — InfoMessage в объёме main.lua:
new{ text, timeout, height }. height из showLongInfo учитываем только как
флаг «длинный текст» (прокрутки нет — DrawTextRect переносит и обрезает;
у KOReader за этим стоит ScrollTextWidget, у нас упрощение, см. README).
Сообщение — транзитный виджет: следующее InfoMessage заменяет предыдущее.
Закрывается тапом по экрану; timeout (если задан) сработает на ближайшем
событии ввода (отдельного потока таймеров у хоста нет). ]]
local host = require("host")
local ui = require("ui")
local oop = require("koshim.oop")

local InfoMessage = oop.extend(nil, {})

function InfoMessage.new(cls, o)
    o = o or {}
    setmetatable(o, cls)
    o._transient = true
    return o
end

function InfoMessage:paint()
    ui.clear()
    ui.header("Author.Today", "")
    local body_top = ui.HEADER_H + ui.MARGIN
    local body_bottom = ui.H() - ui.FOOTER_H
    host.draw_text(ui.MARGIN, body_top, ui.W() - 2 * ui.MARGIN,
        body_bottom - body_top, tostring(self.text or ""),
        ui.ALIGN_LEFT + ui.VALIGN_TOP, ui.BLACK)
    ui.footer_bar(nil, self.timeout and "закроется само, либо тап по экрану"
        or "тап по экрану — закрыть")
    host.update("full")
end

function InfoMessage:handle_tap()
    self._uim:close(self)
    return true
end

function InfoMessage:handle_key(key)
    if key == 0x1b or key == 0x1a then -- BACK/HOME
        self._uim:close(self)
        return true
    end
    return false
end

return InfoMessage
