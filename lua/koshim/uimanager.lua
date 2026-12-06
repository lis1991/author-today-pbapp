--[[ koshim/uimanager.lua — UIManager в объёме, который трогает main.lua:
UIManager:show(widget), UIManager:close(widget), UIManager:scheduleIn.

Отличия от KOReader (сознательные, e-ink-хост без композитора):
  - show рисует виджет СРАЗУ (нет цикла перерисовки);
  - close перерисовывает верхний оставшийся виджет (или домашний экран);
  - «транзитные» виджеты (InfoMessage) не копятся в стеке: новое сообщение
    заменяет предыдущее, пока не встретится несменяемый (меню, диалог) —
    иначе синхронизация с 30+ Trapper:info раздула бы стек;
  - scheduleIn срабатывает на ближайшем событии ввода (отдельного потока
    таймеров у хоста нет; для autosync-заглушки main.lua этого достаточно).
Экран рисуют сами виджеты через ui.lua/host.* — см. koshim/menu.lua и др. ]]
local host = require("host")

local UIM = {
    _stack = {},   -- виджеты; последний — верхний и активный
    _timers = {},  -- { { at = time, fn } }
    paint_home = nil, -- колбэк из app.lua: перерисовать домашний экран
}

local function repaint()
    local top = UIM._stack[#UIM._stack]
    if top and top.paint then
        top:paint()
    elseif UIM.paint_home then
        UIM.paint_home()
    end
end

function UIM:show(widget)
    -- повторный show того же виджета = просто перерисовать (KOReader
    -- допускает дубли в стеке, но нам дубли не нужны)
    for _, w in ipairs(self._stack) do
        if w == widget then
            if widget.paint then widget:paint() end
            return
        end
    end
    if widget._transient then
        while #self._stack > 0 and self._stack[#self._stack]._transient do
            table.remove(self._stack)
        end
    end
    self._stack[#self._stack + 1] = widget
    if widget.paint then widget:paint() end
    if widget.timeout then
        self:scheduleIn(widget.timeout, function() self:close(widget) end)
    end
end

function UIM:close(widget)
    for i = #self._stack, 1, -1 do
        if self._stack[i] == widget then
            table.remove(self._stack, i)
            break
        end
    end
    repaint()
end

function UIM:close_all()
    self._stack = {}
    self._timers = {}
    repaint()
end

function UIM:top() return self._stack[#self._stack] end
function UIM:empty() return #self._stack == 0 end

function UIM:scheduleIn(seconds, fn)
    self._timers[#self._timers + 1] =
        { at = host.time() + math.max(0, tonumber(seconds) or 0), fn = fn }
end

-- Вызывается app.lua на каждом событии inkview (и в on_tap/on_key):
-- отдельного тика у хоста нет, таймеры доедают ближайшее событие.
function UIM:tick()
    if #self._timers == 0 then return end
    local now, rest = host.time(), {}
    for _, t in ipairs(self._timers) do
        if t.at <= now then pcall(t.fn) else rest[#rest + 1] = t end
    end
    self._timers = rest
end

function UIM:on_tap(x, y)
    self:tick()
    local top = self._stack[#self._stack]
    if top and top.handle_tap then return not not top:handle_tap(x, y) end
    return false
end

function UIM:on_key(key)
    self:tick()
    local top = self._stack[#self._stack]
    if top and top.handle_key then return not not top:handle_key(key) end
    return false
end

return UIM
