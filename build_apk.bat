@echo off
chcp 65001 >nul
title Blacksite AR - APK Derleme
cd /d "%~dp0"

where flutter >nul 2>nul
if errorlevel 1 (
  echo [HATA] Flutter bulunamadi. https://docs.flutter.dev/get-started/install/windows adresinden kurun.
  pause
  exit /b 1
)

if not exist android\app\src\main\AndroidManifest.xml (
  echo [1/4] Android iskeleti olusturuluyor...
  call flutter create --platforms=android --org com.xadan --project-name blacksite_ar .
  if errorlevel 1 goto :fail
)

echo [2/4] Paketler indiriliyor...
call flutter pub get
if errorlevel 1 goto :fail

echo [3/4] Android ayarlari uygulaniyor...
call dart run tool/prepare_android.dart
if errorlevel 1 goto :fail

echo [4/4] APK derleniyor (ilk seferde 5-10 dakika surebilir)...
call flutter build apk --release
if errorlevel 1 goto :fail

copy /y build\app\outputs\flutter-apk\app-release.apk BlacksiteAR.apk >nul
echo.
echo ===============================================
echo  BITTI!  BlacksiteAR.apk bu klasorde hazir.
echo ===============================================
pause
exit /b 0

:fail
echo.
echo [HATA] Derleme basarisiz oldu. Yukaridaki mesaji kontrol edin.
pause
exit /b 1
