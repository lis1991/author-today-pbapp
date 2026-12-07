--[[ koshim/menu.lua — полноэкранное меню в объёме main.lua:

  local menu = Menu:new{ title, item_table, is_enable_shortcut,
                         is_borderless, is_popout, show_parent }
  menu.close_callback = function() ... end

Пункты item_table — { text, callback } (sub_item_table в плагине не
используется; mandatory/checked тоже). Контракт Menu:onMenuSelect из
KOReader, на который опирается renderMenu(): после выбора пункта БЕЗ
sub_item_table вызывается close_callback, и меню ОСТАЁТСЯ на экране
(перерисовку делает сам колбэк через refreshMenu). Закрытие «крестиком» —
тап по левому краю шапки — тоже close_callback (это путь разбора стека).

Прокрутка постраничная: в браузере библиотеки сотни книг. Нижняя полоса:
слева «страница назад», справа «вперёд», в центре индикатор. ]]
local host = require("host")
local ui = require("ui")
local oop = require("koshim.oop")
local refresh = require("koshim.refresh")

local Menu = oop.extend(nil, {})
local CLOSE_ZONE = 64 -- ширина зоны «×» в шапке, px

function Menu.new(cls, o)
    o = o or {}
    setmetatable(o, cls)
    o._page = 1
    return o
end

function Menu:paint()
    self._page = self._page or 1
    ui.clear()
    local w, h = ui.W(), ui.H()
    -- шапка: зона закрытия + заголовок
    host.fill_area(0, 0, w, ui.HEADER_H, ui.LIGHT)
    host.fill_area(0, ui.HEADER_H, w, 2, ui.DARK)
    host.draw_text(ui.MARGIN, 0, CLOSE_ZONE - ui.MARGIN, ui.HEADER_H, "x",
        ui.ALIGN_CENTER + ui.VALIGN_MIDDLE, ui.BLACK)
    host.draw_text(CLOSE_ZONE, 0, w - CLOSE_ZONE - ui.MARGIN, ui.HEADER_H,
        tostring(self.title or ""), ui.ALIGN_LEFT + ui.VALIGN_MIDDLE, ui.BLACK)
    -- пагинация
    local body_top, body_bottom = ui.HEADER_H + 8, h - ui.FOOTER_H
    local per_page = math.max(1, math.floor((body_bottom - body_top) / ui.row_h))
    local n = self.item_table and #self.item_table or 0
    local npages = math.max(1, math.ceil(n / per_page))
    self._per_page, self._npages = per_page, npages
    if (self._page or 1) > npages then self._page = npages end
    if (self._page or 1) < 1 then self._page = 1 end
    local off = (self._page - 1) * per_page
    local slice = {}
    for i = off + 1, math.min(off + per_page, n) do
        slice[#slice + 1] = self.item_table[i]
    end
    self._rows = ui.list(slice, body_top, body_bottom)
    -- нижняя полоса пагинации
    local y0 = h - ui.FOOTER_H
    self._foot_y0 = y0
    host.fill_area(0, y0, w, ui.FOOTER_H, ui.LIGHT)
    local bw = math.floor(w / 3)
    if self._page > 1 then
        host.draw_text(ui.MARGIN, y0, bw - ui.MARGIN, ui.FOOTER_H,
            "стр. назад", ui.ALIGN_LEFT + ui.VALIGN_MIDDLE, ui.BLACK)
    end
    host.draw_text(bw, y0, bw, ui.FOOTER_H,
        string.format("стр. %d из %d, пунктов: %d", self._page, npages, n),
        ui.ALIGN_CENTER + ui.VALIGN_MIDDLE, ui.DARK)
    if self._page < npages then
        host.draw_text(2 * bw + ui.MARGIN, y0, w - 2 * bw - 2 * ui.MARGIN,
            ui.FOOTER_H, "вперёд", ui.ALIGN_RIGHT + ui.VALIGN_MIDDLE, ui.BLACK)
    end
    refresh.after_paint()
end

function Menu:handle_tap(x, y)
    local row = ui.hit_row(self._rows or {}, y)
    if row then
        local idx = (self._page - 1) * (self._per_page or 1) + row
        local item = self.item_table[idx]
        if item and type(item.callback) == "function" then
            item.callback()
            -- контракт onMenuSelect: пункт без подменю -> close_callback
            if not item.sub_item_table and self.close_callback then
                self.close_callback()
            end
        end
        return true
    end
    if y >= (self._foot_y0 or math.huge) then
        local w = ui.W()
        if x < w / 3 and (self._page or 1) > 1 then
            self._page = self._page - 1
            self:paint()
        elseif x > 2 * w / 3 and (self._page or 1) < (self._npages or 1) then
            self._page = self._page + 1
            self:paint()
        end
        return true
    end
    if y <= ui.HEADER_H and x <= CLOSE_ZONE then
        if self.close_callback then self.close_callback() end
        return true
    end
    return true -- меню полноэкранное: тапы мимо строк глотаем
end

function Menu:handle_key(key)
    if key == 0x1b then -- BACK = закрыть (крестик в шапке)
        if self.close_callback then self.close_callback() end
        return true
    end
    return false
end

return Menu
