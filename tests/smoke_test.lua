--[[
smoke_test.lua — дымовой тест автономного приложения БЕЗ C-хоста и без сети.

Проверяет на ПК (LuaJIT) то, что на устройстве делает связка
host (C) + shim/preload.lua + модули плагина:
  1. шимы ltn12/socketutil/ffi-util/luasettings/datastorage/lfs на месте;
  2. ssl.https-шим держит контракт LuaSec: (1, status, headers) | (nil, err);
  3. AuthorTodayClient:performRequest — сохранение cookie из set-cookie,
     ручная обработка 301/302 (location), Content-Length в POST;
  4. Storage: настройки пишутся и читаются из файла (формат "return {...}");
  5. импорт cookie-jar (Netscape) + веб-библиотека по фикстурам плагина;
  6. скачивание главы: JSON + reader-secret + расшифровка == эталону;
  7. сборка FB2 и fileName;
  8. app.lua грузится и отрабатывает EVT_INIT/EVT_SHOW на мок-хосте.

Запуск: luajit tests/smoke_test.lua
]]

local script_dir = arg[0]:match("^(.*)[/\\][^/\\]+$") or "."
local root = script_dir .. "/.."
package.path = root .. "/lua/?.lua;" .. root .. "/lua/shim/?.lua;" .. package.path

local passed, failed = 0, 0
local function check(name, cond, extra)
    if cond then
        passed = passed + 1
        print("  ok  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. (extra and ("   [" .. tostring(extra) .. "]") or ""))
    end
end

local function readFile(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

------------------------------------------------------------------------
-- Мок C-хоста "host" (на устройстве его место занимает host/main.c)
------------------------------------------------------------------------

local TMP = (os.getenv("TMPDIR") or "/tmp") .. "/at_sync_smoke_" .. tostring(os.time())
os.execute("mkdir -p '" .. TMP .. "' 2>/dev/null")

local shell_lines = function(cmd)
    local marker = os.tmpname()
    os.execute(cmd .. " > '" .. marker .. "' 2>/dev/null")
    local lines = {}
    local f = io.open(marker, "r")
    if f then
        for line in f:lines() do lines[#lines + 1] = line end
        f:close()
    end
    os.remove(marker)
    return lines
end

local requests_seen = {} -- журнал запросов: { url, method, headers, body }

-- фикстуры вендорены из репозитория плагина (tests/fixtures)
local function plug(name) return readFile(root .. "/tests/fixtures/" .. name) end

local enc_fixture = plug("chapter_encrypted.json")
local READER_SECRET = "7c6901af934b3d2a6bf48e33b11d5e31"

local mock_routes = {
    { pattern = "^.+//author%.today/$",
      response = function()
          return 200, { ["set-cookie"] = "LoginCookie=smoke_cookie_value; Path=/; HttpOnly" },
              plug("homepage_logged_in.html")
      end },
    { pattern = "redirect%-test",
      response = function(url, method, headers)
          return 302, { location = "https://author.today/final" }, ""
      end },
    { pattern = "^.+//author%.today/final$",
      response = function()
          return 200, { ["content-type"] = "application/json" }, '{"isSuccessful":true}'
      end },
    { pattern = "^.+//author%.today/u/testuser/library%?.*tab=",
      response = function(url)
          -- фикстура содержит rel="next": на второй странице мок ссылку
          -- убирает, чтобы пагинация клиента завершилась
          local html = plug("library_page.html")
          if url:find("page=", 1, true) then
              html = html:gsub('rel="next"', "")
          end
          return 200, { ["content-type"] = "text/html" }, html
      end },
    { pattern = "^.+//author%.today/reader/%d+/chapter%?id=",
      response = function()
          return 200,
              { ["content-type"] = "application/json", ["reader-secret"] = READER_SECRET },
              enc_fixture
      end },
}

local mock_state = { font = nil } -- изменяемое состояние мока (шрифт и т.п.)

local mock_host = {
    -- сеть
    http_request = function(url, method, headers, body, timeout)
        requests_seen[#requests_seen + 1] = { url = url, method = method, headers = headers, body = body }
        for _, route in ipairs(mock_routes) do
            if url:match(route.pattern) then
                local status, resp_headers, resp_body = route.response(url, method, headers, body)
                return status, resp_headers, resp_body
            end
        end
        print("  [mock] НЕТ МАРШРУТА: " .. url)
        return nil, "mock: нет маршрута"
    end,
    net_connect = function() return 0 end,
    net_disconnect = function() return 0 end,
    net_status = function() return 0 end,
    sleep = function() end,
    time = function() return os.time() end,
    quit = function() end,
    data_dir = function() return TMP end,
    exec_dir = function() return root end,
    log = function(...) print("  [host.log]", ...) end,
    -- экран (в smoke-тесте только проверяем, что вызовы не падают)
    screen_width = function() return 600 end,
    screen_height = function() return 800 end,
    clear_screen = function() end,
    fill_area = function() end,
    invert_area = function() end,
    set_font = function(name, size) mock_state.font = { name = name, size = size } end,
    font_height = function() return 24 end,
    draw_text = function() end,
    text_height = function() return 24 end,
    update = function() end,
    update_done = function() end,
    hourglass = function() end,
    -- файлы через shell (как в run_tests.lua плагина)
    fs_list = function(dir) return shell_lines("ls -1A '" .. dir .. "'") end,
    fs_mode = function(p)
        local t = shell_lines("if [ -d '" .. p .. "' ]; then echo directory; elif [ -f '" .. p .. "' ]; then echo file; fi")
        return t[1] ~= "" and t[1] or nil
    end,
    fs_mtime = function(p)
        local t = shell_lines("stat -c %Y '" .. p .. "' 2>/dev/null")
        return t[1] ~= "" and tonumber(t[1]) or nil
    end,
    fs_size = function(p)
        local t = shell_lines("stat -c %s '" .. p .. "' 2>/dev/null")
        return t[1] ~= "" and tonumber(t[1]) or nil
    end,
    fs_mkdir = function(p) os.execute("mkdir '" .. p .. "' 2>/dev/null") end,
    fs_rmdir = function(p) os.execute("rmdir '" .. p .. "' 2>/dev/null") end,
    fs_remove = function(p) os.remove(p) end,
}

package.loaded["host"] = mock_host -- дальше require("host") отдаёт мок

------------------------------------------------------------------------
-- 1. Шимы
------------------------------------------------------------------------

print("-- шимы")

local preload = require("shim.preload")
preload.install()

local ltn12 = require("ltn12")
local sink, sink_table = ltn12.sink.table({})
sink("abc")
check("ltn12.sink.table возвращает (sink, table) — контракт _fetchBody",
    type(sink) == "function" and sink_table[1] == "abc")

local socketutil = require("socketutil")
check("socketutil: константы таймаутов есть",
    type(socketutil.DEFAULT_TOTAL_TIMEOUT) == "number" and type(socketutil.FILE_TOTAL_TIMEOUT) == "number")

local ffiutil_ok, ffiutil = pcall(require, "ffi/util")
check("ffi/util: sleep на месте", ffiutil_ok and type(ffiutil.sleep) == "function")

local LuaSettings = require("luasettings")
local spath = TMP .. "/settings_check.lua"
local s = LuaSettings:open(spath)
s:saveSetting("works", { ["1"] = { id = 1, title = "тест \"кв\" \n переносы" } })
s:saveSetting("download_folder", TMP .. "/books")
s:flush()
local s2 = LuaSettings:open(spath)
check("luasettings: файловая персистентность + экранирование строк",
    s2:readSetting("works") and s2:readSetting("works")["1"].title == "тест \"кв\" \n переносы")

local datastorage = require("datastorage")
check("datastorage: каталоги созданы", mock_host.fs_mode(TMP .. "/settings") == "directory")

local lfs = require("libs/libkoreader-lfs")
check("lfs-шим: dir/attributes(mode) работают",
    type(lfs.dir(TMP)) == "function" and lfs.attributes(TMP, "mode") == "directory")

------------------------------------------------------------------------
-- 2. ssl.https-шим: контракт LuaSec
------------------------------------------------------------------------

print("-- ssl.https")

local https = require("ssl.https")
local resp, status, hdrs = https.request({ url = "https://author.today/", method = "GET" })
check("https.request: вернул (1, status, headers)", resp == 1 and status == 200 and type(hdrs) == "table")
check("https.request: set-cookie доходит как строка (склейка LuaSec)",
    type(hdrs and hdrs["set-cookie"]) == "string")

------------------------------------------------------------------------
-- 3. Клиент: cookies, редиректы
------------------------------------------------------------------------

print("-- AuthorTodayClient")

local Client = require("AuthorTodayClient")
local result = Client:performRequest({ url = "https://author.today/" })
check("performRequest: ok=true, status=200", result.ok == true and result.status == 200)
local jar = Client:_loadCookies()["https://author.today"] or {}
check("performRequest: cookie из set-cookie сохранена в jar",
    jar.LoginCookie == "smoke_cookie_value", tostring(jar.LoginCookie))

local rr = Client:performRequest({ url = "https://author.today/redirect-test" })
check("performRequest: 302 отрабатан вручную до 200", rr.ok == true and rr.status == 200)
check("performRequest: location использован", #requests_seen >= 2 and
    requests_seen[#requests_seen].url == "https://author.today/final")

------------------------------------------------------------------------
-- 4. Storage: путь настроек, запись/чтение
------------------------------------------------------------------------

print("-- Storage")

local Storage = require("AuthorTodayStorage")
Storage:write("smoke_key", { a = 1, b = "two" })
check("Storage: значение прочитано", Storage:read("smoke_key").b == "two")
check("Storage: файл настроек лежит в data_dir/settings",
    mock_host.fs_mode(TMP .. "/settings/author_today.lua") == "file")
check("Storage: getDownloadFolder по умолчанию = data_dir/author.today",
    Storage:getDownloadFolder() == TMP .. "/author.today", Storage:getDownloadFolder())

------------------------------------------------------------------------
-- 5. Cookie-jar импорт + веб-библиотека
------------------------------------------------------------------------

print("-- cookies + библиотека")

local import = Client:importCookieJar(plug("cookie_jar_netscape.txt"))
check("importCookieJar: ok, LoginCookie импортирован", import.ok == true and import.count == 5,
    tostring(import.count))

Storage:write("web_mode", true)
Storage:write("user_name", "testuser")
local lib = Client:getUserLibraryFromWeb()
check("getUserLibraryFromWeb: ok", lib.ok == true, tostring(lib.error))
check("getUserLibraryFromWeb: 4 карточки из фикстуры", #lib.works == 4, tostring(#lib.works))
check("getUserLibraryFromWeb: поля формата API (id/title/authorFIO)",
    lib.works[1] and lib.works[1].id ~= nil and lib.works[1].title ~= nil
        and lib.works[1].authorFIO ~= nil)

------------------------------------------------------------------------
-- 6. Глава: JSON + reader-secret + расшифровка == эталон
------------------------------------------------------------------------

print("-- глава")

local ATUtils = require("ATUtils")
local idx = ATUtils.parseReaderIndex(plug("reader_index_sample.html"))
check("parseReaderIndex: 46 глав, userId/workId есть",
    #idx.chapters == 46 and idx.userId ~= nil and idx.workId ~= nil)

local ch = Client:fetchChapter(idx.workId, idx.chapters[1].id, idx.userId)
check("fetchChapter: расшифровка == эталону плагина",
    ch.ok == true and ch.html == plug("chapter_expected.html"), tostring(ch.error))

------------------------------------------------------------------------
-- 7. FB2
------------------------------------------------------------------------

print("-- FB2")

local FB2 = require("AuthorTodayFB2")
local xml = FB2:build({
    id = tostring(idx.workId),
    title = idx.workTitle,
    author = idx.authorName,
    work_form = idx.workForm,
    tags = { "тест" },
    annotation_html = "<p>Аннотация smoke-теста.</p>",
    cover = { data = "COVERDATA", mime = "image/jpeg" },
}, { { id = idx.chapters[1].id, title = idx.chapters[1].title, html = ch.html } },
    { add_cover = true, add_images = false })
check("FB2:build даёт валидный FB2", ATUtils.looksLikeFb2(xml))
check("FB2:fileName без слэшей и с .fb2",
    FB2:fileName({ id = idx.workId, title = idx.workTitle, author = idx.authorName }):match("%.fb2$") ~= nil
        and not FB2:fileName({ id = idx.workId, title = idx.workTitle, author = idx.authorName }):find("/", 1, true))

-- путь скачивания: writeFile через Storage
local folder = Storage:getDownloadFolder()
Storage:ensureDir(folder)
local fpath = folder .. "/" .. FB2:fileName({ id = idx.workId, title = idx.workTitle, author = idx.authorName })
check("Storage:writeFile пишет файл", Storage:writeFile(fpath, xml) and mock_host.fs_size(fpath) == #xml)

------------------------------------------------------------------------
-- 8. app.lua на мок-хосте
------------------------------------------------------------------------

print("-- app.lua")

local app = require("app")
local ok_init, err_init = pcall(app.on_event, 21, 0, 0)   -- EVT_INIT
local ok_show, err_show = pcall(app.on_event, 23, 0, 0)   -- EVT_SHOW
check("app.on_event(EVT_INIT/EVT_SHOW) без падений", ok_init and ok_show,
    tostring(err_init or err_show))
check("ui: шрифт установлен на мок-хосте", mock_state.font and mock_state.font.size > 0)

-- тап по пункту «О приложении» не должен ломать экран
local ok_tap = pcall(app.on_event, 30, 100, 100) -- EVT_POINTERDOWN
check("app.on_event(EVT_POINTERDOWN) без падений", ok_tap)

------------------------------------------------------------------------

print(string.format("\nИтого: %d ok, %d fail", passed, failed))
os.exit(failed == 0 and 0 or 1)
