/*
 * inkview_stub.h — ПОДСТАВКА ТОЛЬКО ДЛЯ ПРОВЕРКИ СИНТАКСИСА НА ПК
 * (make desktop-check / gcc -fsyntax-only). На устройстве используется
 * настоящий <inkview.h> из PocketBook SDK.
 *
 * Сигнатуры скопированы с официального заголовка
 * pocketbook/SDK_6.3.0 (ветка 6.5):
 * SDK-B288/usr/arm-obreey-linux-gnueabi/sysroot/usr/local/include/inkview.h
 */
#ifndef INKVIEW_STUB_H
#define INKVIEW_STUB_H

#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <dirent.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ifont_s {
    char *name;
    char *family;
    int size;
    unsigned char aa;
    unsigned char isbold;
    unsigned char isitalic;
    unsigned char _r1;
    unsigned short charset;
    unsigned short _r2;
    int color;
    int height;
    int linespacing;
    int baseline;
    void *fdata;
} ifont;

typedef int (*iv_handler)(int type, int par1, int par2);

#define EVT_INIT 21
#define EVT_EXIT 22
#define EVT_SHOW 23
#define EVT_HIDE 24
#define EVT_KEYPRESS 25
#define EVT_KEYRELEASE 26
#define EVT_KEYREPEAT 28
#define EVT_POINTERUP 29
#define EVT_POINTERDOWN 30
#define EVT_POINTERMOVE 31
#define EVT_NET_CONNECTED 256
#define EVT_NET_DISCONNECTED 257

#define BLACK 0x000000
#define WHITE 0xffffff

#define ALIGN_LEFT 1
#define ALIGN_CENTER 2
#define ALIGN_RIGHT 4
#define ALIGN_FIT 8
#define VALIGN_TOP 16
#define VALIGN_MIDDLE 32
#define VALIGN_BOTTOM 64

#define NET_CONNECTED 0x0f00
#define NET_OK 0

void InkViewMain(iv_handler h);
void CloseApp();
int ScreenWidth();
int ScreenHeight();
void ClearScreen();
void FillArea(int x, int y, int w, int h, int color);
void InvertArea(int x, int y, int w, int h);
ifont *OpenFont(const char *name, int size, int aa);
void CloseFont(ifont *f);
void SetFont(const ifont *font, int color);
char *DrawTextRect(int x, int y, int w, int h, const char *s, int flags);
int TextRectHeight(int width, const char *s, int flags);
void FullUpdate();
void FullUpdateHQ();
void PartialUpdate(int x, int y, int w, int h);
int WaitForUpdateComplete();
void ShowHourglass();
void HideHourglass();
int NetConnect(const char *name);
int NetDisconnect();
int QueryNetwork();

#ifdef __cplusplus
}
#endif

#endif /* INKVIEW_STUB_H */
