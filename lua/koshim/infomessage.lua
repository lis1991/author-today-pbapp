--[[ koshim/infomessage.lua — InfoMessage в объёме main.lua: new{ text,
timeout, height }. height из showLongInfo (аннотации, примечания автора,
описания циклов/подборок, список ошибок) включает ПОСТРАНИЧНЫЙ показ:
текст переносится в Lua и листается тапами — нижняя треть экрана «дальше»,
верхняя «назад», центр «закрыть» (на последней странице низ тоже закрывает).
Короткий текст (влез в одну страницу) ведёт себя как прежде: тап — закрыть.

Перенос — жадная упаковка слов по ЗАВЫШЕННОЙ оценке ширины символа
(0.55 высоты шрифта): строка выходит короче возможной (рваный правый край),
но никогда не шире, чем перенёс бы сам DrawTextRect, — иначе он перенёс бы
нашу строку ещё раз и страница «поехала» бы вниз. Сверхдлинные слова (URL)
режутся жёстко. \n — жёсткий разрыв, пустая строка — отбивка абзаца.
Страницы считаются один раз на показ (метрики экрана за сеанс не меняются).

Сообщение — транзитный виджет: следующее InfoMessage заменяет предыдущее.
timeout (если задан) сработает на ближайшем событии ввода (отдельного
потока таймеров у хоста нет). ]]
local host = require("host")
local ui = require("ui")
local oop = require("koshim.oop")
local refresh = require("koshim.refresh")

local InfoMessage = oop.extend(nil, {})

function InfoMessage.new(cls, o)
    o = o or {}
    setmetatable(o, cls)
    o._transient = true
    return o
end

-- Одна жёсткая строка (без \n) -> список строк заданной ширины.
local function wrap_hard_line(text, max_w, avg_w)
    local words = {}
    for word in text:gmatch("%S+") do
        while #word * avg_w > max_w and #word > 1 do
            local take = math.max(1, math.floor(max_w / avg_w))
            words[#words + 1] = word:sub(1, take)
            word = word:sub(take + 1)
        end
        words[#words + 1] = word
    end
    local lines, cur = {}, nil
    for _, word in ipairs(words) do
        if not cur then
            cur = word
        elseif (#cur + 1 + #word) * avg_w <= max_w then
            cur = cur .. " " .. word
        else
            lines[#lines + 1] = cur
            cur = word
        end
    end
    if cur then lines[#lines + 1] = cur end
    return lines
end

-- Весь текст -> список строк: \n — жёсткий разрыв, пустая строка — отбивка.
local function wrap_text(text, max_w, avg_w)
    local lines = {}
    for para in (text .. "\n"):gmatch("(.-)\n") do
        if para:match("%S") then
            for _, l in ipairs(wrap_hard_line(para, max_w, avg_w)) do
                lines[#lines + 1] = l
            end
        else
            lines[#lines + 1] = ""
        end
    end
    return lines
end

-- Страницы: считаются лениво при первой отрисовке.
function InfoMessage:ensure_pages()
    if self._pages then return end
    local line_h = host.font_height()
    local avg_w = math.max(8, math.floor(line_h * 0.55))
    local max_w = ui.W() - 2 * ui.MARGIN
    local body_top = ui.HEADER_H + ui.MARGIN
    local body_bottom = ui.H() - ui.FOOTER_H
    local per_page = math.max(1, math.floor((body_bottom - body_top) / line_h))
    local lines = wrap_text(tostring(self.text or ""), max_w, avg_w)
    local pages = {}
    for i = 1, #lines, per_page do
        pages[#pages + 1] =
            table.concat(lines, "\n", i, math.min(i + per_page - 1, #lines))
    end
    if #pages == 0 then pages[1] = "" end
    self._pages = pages
end

function InfoMessage:paint()
    self:ensure_pages()
    self._page = math.min(self._page or 1, #self._pages)
    local hint
    ui.clear()
    if #self._pages > 1 then
        ui.header("Author.Today", string.format("стр. %d/%d", self._page, #self._pages))
        hint = "низ — дальше, верх — назад, центр — закрыть"
    else
        ui.header("Author.Today", "")
        hint = self.timeout and "закроется само, либо тап по экрану"
            or "тап по экрану — закрыть"
    end
    local body_top = ui.HEADER_H + ui.MARGIN
    local body_bottom = ui.H() - ui.FOOTER_H
    host.draw_text(ui.MARGIN, body_top, ui.W() - 2 * ui.MARGIN,
        body_bottom - body_top, self._pages[self._page],
        ui.ALIGN_LEFT + ui.VALIGN_TOP, ui.BLACK)
    ui.footer_bar(nil, hint)
    refresh.after_paint()
end

function InfoMessage:handle_tap(x, y)
    if #self._pages > 1 and x and y then
        local third = math.floor(ui.H() / 3)
        if y >= 2 * third then -- низ: дальше; на последней странице — закрыть
            if self._page < #self._pages then
                self._page = self._page + 1
                self:paint()
                return true
            end
        elseif y < third then -- верх: назад; на первой странице — остаться
            if self._page > 1 then
                self._page = self._page - 1
                self:paint()
                return true
            end
            return true
        end
    end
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
