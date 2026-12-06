--[[
app.lua — точка входа автономного приложения "Author.Today Sync" (PocketBook,
inkview-хост + LuaJIT). Логика целиком из плагина author_today.koplugin:
AuthorTodayClient/AuthorTodayStorage/AuthorTodayFB2/ATWebParse/ATUtils
используются БЕЗ ИЗМЕНЕНИЙ; здесь только экраны-клей на lua/ui.lua.

Навигация — как в плагине, кнопками НА ЭКРАНЕ: в футере каждого экрана,
кроме домашнего, есть «Назад»/«Отмена»; на экране сообщения назад возвращает
и тап по тексту. Аппаратная клавиша Back — только запасной вариант (на части
устройств её нет).

Wi-Fi: тап по «Wi-Fi + библиотека» показывает экран «Подключение…» с кнопкой
«Отмена» (NetConnect может открыть системный диалог прошивки — его
подтверждает пользователь). На 6.x NetConnect(NULL) — БЛОКИРУЮЩИЙ модальный
вызов: EVT_NET_CONNECTED он «съедает» внутри своего окна, до нас событие НЕ
доходит (проверено на PB632/U632.6.11: в логе rc=0, события 256 нет).
Поэтому результат определяем по коду возврата — как KOReader
(NetworkMgr:turnOnWifi: `if inkview.NetConnect(nil) == C.NET_OK then`):
  rc == 0 (NET_OK)           -> сеть уже есть, грузим библиотеку сразу;
  EVT_NET_DISCONNECTED (257) -> сообщение «Wi-Fi недоступен» (страховка);
  rc ~= 0                    -> тоже «Wi-Fi недоступен».
]]

local host = require("host")
local ui = require("ui")

local shims = require("shim.preload")
shims.install()

-- только теперь можно грузить модули плагина — шимы уже на месте
local Client = require("AuthorTodayClient")
local Storage = require("AuthorTodayStorage")
local FB2 = require("AuthorTodayFB2")

local KEY_BACK, KEY_HOME = 0x1b, 0x1a

local app = {}
local state = {
    screen = "home",      -- home | list | message | connecting
    message = nil,        -- { title, text }
    rows = nil,           -- хит-зоны строк списка (ui.list)
    footer = nil,         -- хит-зоны кнопок футера (ui.footer_bar)
    works = nil,          -- список книг библиотеки
    user = nil,           -- { name, login }
    busy = false,
    connecting = false,
}

-- ------------------------------------------------------------------
-- Экраны
-- ------------------------------------------------------------------

local function draw_home()
    ui.clear()
    ui.header("Author.Today Sync",
        state.user and ("Вход: " .. tostring(state.user.name)) or "Нет активного входа")
    local items = {
        { text = "Wi-Fi + библиотека", highlight = true },
        { text = "О приложении" },
        { text = "Выход" },
    }
    state.rows = ui.list(items, ui.HEADER_H + 8, ui.H() - ui.FOOTER_H)
    state.footer = ui.footer_bar(nil, "тап по пункту")
    host.update("full")
end

local function draw_list()
    ui.clear()
    ui.header("Библиотека", state.user and tostring(state.user.name) or "")
    local items = {}
    for _, w in ipairs(state.works or {}) do
        local label = string.format("%s%s — %s",
            tostring(w.title or "?"),
            w.authorFIO and w.authorFIO ~= "" and (" — " .. w.authorFIO) or "",
            tostring(w.inLibraryState or ""))
        items[#items + 1] = { text = label }
    end
    if #items == 0 then items = { { text = "Библиотека пуста", color = ui.GRAY } } end
    state.rows = ui.list(items, ui.HEADER_H + 8, ui.H() - ui.FOOTER_H)
    state.footer = ui.footer_bar("Назад",
        string.format("книг: %d; тап — скачать FB2", #items))
    host.update("full")
end

local function draw_message()
    ui.clear()
    ui.header(state.message.title or "Сообщение")
    ui.text(state.message.text)
    state.rows = nil
    state.footer = ui.footer_bar("Назад", "или тап по тексту")
    host.update("full")
end

local function draw_connecting()
    ui.clear()
    ui.header("Wi-Fi", "подключение…")
    ui.text("Подключаюсь к сети…\n\n"
        .. "Если прошивка покажет диалог Wi-Fi — подтвердите его.\n\n"
        .. "Когда сеть будет готова, откроется библиотека. "
        .. "Если подключиться не удастся, появится сообщение об ошибке.")
    state.rows = nil
    state.footer = ui.footer_bar("Отмена", "")
    host.update("full")
end

local function draw()
    if state.screen == "home" then draw_home()
    elseif state.screen == "list" then draw_list()
    elseif state.screen == "message" then draw_message()
    elseif state.screen == "connecting" then draw_connecting()
    else draw_home() end
end

local function go_home()
    state.screen = "home"
    draw()
end

local function show_message(title, text)
    state.message = { title = title, text = text }
    state.screen = "message"
    draw()
end

-- ------------------------------------------------------------------
-- Wi-Fi и загрузка данных
-- ------------------------------------------------------------------

local function wifi_unavailable()
    show_message("Wi-Fi недоступен",
        "Подключиться к сети не удалось.\n\n"
        .. "Включите Wi-Fi в настройках читалки и нажмите "
        .. "«Wi-Fi + библиотека» снова.")
end

local function fetch_library()
    host.hourglass(true)
    local ok, err = pcall(function()
        local auth = Client:ensureAuth()
        if not auth.ok then
            host.hourglass(false)
            show_message("Ошибка входа", auth.error ..
                "\n\nКак войти: положите файл cookies.txt (выгрузка кук из браузера) в " ..
                host.data_dir() .. " — либо укажите login/password в " ..
                host.data_dir() .. "/settings/author_today.lua")
            return
        end
        state.user = auth.user

        local result
        if Storage:read("web_mode") then
            result = Client:getUserLibraryFromWeb()
        else
            result = Client:getLibraryDiff(nil)
            if result.ok then result = { ok = true, works = result.works } end
        end
        host.hourglass(false)

        if not result.ok then
            show_message("Ошибка библиотеки", result.error or "неизвестная ошибка")
            return
        end
        state.works = result.works or {}
        state.screen = "list"
        draw()
    end)
    if not ok then
        host.hourglass(false)
        show_message("Ошибка", tostring(err))
    end
end

local function start_wifi()
    state.connecting = true
    state.screen = "connecting"
    draw()                       -- feedback ДО блокирующего NetConnect
    local rc = host.net_connect()
    host.log("net_connect rc:", rc)
    -- На 6.x NetConnect блокирующий и модальный: EVT_NET_CONNECTED он
    -- обрабатывает внутри своего окна и до нас НЕ доносит (в логе видно
    -- rc=0 без события 256). Сеть определяется по коду возврата, как в
    -- KOReader NetworkMgr:turnOnWifi: NET_OK (0) — подключено, грузим сразу.
    if rc == 0 then
        state.connecting = false
        fetch_library()
    else
        state.connecting = false
        wifi_unavailable()
    end
end

local function cancel_wifi()
    state.connecting = false
    host.net_disconnect()
    go_home()
end

local function download_book(work)
    state.busy = true
    host.hourglass(true)
    local ok, err = pcall(function()
        local det = Client:getWorkDetails(work.id)
        local details = det.ok and det.details or {}
        local meta = {
            id = work.id,
            title = details.title or work.title or ("Книга " .. tostring(work.id)),
            author = details.authorFIO or work.authorFIO or "",
        }
        -- v1: готовая FB2 с сервера, без картинок (как use_server_fb2 в main.lua)
        local fb2 = Client:downloadWorkFB2(work.id, true)
        host.hourglass(false)
        if not fb2.ok then
            show_message("Не удалось скачать",
                tostring(fb2.error) ..
                "\n\nСборка FB2 из глав (как в KOReader-плагине) будет добавлена на этапе 2.")
            return
        end
        local folder = Storage:getDownloadFolder()
        Storage:ensureDir(folder)
        local path = folder .. "/" .. FB2:fileName(meta)
        if Storage:writeFile(path, fb2.data) then
            Storage:saveWork({
                id = work.id,
                title = meta.title,
                author = meta.author,
                path = path,
                in_library_state = work.inLibraryState,
                last_sync = os.time(),
                chapters = {},       -- главы собраны сервером, локального кеша нет
                server_built = true,
                server_without_images = true,
            })
            show_message("Готово", string.format("Книга сохранена:\n%s\n\nПапка: %s",
                path, folder))
        else
            show_message("Ошибка записи", "Не удалось записать файл:\n" .. path)
        end
    end)
    if not ok then
        host.hourglass(false)
        show_message("Ошибка", tostring(err))
    end
    state.busy = false
end

-- Импорт кук из файла data_dir/cookies.txt (один раз: после успеха файл
-- переименовывается в cookies.imported).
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
        os.remove(path)
        os.rename(dir .. "/cookies.txt", dir .. "/cookies.imported")
        host.log("cookie jar imported:", tostring(result.count), "cookies")
    else
        host.log("cookie import failed:", tostring(result.error))
    end
end

-- ------------------------------------------------------------------
-- События от inkview
-- ------------------------------------------------------------------

local function handle_tap(x, y)
    if state.busy then return end
    -- 1) футер: кнопки «Назад»/«Отмена»
    if y >= ui.H() - ui.FOOTER_H then
        for _, z in ipairs(state.footer or {}) do
            if x >= z.x0 and x <= z.x1 and y >= z.y0 and y <= z.y1 then
                if state.screen == "connecting" then cancel_wifi() else go_home() end
                return
            end
        end
        return
    end
    -- 2) экран сообщения: тап по тексту тоже возвращает (как InfoMessage)
    if state.screen == "message" then go_home() return end
    -- 3) строки списка
    local index = ui.hit_row(state.rows or {}, y)
    if not index then return end
    if state.screen == "home" then
        if index == 1 then
            start_wifi()
        elseif index == 2 then
            show_message("О приложении",
                "Author.Today Sync — автономная сборка плагина author_today.koplugin " ..
                "(Lua-модули без изменений) на inkview-хосте с LuaJIT.\n\n" ..
                "Данные: " .. host.data_dir() ..
                "\nНастройки: settings/author_today.lua" ..
                "\nКуки: положите cookies.txt в " .. host.data_dir())
        elseif index == 3 then
            host.quit()
        end
    elseif state.screen == "list" then
        local work = (state.works or {})[index]
        if work then download_book(work) end
    end
end

local function handle_key(code)
    if code == KEY_BACK or code == KEY_HOME then
        if state.screen == "home" then host.quit()
        elseif state.screen == "connecting" then cancel_wifi()
        else go_home() end
    end
end

function app.on_event(evtype, par1, par2)
    if evtype == 21 then          -- EVT_INIT
        host.log("app: init, data dir:", host.data_dir())
        ui.init({
            font_name = Storage:read("font_name"),
            font_size = Storage:read("font_size"),
        })
        try_import_cookies()
        state.screen = "home"
    elseif evtype == 23 then      -- EVT_SHOW
        draw()
    elseif evtype == 29 then      -- EVT_POINTERUP (par1=x, par2=y). 29 одинаков
                                  -- в нумерации новых (DOWN=30/UP=29) и старых
                                  -- (DOWN=28/UP=29) прошивок.
        handle_tap(par1, par2)
    elseif evtype == 25 then      -- EVT_KEYPRESS (par1 = IV_KEY_*)
        handle_key(par1)
    elseif evtype == 256 then     -- EVT_NET_CONNECTED. Страховка: на 6.x
                                  -- модальный NetConnect «съедает» это
                                  -- событие и до нас оно не доходит, сеть
                                  -- обрабатывается в start_wifi по rc.
        host.log("app: net connected")
        if state.connecting then
            state.connecting = false
            fetch_library()
        end
    elseif evtype == 257 then     -- EVT_NET_DISCONNECTED
        host.log("app: net disconnected")
        if state.connecting then
            state.connecting = false
            wifi_unavailable()
        end
    elseif evtype == 22 then      -- EVT_EXIT
        host.log("app: exit")
    end
end

return app