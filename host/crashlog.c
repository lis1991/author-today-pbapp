/*
 * crashlog.c — аварийный журнал этапа запуска: /mnt/ext1/atsync-crash.log
 *
 * Зачем: на устройстве stderr приложения никуда не пишется, а прошивка при
 * падении показывает только «Crash». Чтобы увидеть, ДОЖИВАЕТ ЛИ бинарь до
 * main() и где именно умирает, журнал пишет вехи старта (logmark) и ловит
 * сигналы (SIGSEGV/SIGBUS/SIGILL/SIGFPE/SIGABRT) с адресом.
 *
 * Трактовка после прогона на устройстве:
 *   - файла нет вовсе          -> бинарь не дошёл до main(): ошибка загрузки
 *                                 (нет библиотеки/символа или не та ABI —
 *                                 попробовать сборку другой цели: softfp/hardfloat);
 *   - есть вехи до N, нет N+1  -> падение между ними;
 *   - строка "CRASH: signal…"  -> segfault/abort в нашем коде: последняя
 *                                 веха покажет место.
 *   - "require('app') FAILED: <текст>" — ошибка Lua-инициализации; тот же
 *                                 текст выводится и на экран устройства.
 *
 * Путь выбран /mnt/ext1 — он виден по USB как корень накопителя. Пишем
 * append-ом через open/write/close (без stdio-буферов), чтобы журнал
 * сохранялся даже при падении.
 */
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#ifndef CRASHLOG_PATH
#define CRASHLOG_PATH "/mnt/ext1/atsync-crash.log"
#endif

static void wl(int fd, const char *s)
{
    size_t n = strlen(s);
    if (n) { ssize_t r = write(fd, s, n); (void)r; }
}

static void crash_sig(int sig, siginfo_t *si, void *uc)
{
    (void)uc;
    int fd = open(CRASHLOG_PATH, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) {
        char buf[128];
        /* snprintf на простых форматах без float — практика отладочных
         * логов; backtrace() в обработчике не используем (malloc). */
        int n = snprintf(buf, sizeof(buf), "CRASH: signal %d, addr %p\n",
                         sig, si ? si->si_addr : NULL);
        if (n > 0) { ssize_t r = write(fd, buf, (size_t)n); (void)r; }
        close(fd);
    }
    _exit(128 + sig);
}

void crashlog_install(void)
{
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = crash_sig;
    sa.sa_flags = SA_SIGINFO;
    sigaction(SIGSEGV, &sa, NULL);
    sigaction(SIGBUS,  &sa, NULL);
    sigaction(SIGILL,  &sa, NULL);
    sigaction(SIGFPE,  &sa, NULL);
    sigaction(SIGABRT, &sa, NULL);
}

void logmark(const char *msg)
{
    int fd = open(CRASHLOG_PATH, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;
    wl(fd, msg);
    wl(fd, "\n");
    close(fd);
}

/* То же, но с форматированием: logmarkf("require failed: %s", err) */
void logmarkf(const char *fmt, ...)
{
    char buf[1024];
    va_list ap;

    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    logmark(buf);
}
