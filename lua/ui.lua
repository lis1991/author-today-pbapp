--[[
ui.lua — минимальный immediate-mode UI поверх C-хоста "host".
Никаких виджетов: приложение рисует экран по требованию (app.draw()) и
разбирает тапы по координатам (app.on_pointer). Э-экран: полная перерисовка
(FullUpdate) после каждого перехода, partial — для мелких изменений.

Константы ALIGN_*/VALIGN_* совпадают с inkview.h:
  ALIGN_LEFT=1, ALIGN_CENTER=2, ALIGN_RIGHT=4, ALIGN_FIT=8,
  VALIGN_TOP=16, VALIGN_MIDDLE=32, VALIGN_BOTTOM=64.
]]

local host = require("host")

local ui = {
    ALIGN_LEFT = 1, ALIGN_CENTER = 2, ALIGN_RIGHT = 4, ALIGN_FIT = 8,
    VALIGN_TOP = 16, VALIGN_MIDDLE = 32, VALIGN_BOTTOM = 64,

    BLACK = 0x000000, DARK = 0x333333, GRAY = 0x888888,
    LIGHT = 0xdddddd, PAPER = 0xffffff,

    HEADER_H = 44, FOOTER_H = 30, MARGIN = 12,
}

local font_name = "Liberation"
local font_size = 26

function ui.init(opts)
    opts = opts or {}
    font_name = opts.font_name or font_name
    font_size = tonumber(opts.font_size) or font_size
    host.set_font(font_name, font_size)
    ui.row_h = host.font_height() + 14
end

function ui.W() return host.screen_width() end
function ui.H() return host.screen_height() end

function ui.clear()
    host.clear_screen()
end

function ui.header(title, subtitle)
    local w = ui.W()
    host.fill_area(0, 0, w, ui.HEADER_H, ui.LIGHT)
    host.fill_area(0, ui.HEADER_H, w, 2, ui.DARK)
    host.draw_text(ui.MARGIN, 0, w - 2 * ui.MARGIN, ui.HEADER_H,
        title, ui.ALIGN_LEFT + ui.VALIGN_MIDDLE, ui.BLACK)
    if subtitle and subtitle ~= "" then
        host.draw_text(ui.MARGIN, ui.HEADER_H + 2, w - 2 * ui.MARGIN,
            host.font_height() + 6, subtitle, ui.ALIGN_LEFT + ui.VALIGN_TOP, ui.GRAY)
    end
end

function ui.footer(text)
    local w, h = ui.W(), ui.H()
    host.fill_area(0, h - ui.FOOTER_H, w, ui.FOOTER_H, ui.LIGHT)
    host.draw_text(ui.MARGIN, h - ui.FOOTER_H, w - 2 * ui.MARGIN, ui.FOOTER_H,
        text or "", ui.ALIGN_LEFT + ui.VALIGN_MIDDLE, ui.DARK)
end

--[[ Список строк в области body.
Возвращает таблицу хит-зон: { { y0, y1, index }, ... } для разборки тапов. ]]
function ui.list(items, body_top, body_bottom)
    local w = ui.W()
    local rows, y = {}, body_top
    for i, item in ipairs(items) do
        if y + ui.row_h > body_bottom then break end
        host.fill_area(0, y, w, ui.row_h, item.highlight and ui.LIGHT or ui.PAPER)
        host.draw_text(ui.MARGIN, y, w - 2 * ui.MARGIN, ui.row_h,
            item.text, ui.ALIGN_LEFT + ui.VALIGN_MIDDLE, item.color or ui.BLACK)
        host.fill_area(0, y + ui.row_h - 1, w, 1, ui.LIGHT)
        rows[#rows + 1] = { y0 = y, y1 = y + ui.row_h, index = i }
        y = y + ui.row_h
    end
    return rows
end

--[[ Текст на всю body-область (перенос делает DrawTextRect). ]]
function ui.text(text, body_top)
    host.draw_text(ui.MARGIN, body_top or (ui.HEADER_H + ui.MARGIN),
        ui.W() - 2 * ui.MARGIN,
        ui.H() - ui.FOOTER_H - (ui.HEADER_H + ui.MARGIN) - ui.MARGIN,
        text, ui.ALIGN_LEFT + ui.VALIGN_TOP, ui.BLACK)
end

--[[ Индекс строки по Y тапа или nil. ]]
function ui.hit_row(rows, y)
    for _, r in ipairs(rows) do
        if y >= r.y0 and y <= r.y1 then return r.index end
    end
    return nil
end

return ui
