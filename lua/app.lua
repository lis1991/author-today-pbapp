--[[
app.lua — точка входа. С патча 0007 приложение — ЗАГРУЗЧИК ПЛАГИНА:

  host (inkview + LuaJIT, C) → shim (сеть/файлы/KOReader-утилиты)
  → koshim (UI-слой KOReader: UIManager, Menu, InfoMessage, ConfirmBox,
    InputDialog, Trapper, NetworkMgr, Dispatcher, gettext, device)
  → main.lua из author_today.koplugin — КОПИЯ БЕЗ ИЗМЕНЕНИЙ.

Всё меню и все экраны плагина теперь живут в main.lua: правка кода в
KOReader-плагине автоматически попадает и сюда (это и есть цель враппера).
Здесь осталось только: домашний экран с одной кнопкой («Открыть
Author.Today» — аналог «Инструменты → Author.Today» в KOReader), импорт
cookies.txt при старте, разбор событий inkview в koshim и полоса прогресса
HTTP (0006) поверх экранов плагина. Экраны v1 (список/сообщение/подключение,
fetch_library, download_book) удалены — их заменило меню плагина.
]]
local host = require("host")
local ui = require("ui")
local Refresh = require("koshim.refresh") -- e-ink: полный обнов каждый 20-й экран

local shims = require("shim.preload")
shims.install()

require("koshim.init").install()

local UIM = require("koshim.uimanager")
local Client = require("AuthorTodayClient")
local Storage = require("AuthorTodayStorage")
local PBProgress = require("pb_progress")

-- main.lua плагина: та же строка-в-строку, что в KOReader-плагине
local AuthorToday = require("main")

--[[
Двусторонний мост прогресса чтения с системной базой PocketBook
(explorer-3.db, books_settings): после движка плагина (сервер ↔ sidecar,
в автономном приложении эта лег мертва) каждая книга проходит через
PBProgress.syncBook — читает позицию, которую написали системная читалка
и/или KOReader (pocketbooktools), отправляет её на сервер, и наоборот
записывает серверную позицию в базу. Правила арбитража — см. pb_progress.lua
и SYNC_SPEC.md. Обёртка на ЭКЗЕМПЛЯРЕ (не на классе): main.lua остаётся
байт-в-байт копией плагина.
]]
local function install_progress_bridge(plugin)
    local orig_sync = plugin.syncReadingStatus
    plugin.syncReadingStatus = function(self, work_id, details, path, current_state, prev_entry, lib_work)
        local result = orig_sync(self, work_id, details, path, current_state, prev_entry, lib_work)
        local ok, err = pcall(PBProgress.syncBook, {
            work_id = work_id,
            details = details,
            path = path,
            lib_work = lib_work,
        })
        if not ok then
            -- ошибки моста не роняют синхронизацию: книга уже скачана
            host.log("pb_progress: syncBook failed:", tostring(err))
        end
        return result
    end
end

local KEY_BACK, KEY_HOME = 0x1b, 0x1a

-- Таблица модуля. ОБЯЗАТЕЛЬНО до первого «function app.*» (0011): без неё
-- индексация global 'app' роняла ЗАГРУЗКУ app.lua на устройстве
-- («attempt to index global 'app' (a nil value)»), а return app возвращал
-- nil. Смоук теперь грузит настоящий app.lua — это покрытие.
local app = {}

local plugin = nil
local home_rows = nil

-- Домашний экран приложения (вне меню плагина — точка входа в него)
local function draw_home()
    ui.clear()
    ui.header("Author.Today Sync", "плагин Author.Today, нативно")
    home_rows = ui.list({
        { text = "Открыть Author.Today", highlight = true },
        { text = "Выход" },
    }, ui.HEADER_H + 8, ui.H() - ui.FOOTER_H)
    ui.footer_bar(nil, "меню как в оригинальном плагине")
    Refresh.after_paint()
end
UIM.paint_home = draw_home

-- Импорт кук из data_dir/cookies.txt при старте. Файл НЕ удаляется:
-- после успешного импорта переименовывается в cookies.imported (раньше
-- его стирали и при ошибке авторизации циклились «скопируй заново»).
local function try_import_cookies()
    local dir = host.data_dir()
    local path = dir .. "/cookies.txt"
    local file = io.open(path, "r")
    if not file then return end
    local text = file:read("*a")
    file:close()
    if not text or text == "" then return end
    local result = Client:importCookieJar(text)
    if result.ok then
        os.rename(path, dir .. "/cookies.imported")
        host.log("cookie jar imported:", tostring(result.count),
            "cookies (cookies.txt -> cookies.imported)")
    else
        host.log("cookie import failed:", tostring(result.error))
    end
end

-- Полоса прогресса HTTP (патч 0006) поверх koshim-экранов: долгая
-- синхронизация (~2 минуты на большую библиотеку) видна как движение
-- статуса, а не «зависание». Рисуем частичным обновлением.
local req_count = 0
function _G.at_http_progress(url)
    if UIM:empty() then return end
    req_count = req_count + 1
    local path = (tostring(url or ""):gsub("^https?://[^/]+/", ""))
    if #path > 48 then path = path:sub(1, 45) .. "…" end
    local fh = host.font_height()
    host.fill_area(0, 0, ui.W(), fh + 8, 0x333333)
    host.draw_text(8, 4, ui.W() - 16, fh,
        string.format("запрос %d: %s", req_count, path),
        ui.ALIGN_LEFT + ui.VALIGN_MIDDLE, 0xffffff)
    host.update("partial")
end

local function handle_tap(x, y)
    if not UIM:empty() then
        UIM:on_tap(x, y)
        UIM:flush() -- отложенный кадр close(): один в конце события
        return
    end
    local index = ui.hit_row(home_rows or {}, y)
    if not index then return end
    if index == 1 then
        if plugin then plugin:onOpenAuthorTodayMenu() end
        UIM:flush()
    elseif index == 2 then
        host.quit()
    end
end

local function handle_key(code)
    if not UIM:empty() then
        if code == KEY_HOME then
            UIM:close_all() -- HOME всегда возвращает на домашний экран
        else
            UIM:on_key(code)
        end
        UIM:flush()
        return
    end
    if code == KEY_BACK or code == KEY_HOME then host.quit() end
end

function app.on_event(evtype, par1, par2)
    if evtype == 21 then          -- EVT_INIT
        host.log("app: init (koshim), data dir:", host.data_dir())
        ui.init({
            font_name = Storage:read("font_name"),
            font_size = Storage:read("font_size"),
        })
        try_import_cookies()
        plugin = AuthorToday:new()
        install_progress_bridge(plugin)
        plugin:init()
        draw_home()
    elseif evtype == 23 then      -- EVT_SHOW
        -- старт приложения / возврат из сна, системной читалки или
        -- клавиатуры: экран мог быть искажён чужой отрисовкой —
        -- ближайший paint идёт с полным обновом e-ink
        Refresh.request_full()
        local top = UIM:top()
        if top and top.paint then top:paint() else draw_home() end
    elseif evtype == 29 then      -- EVT_POINTERUP (par1=x, par2=y). 29 одинаков
                                  -- в нумерации новых (DOWN=30/UP=29) и старых
                                  -- (DOWN=28/UP=29) прошивок.
        handle_tap(par1, par2)
    elseif evtype == 25 then      -- EVT_KEYPRESS (par1 = IV_KEY_*)
        handle_key(par1)
    elseif evtype == 256 then     -- EVT_NET_CONNECTED: на 6.x модальный
                                  -- NetConnect «съедает» его внутри своего
                                  -- окна; сеть живёт в koshim.networkmgr по rc.
        host.log("app: net connected")
    elseif evtype == 257 then     -- EVT_NET_DISCONNECTED
        host.log("app: net disconnected")
    elseif evtype == 22 then      -- EVT_EXIT
        host.log("app: exit")
    end
end

return app
